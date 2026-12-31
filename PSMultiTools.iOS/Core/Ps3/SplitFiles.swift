import Foundation

/// Large files in parts for FAT32 drives: "game.iso.0", "game.iso.1" ... for disc images and "file.66600", "file.66601" ... for files of a game folder.
enum SplitFiles {
    /// Size of the parts of a disc image: 4 GB less 64 KB, a multiple of the sector size.
    static let isoPartSize = 0xFFFF_0000

    /// Size of the parts of a file in a game folder.
    static let gameFilePartSize = 0x4000_0000

    /// Files from this size on do not fit on a FAT32 drive.
    static let gameFileLimit = 0xFFFF_0001

    /// Most parts that belong to one file.
    static let maxParts = 100

    private static let isoPart = Pattern("(.+\\.iso)\\.([0-9]{1,2})", ignoreCase: true)
    private static let gamePart = Pattern("(.+)\\.666([0-9]{2})", ignoreCase: true)

    /// The name of a part: name of the complete file, how the parts are counted and the number of this one.
    private struct PartName {
        let whole: String
        let isIso: Bool
        let number: Int

        func nameOf(_ index: Int) -> String { isIso ? "\(whole).\(index)" : "\(whole).666\(two(index))" }
    }

    /// True for the first part and for all other parts.
    static func isPart(_ name: String) -> Bool { parse(name) != nil }

    /// True for "game.iso.1" or "file.66601", but not for the first part.
    static func isLaterPart(_ name: String) -> Bool { (parse(name)?.number ?? 0) != 0 }

    /// The name of the complete file and the number of a part of a game file: "file.66601" gives "file" and 1. Nil for everything else, also for parts of images.
    static func gamePartOf(_ path: String) -> (whole: String, number: Int)? {
        guard let name = parse(path), !name.isIso else { return nil }
        return (name.whole, name.number)
    }

    /// All parts of a split file in their order. A file that is not split is returned alone.
    /// - Parameter withoutGap: Fails when there are more parts behind a missing one. A disc image tells itself whether it is complete, other files do not.
    static func partsOf(_ file: StorageFile, near: Neighbours = .none, withoutGap: Bool = false) throws -> [StorageFile] {
        // "game.iso.00" is another name than "game.iso.0", so the parts of "game.iso" do not belong to it.
        guard let name = parse(file.name), name.nameOf(name.number) == file.name else { return [file] }
        // One part is of no use, and nothing tells how many there are.
        if near.isUnknown { throw MissingFilesException(names: [name.nameOf(name.number == 0 ? 1 : 0)], message: unseenText(file.name)) }
        let all = near.with(file)
        var parts: [StorageFile] = []
        while parts.count < maxParts, let part = try all.find(name.nameOf(parts.count)) { parts.append(part) }
        if parts.isEmpty {
            throw MissingFilesException(names: [name.nameOf(0)], message: t("The first part of {0} is missing. All parts have to be in the same folder.", file.name))
        }
        if withoutGap, try stride(from: parts.count + 1, to: maxParts, by: 1).contains(where: { try all.find(name.nameOf($0)) != nil }) {
            throw missingPart(name.nameOf(parts.count))
        }
        return parts
    }

    static func missingPart(_ name: String) -> MissingFilesException { MissingFilesException(names: [name], message: t("Part {0} is missing.", name)) }

    /// The files of a folder as they are on a disc: "file.66600" and the following parts become one file with the name "file". Parts of disc images stay files of their
    /// own, and so do parts next to the complete file, because a disc cannot have two entries with the same name. Fails when a part is missing, because otherwise only the
    /// game would notice it.
    /// - Parameters:
    ///   - content: All files and folders of the folder.
    ///   - isLeftOut: True for files that only leave space for their names on the disc. They do not have to be complete.
    static func joinParts(_ content: [StorageEntry], isLeftOut: Bool = false) throws -> [(name: String, parts: [StorageFile])] {
        let files = content.compactMap { $0 as? StorageFile }
        let marks = files.map { file in parse(file.name).flatMap { $0.isIso || $0.whole.hasSuffixIgnoreCase(".iso") ? nil : $0 } }
        if marks.allSatisfy({ $0 == nil }) { return files.map { ($0.name, [$0]) } }

        let near = Neighbours(files: files)
        let names = Set(content.map { $0.name.lowercased() })
        return try zip(files, marks).compactMap { file, mark in
            guard let mark, !names.contains(mark.whole.lowercased()) else { return (file.name, [file]) }
            if isLeftOut { return mark.number == 0 ? (mark.whole, [file]) : nil }
            if mark.number != 0, try near.find(mark.nameOf(0)) != nil { return nil }
            return (mark.whole, try partsOf(file, near: near, withoutGap: true))
        }
    }

    /// The name of the complete file: "game.iso.0" becomes "game.iso".
    static func joinedName(_ name: String) -> String { parse(name)?.whole ?? name }

    /// Splits a disc image into parts. The original stays.
    static func splitIso(_ iso: StorageFile, _ folder: StorageFolder, _ operation: Operation, partSize: Int = isoPartSize) throws -> [StorageFile] {
        try use(iso.open()) { source in
            if source.size <= partSize { throw UserException(t("{0} is {1}. Only images over 4 GB have to be split.", iso.name, ByteSize.format(source.size))) }
            return try use(SplitWriter(folder: folder, name: iso.name, size: source.size, split: true, partSize: partSize)) { target in
                try source.copyTo(target, operation, status: t("Splitting {0}", iso.name))
                return try target.commit()
            }
        }
    }

