import Foundation

/// A disc image with 2048-byte sectors and its files, as one file or in parts (game.iso.0, game.iso.1 ...). The names come from the Joliet part,
/// because PS3 discs have only there the complete names in upper and lower case.
final class Ps3Iso: Closeable {
    static let sectorSize = 2048

    /// Name of the chosen file.
    let name: String
    /// The files of the image, one or more. Empty for a source without files.
    let parts: [StorageFile]
    let data: RandomSource
    let isPs3: Bool

    /// True when the game files are encrypted with the key of the disc, false when they can be read. Nil when the disc has no program that shows it.
    let isEncrypted: Bool?

    private let tables: CachedSource
    private let files: Iso9660Files

    private init(name: String, parts: [StorageFile], data: RandomSource) throws {
        self.name = name
        self.parts = parts
        self.data = data
        tables = CachedSource(source: data)
        guard let files = try Iso9660Files.read(tables, preferJoliet: true) else {
            throw UserException(t("{0} is not a readable disc image. It has no ISO 9660 file system.", name))
        }
        self.files = files
        isPs3 = try Self.find(files, "PS3_GAME")?.isFolder == true
        isEncrypted = try Self.checkEncryption(files, tables)
    }

    /// Opens an image, complete or in parts.
    /// - Parameters:
    ///   - near: The files next to it. Only a split image needs them.
    ///   - writable: True to change it with ``Ps3IsoTools/patch(_:_:_:)``.
    static func open(_ file: StorageFile, near: Neighbours = .none, writable: Bool = false) throws -> Ps3Iso {
        let parts = try SplitFiles.partsOf(file, near: near)
        return try open(file.name, parts, writable ? JoinedTarget.open(parts) : parts.openJoined())
    }

    /// Uses a source with 2048-byte sectors, for example a file on a server. The source is closed with the image.
    static func open(_ name: String, _ data: RandomSource) throws -> Ps3Iso { try open(name, [], data) }

    private static func open(_ name: String, _ parts: [StorageFile], _ data: RandomSource) throws -> Ps3Iso {
        do {
            return try Ps3Iso(name: name, parts: parts, data: data)
        } catch {
            data.close()
            if !(error is FormatException) && !(error is EOFException) { throw error }
            throw UserException(t("{0} is not a readable disc image. The file is damaged or incomplete.", name), cause: error)
        }
    }

    /// Size the file system states. A smaller file is incomplete.
    var expectedSize: Int { files.sectorCount * Self.sectorSize }

    var isComplete: Bool { data.size >= expectedSize }

    func find(_ path: String) throws -> DiscEntry? { try Self.find(files, path) }

    private static func find(_ files: Iso9660Files, _ path: String) throws -> DiscEntry? {
        try files.list(path.substringBeforeLast("/", ""))?.first { $0.path.equalsIgnoreCase(path) }
    }

    func folderExists(_ path: String) throws -> Bool { try find(path)?.isFolder == true }

    /// All files and folders of the image. A folder comes before its content.
    func allEntries() throws -> [DiscEntry] {
        var found: [DiscEntry] = []
        var seen = Set<Int>()
        var open = [(try files.list("") ?? []).makeIterator()]
        while !open.isEmpty {
            guard let entry = open[open.count - 1].next() else {
                open.removeLast()
                continue
            }
            found.append(entry)
            // A damaged image may contain a folder that is its own parent.
            if entry.isFolder, seen.insert(entry.firstSector).inserted { open.append((try files.list(entry.path) ?? []).makeIterator()) }
        }
        return found
    }

    /// Opens a file of the image. Closing it does not close the image.
    func openFile(_ entry: DiscEntry) -> RandomSource { entry.openIn(data) }

    /// A file in memory, or nil when it does not exist or is larger than `maxSize`.
    func readFile(_ path: String, maxSize: Int = 16 << 20) throws -> [UInt8]? {
        guard let entry = try find(path), !entry.isFolder, entry.size <= maxSize else { return nil }
        return try entry.readFrom(tables, entry.size)
    }

    /// The parameters of the game, nil for other discs and damaged files.
    func readSfo() throws -> SfoFile? { try readSfo("PS3_GAME/PARAM.SFO") }

    private func readSfo(_ path: String) throws -> SfoFile? { try readFile(path).flatMap { SfoFile.tryParse($0) } }

    /// Title of the game, "" when the disc has none.
    func readTitle() throws -> String { try Ps3GameFolder.titleOf(readSfo()) { try readSfo(Ps3GameFolder.packageFolder + "/PARAM.SFO") } }

    /// The picture of the game, or nil.
    func readIcon(maxSize: Int = 8 << 20) throws -> [UInt8]? {
        try readFile("PS3_GAME/ICON0.PNG", maxSize: maxSize) ?? readFile(Ps3GameFolder.packageFolder + "/ICON0.PNG", maxSize: maxSize)
    }

    func close() { data.close() }

    /// Changes bytes of an image that was opened for writing.
    func write(_ position: Int, _ bytes: [UInt8]) throws {
        guard let target = data as? RandomTarget else { throw AccessException("The image was opened for reading.") }
        try target.write(position, bytes)
        tables.clear()
    }

    private static func checkEncryption(_ files: Iso9660Files, _ tables: RandomSource) throws -> Bool? {
        guard let program = try findProgram(files), !program.isFolder, program.size >= 4 else { return nil }
        do {
            let head = try program.readFrom(tables, 4)
            // A signed program starts with "SCE", an unsigned one is an ELF file.
            return !(head.hasAt(0, "SCE\u{0}") || head.hasAt(0, "\u{7F}ELF") || head.hasAt(0, "\u{7F}PKG"))
        } catch is EOFException {
            return nil
        }
    }

    private static func findProgram(_ files: Iso9660Files) throws -> DiscEntry? {
        if let main = try find(files, "PS3_GAME/USRDIR/EBOOT.BIN") { return main }
        if let other = try files.list("PS3_GAME/USRDIR")?.first(where: { !$0.isFolder && [".self", ".sprx"].contains(FileNames.ending($0.name)) }) { return other }
        // Discs that only install packages have no program.
        for folder in try files.list("PS3_GAME/PKGDIR") ?? [] where folder.isFolder {
            if let package = try files.list(folder.path)?.first(where: { !$0.isFolder && FileNames.ending($0.name) == ".pkg" }) { return package }
        }
        return nil
    }
}
