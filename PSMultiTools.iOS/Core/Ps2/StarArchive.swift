import Foundation

/// A file in a STAR package.
struct StarEntry {
    let path: String
    let offset: Int
    let size: Int
    let sha1: String
}

/// STAR packages of the package manager of the PSX (PackmanJr).
enum StarArchive {
    private static let headerSize = 8
    private static let hashSize = 20
    private static let maxEntries = 100_000
    private static let bufferSize = 1 << 18

    /// The package manager reads these two files last.
    private static let lastFiles = ["metadata.xml", "install.txt"]

    /// Lists the files without checking their content.
    static func read(_ file: StorageFile) throws -> [StarEntry] { try use(file.open()) { try read(CachedSource(source: $0), file.name) } }

    /// Paths of the extracted files below the target folder, in the order of the entries. Names that would leave the target folder are refused.
    static func targets(_ entries: [StarEntry]) throws -> [String] {
        try entries.map { entry in
            let path = try FileNames.partsInside(entry.path).joined(separator: "/")
            if path.isEmpty { throw UserException(t("The entry \"{0}\" points outside of the target folder.", entry.path)) }
            return path
        }
    }

    /// Extracts files, checks each of them and returns their number.
    /// - Parameters:
    ///   - folder: Folder for the files.
    ///   - selection: Positions of the entries to extract. Nil means all.
    static func extract(_ file: StorageFile, _ folder: StorageFolder, _ operation: Operation, selection: Set<Int>? = nil) throws -> Int {
        let opened = try file.open()
        defer { opened.close() }
        let source = CachedSource(source: opened)
        let entries = try read(source, file.name).enumerated().filter { selection?.contains($0.offset) ?? true }.map(\.element)
        let targets = try targets(entries)
        for target in targets where try !target.contains("/") && folder.wouldReplace(target, [file]) { throw PakArchive.sameNames() }
        let total = max(1, entries.reduce(0) { $0 + $1.size })
        try folder.requireSpace(total)
        let writer = FolderWriter(folder)
        var done = 0
        for (i, entry) in entries.enumerated() {
            try operation.report(done, total, text: t("Extracting {0}", targets[i].substringAfterLast("/")))
            try writer.write(targets[i]) { output in
                if try copy(source, entry.offset, entry.size, output, operation, done, total).toHex() != entry.sha1 {
                    throw UserException(t(
                        i, "{0} is damaged: the checksum of {1} is wrong. {2} of {3} files was extracted.",
                        "{0} is damaged: the checksum of {1} is wrong. {2} of {3} files were extracted.", file.name, entry.path, i, entries.count
                    ))
                }
            }
            done += entry.size
            operation.log(describe(entry.size, entry.path))
        }
        try operation.report(1, 1)
        return entries.count
    }

    /// Writes a folder into a package in the order of the package manager: files before folders, both by name, the two information files at the end.
    /// The result is the package and the number of files in it.
    /// - Parameters:
    ///   - source: Folder with the files.
    ///   - name: Name of the new package. An existing file is replaced.
    static func create(_ source: StorageFolder, _ folder: StorageFolder, _ name: String, _ operation: Operation) throws -> (archive: StorageFile, count: Int) {
        try operation.begin(t("Reading the file list"))
        // An older package in the folder is not put into the new one.
        let old = try folder.find(name) as? StorageFile
        var files: [(path: String, file: StorageFile)] = []
        try source.visit(operation) { path, entry in
            if let file = entry as? StorageFile, !(old.map { isSameFile(file, $0) } ?? false) { files.append((path, file)) }
            return true
        }
        if files.isEmpty { throw UserException(t("The folder {0} is empty.", source.location)) }
        files.sort { isBefore($0.path, $1.path) }
        let total = max(1, files.reduce(0) { $0 + $1.file.size })
        try folder.requireSpace(total)
        var done = 0
        let archive = try folder.write(name) { output in
            for (path, file) in files {
                let stored = path.utf8Bytes
                if stored.count > 255 - headerSize { throw UserException(t("The path {0} is too long for a STAR package.", path)) }
                try operation.report(done, total, text: t("Adding {0}", path))
                let input = try file.open()
                defer { input.close() }
                let size = input.size
                if size > Int(Int32.max) { throw UserException(t("{0} is too large for a STAR package.", path)) }
                var header = bytes(headerSize)
                header[0] = UInt8(headerSize + stored.count)
                header.putI32le(2, size)
                header[6] = UInt8(stored.count)
                try output.write(header)
                try output.write(stored)
                try output.write(copy(input, 0, size, output, operation, done, total))
                done += size
                operation.log(describe(size, path))
            }
        }
        return (archive, files.count)
    }

    /// Copies a file and returns its checksum, so every file is only read once.
    private static func copy(
        _ source: RandomSource, _ position: Int, _ size: Int, _ output: ByteOutput, _ operation: Operation, _ doneBefore: Int, _ total: Int
    ) throws -> [UInt8] {
        let hash = Digests.sha1()
        var buffer = bytes(min(bufferSize, size))
        var done = 0
        while done < size {
            let count = min(buffer.count, size - done)
            try source.readFully(position + done, &buffer, offset: 0, count: count)
            hash.update(buffer, offset: 0, count: count)
            try output.write(buffer, 0, count)
            done += count
            try operation.report(doneBefore + done, total)
        }
        return hash.digest()
    }

    private static func describe(_ size: Int, _ path: String) -> String { String(size).padStart(10) + "  " + path }

    private static func read(_ data: RandomSource, _ name: String) throws -> [StarEntry] {
        var entries: [StarEntry] = []
        var position = 0
        while position < data.size {
            let header = try data.readUpTo(position, headerSize)
            if header.count < headerSize || header[6] == 0 || header.u8(0) != headerSize + header.u8(6) || entries.count == maxEntries {
                throw UserException(entries.last.map { t("{0} is damaged after the file {1}.", name, $0.path) } ?? t("{0} is not a STAR package.", name))
            }
            let size = header.u32le(2)
            let start = position + headerSize + header.u8(6)
            if start + size + hashSize > data.size { throw UserException(t("{0} is incomplete.", name)) }
            let path = try data.readAt(position + headerSize, header.u8(6)).text()
            entries.append(StarEntry(path: path, offset: start, size: size, sha1: try data.readAt(start + size, hashSize).toHex()))
            position = start + size + hashSize
        }
        if entries.isEmpty { throw UserException(t("{0} is empty.", name)) }
        return entries
    }

    /// The order of the package manager.
    private static func isBefore(_ a: String, _ b: String) -> Bool {
        let lastA = lastFiles.firstIndex(of: a) ?? -1
        let lastB = lastFiles.firstIndex(of: b) ?? -1
        if lastA != lastB { return lastA < lastB }
        let partsA = a.components(separatedBy: "/")
        let partsB = b.components(separatedBy: "/")
        for i in 0..<min(partsA.count, partsB.count) {
            let isFileA = i == partsA.count - 1
            let isFileB = i == partsB.count - 1
            if isFileA != isFileB { return isFileA }
            let order = compareCapitals(partsA[i], partsB[i])
            if order != 0 { return order < 0 }
            if !partsA[i].utf16.elementsEqual(partsB[i].utf16) { return partsA[i].utf16.lexicographicallyPrecedes(partsB[i].utf16) }
        }
        return partsA.count < partsB.count
    }
}