    /// Puts the parts of a split file together. The parts stay.
    static func join(_ firstPart: StorageFile, _ near: Neighbours, _ folder: StorageFolder, _ name: String, _ operation: Operation) throws -> StorageFile {
        let parts = try partsToJoin(firstPart, near)
        if parts.count < 2 { throw UserException(t("{0} has no second part. All parts have to be in the same folder.", firstPart.name)) }
        if try folder.wouldReplace(name, parts) { throw UserException(t("The new files would have the same names as the source files. Choose another name or folder.")) }
        return try use(parts.openJoined()) { source in
            try folder.requireSpace(source.size)
            return try folder.write(name) { try source.copyTo($0, operation, status: t(parts.count, "Joining {0} part", "Joining {0} parts", parts.count)) }
        }
    }

    /// An older, larger image with the same name can have left parts behind a gap. A new image that is complete does not need them.
    private static func partsToJoin(_ file: StorageFile, _ near: Neighbours) throws -> [StorageFile] {
        let parts = try partsOf(file, near: near)
        return try isCompleteImage(parts) ? parts : partsOf(file, near: near, withoutGap: true)
    }

    /// True when the file system of an image says that nothing is missing.
    private static func isCompleteImage(_ parts: [StorageFile]) throws -> Bool {
        if parse(parts[0].name)?.isIso != true { return false }
        return try use(parts.openJoined()) { source in
            let sectors = (try? Iso9660Files.read(source))?.sectorCount ?? 0
            return sectors > 0 && sectors * Ps3Iso.sectorSize <= source.size
        }
    }

    private static func parse(_ name: String) -> PartName? {
        // Folders can have a hundred thousand files, and nearly all of them end with a letter.
        guard let last = name.utf8.last, (48...57).contains(last) else { return nil }
        if let match = isoPart.matchEntire(name), let number = match[2].toInt() { return PartName(whole: match[1], isIso: true, number: number) }
        if let match = gamePart.matchEntire(name), let number = match[2].toInt() { return PartName(whole: match[1], isIso: false, number: number) }
        return nil
    }
}

/// Several files one after the other for changes in place. The length stays.
final class JoinedTarget: RandomTarget {
    private let parts: [RandomTarget]
    private let starts: [Int]

    init(parts: [RandomTarget]) {
        self.parts = parts
        starts = parts.reduce(into: [0]) { $0.append($0.last! + $1.size) }
    }

    /// Opens all files, or none when one of them cannot be opened.
    static func open(_ files: [StorageFile]) throws -> JoinedTarget {
        var open: [RandomTarget] = []
        do {
            for file in files { open.append(try file.edit()) }
            return JoinedTarget(parts: open)
        } catch {
            open.forEach { $0.close() }
            throw error
        }
    }

    var size: Int { starts.last! }

    func read(_ position: Int, _ buffer: UnsafeMutableRawPointer, _ count: Int) throws -> Int {
        if position >= size { return -1 }
        let index = partAt(position)
        return try parts[index].read(position - starts[index], buffer, min(count, starts[index + 1] - position))
    }

    func write(_ position: Int, _ buffer: UnsafeRawPointer, _ count: Int) throws {
        if count > size - position { throw EOFException() }
        var done = 0
        while done < count {
            let index = partAt(position + done)
            let length = min(count - done, starts[index + 1] - position - done)
            try parts[index].write(position + done - starts[index], buffer + done, length)
            done += length
        }
    }

    func truncate(_ size: Int) throws { throw IOException("The size of the parts cannot change.") }

    func close() { parts.forEach { $0.close() } }

    /// The part with a position. Empty parts have the same start as the next one.
    private func partAt(_ position: Int) -> Int { parts.indices.last { starts[$0] <= position && starts[$0 + 1] > position }! }
}

/// Writes one file, or several parts when it is too large. Nothing stays without ``commit()``.
final class SplitWriter: ByteOutput {
    private let folder: StorageFolder
    private let name: String
    private let partSize: Int
    private let isSplit: Bool
    private var parts: [PendingFile] = []
    private var output: TargetOutput?
    private var written = 0

    /// - Parameters:
    ///   - name: Name of the complete file. The parts get ".0", ".1" ... behind it.
    ///   - size: Final size, which decides whether parts are needed.
    ///   - split: False writes one file in every case.
    init(folder: StorageFolder, name: String, size: Int, split: Bool, partSize: Int = SplitFiles.isoPartSize) throws {
        self.folder = folder
        self.name = name
        self.partSize = partSize
        isSplit = split && size > partSize
        super.init()
        try folder.requireSpace(size)
        try addPart()
    }

    private func addPart() throws {
        try output?.flush()
        let part = try folder.create(isSplit ? "\(name).\(parts.count)" : name)
        parts.append(part)
        output = TargetOutput(part.target)
    }

    override func write(_ buffer: UnsafeRawPointer, _ count: Int) throws {
        var done = 0
        while done < count {
            if isSplit && written == parts.count * partSize { try addPart() }
            let length = isSplit ? min(count - done, parts.count * partSize - written) : count - done
            try output?.write(buffer + done, length)
            written += length
            done += length
        }
    }

    override func flush() throws { try output?.flush() }

    /// Gives the files their names. Parts of a larger file with the same name are deleted, because they would be read with the new ones.
    func commit() throws -> [StorageFile] {
        try flush()
        var files: [StorageFile] = []
        do {
            for part in parts { files.append(try part.commit()) }
        } catch {
            // Some of the parts alone are of no use.
            files.forEach { file in quietly { try file.delete() } }
            throw error
        }
        if isSplit {
            let old = Set(stride(from: parts.count, to: SplitFiles.maxParts, by: 1).map { "\(name).\($0)".lowercased() })
            for case let file as StorageFile in try folder.list() where old.contains(file.name.lowercased()) { try file.delete() }
        }
        return files
    }

    override func close() { parts.forEach { $0.close() } }
}
