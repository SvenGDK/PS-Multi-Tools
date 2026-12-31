import Foundation

/// The name of an official update package: "content ID-version_part.pkg", where the part is a number, "sc" for the last part of a set, or something else.
/// When an update has only two files, the first one is "content ID-version.pkg".
struct UpdatePackage: Hashable {
    private static let mergedEnd = "-merged.pkg"
    private static let lastPart = "sc"
    private static let name = Pattern("[^-]+-([A-Z]{4}[0-9]{5})_.+\\.pkg", ignoreCase: true)
    private static let piece = Pattern("(.+)_([0-9]{1,4}|sc)\\.pkg", ignoreCase: true)

    let fileName: String
    let titleId: String
    /// Common part of the names of all pieces.
    let set: String
    /// "0", "1", "sc", or "" when the name has none.
    let part: String

    /// The last part, which is the start of a merge.
    var isSource: Bool { part.equalsIgnoreCase(Self.lastPart) }

    var isMerged: Bool { fileName.hasSuffixIgnoreCase(Self.mergedEnd) }

    var mergedName: String { self.set + Self.mergedEnd }

    /// Splits a file name. Nil when it does not contain a title ID between "-" and "_".
    static func parse(_ fileName: String) -> UpdatePackage? {
        guard let titleId = name.matchEntire(fileName)?[1] else { return nil }
        if fileName.hasSuffixIgnoreCase(mergedEnd) { return UpdatePackage(fileName: fileName, titleId: titleId, set: String(fileName.dropLast(mergedEnd.count)), part: "") }
        guard let match = piece.matchEntire(fileName) else { return UpdatePackage(fileName: fileName, titleId: titleId, set: String(fileName.dropLast(4)), part: "") }
        return UpdatePackage(fileName: fileName, titleId: titleId, set: match[1], part: match[2])
    }

    /// True for a piece of a set. A file without a number is one when it is only the start of a package.
    /// - Parameter file: The file with this name.
    func isPiece(_ file: StorageFile) -> Bool { !part.isEmpty || (!isMerged && PackageMerger.isFirstOfTwo(file)) }

    /// All update packages below a folder, sorted by name. Folders without access are left out.
    static func find(_ folder: StorageFolder, _ operation: Operation) throws -> [UpdateFile] {
        var found: [UpdateFile] = []
        var folders = [folder]
        while let folder = folders.popLast() {
            try operation.throwIfCancelled()
            for entry in (try? folder.list()) ?? [] {
                if let folder = entry as? StorageFolder {
                    folders.append(folder)
                } else if let file = entry as? StorageFile, let update = parse(file.name) {
                    found.append(UpdateFile(update: update, file: file, folder: folder))
                }
            }
        }
        return found.sortedBy { $0.update.fileName.lowercased() }
    }
}

/// An update package on this device and the folder it is in.
final class UpdateFile {
    let update: UpdatePackage
    let file: StorageFile
    let folder: StorageFolder

    init(update: UpdatePackage, file: StorageFile, folder: StorageFolder) {
        self.update = update
        self.file = file
        self.folder = folder
    }

    /// True for a file that has to be merged with others.
    var isPiece: Bool { update.isPiece(file) }

    private struct Piece {
        let file: StorageFile
        let folder: StorageFolder
        /// True in the folder with the name of the set.
        let isCollected: Bool
    }

    /// All pieces of the set in their order, as the merger expects them. The last part, "_sc", gets the next number as its name.
    /// On the drive nothing changes. Pieces can also be in a folder with the name of the set, where the desktop program collects them.
    func pieces() throws -> [StorageFile] {
        if !isPiece { throw UserException(t("{0} is not part of a split update.", file.name)) }
        let set = update.set
        // After a try of the desktop program the last part has its number already.
        var isPrepared = folder.name.equalsIgnoreCase(set)
        let collected = isPrepared ? folder : try folder.find(set) as? StorageFolder
        var places = collected.map { [($0, true)] } ?? []
        if !isPrepared { places.append((folder, false)) }

        var pieces: [Int: Piece] = [:]
        var single: Piece?
        var last: Piece?
        for (place, isCollected) in places {
            for case let file as StorageFile in try place.list() {
                guard let found = UpdatePackage.parse(file.name), found.set.equalsIgnoreCase(set) else { continue }
                let piece = Piece(file: file, folder: place, isCollected: isCollected)
                if found.isSource {
                    last = piece
                } else if found.part.isEmpty {
                    if single == nil && found.isPiece(file) { single = piece }
                } else if let number = Int(found.part) {
                    guard let other = pieces[number] else {
                        pieces[number] = piece
                        continue
                    }
                    if other.file.size != file.size {
                        throw UserException(t("{0} exists twice with different sizes: in {1} and in {2}. Delete the wrong one.", file.name, other.folder.location, place.location))
                    }
                }
            }
        }
        if pieces.isEmpty { pieces[0] = single }
        for i in 0..<max(pieces.count, 1) where pieces[i] == nil { throw UserException(t("{0}_{1}.pkg is missing. Download all pieces of the update first.", set, i)) }
        // The last part was downloaded again after an earlier try, where it got its number already.
        if let again = last, pieces.count > 1, let highest = pieces[pieces.count - 1], highest.isCollected && highest.file.size == again.file.size {
            last = nil
            isPrepared = true
        }
        if last == nil && !isPrepared { throw UserException(t("{0}_sc.pkg is missing. On the site it is the button SC.", set)) }
        let files = (0..<pieces.count).compactMap { pieces[$0]?.file } + [last?.file].compactMap { $0 }
        return files.enumerated().map { NamedFile($1, "\(set)_\($0).pkg") }
    }
}

/// A file under another name.
private final class NamedFile: StorageFile {
    private let file: StorageFile
    let name: String

    init(_ file: StorageFile, _ name: String) {
        self.file = file
        self.name = name
    }

    var modified: Int { file.modified }

    var location: String { file.location }

    var identity: String { file.identity }

    var size: Int { file.size }

    var isLocked: Bool { file.isLocked }

    func open() throws -> RandomSource { try file.open() }

    func edit() throws -> RandomTarget { try file.edit() }

    func replace(_ data: [UInt8]) throws { try file.replace(data) }

    func setModified(_ time: Int) { file.setModified(time) }

    func rename(_ name: String) throws -> StorageEntry { try file.rename(name) }

    func delete() throws { try file.delete() }
}
