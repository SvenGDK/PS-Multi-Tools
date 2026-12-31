import Foundation

/// The consoles of the packages that start with PKG.
enum NpPlatform {
    case ps3
    case psp
    case vita
    case unknown
}

/// A file or folder of a package.
struct NpEntry: CustomStringConvertible {
    let name: String
    let size: Int
    let isFolder: Bool
    /// 1 = NPDRM file, 3 = plain file, 4 = folder, others for special files.
    let kind: Int
    /// Position relative to the start of the data area.
    let offset: Int
    /// True for files that use the PSP key.
    let isPspData: Bool

    var description: String { name }
}

/// A value of the metadata table in the header.
struct NpMetadata {
    let id: Int
    let data: [UInt8]
}

/// PKG of PS3, PSP and PS Vita. The header is read for all packages, the files only for packages of PS3 and PSP.
/// All methods can be used from several threads. The source is closed with this object.
final class NpPackage: Closeable, @unchecked Sendable {
    private static let magic = 0x7F50_4B47
    private static let extendedMagic = 0x7F65_7874
    private static let itemSize = 32
    private static let maxItems = 1 << 20
    private static let maxNames = 64 << 20
    private static let trailer = 0x20
    /// No package is larger. With this limit, the sizes of all files together always fit into a number, whatever a damaged header says.
    private static let largest = 1 << 42
    private static let ps3Key = parseHex("2E7B71D7C9C9A14EA3221F188828B8F8")!
    private static let pspKey = parseHex("07F2C68290B50D2C33818D709B60E62B")!

    private let source: RandomSource
    private let dataOffset: Int
    private let ps3: NpCipher
    private let psp: NpCipher
    private var index = NameIndex<NpEntry> { $0.name }

    let name: String
    /// For example EP0001-NPEB00001_00-0000000000000000.
    let contentId: String
    let platform: NpPlatform
    let contentType: Int
    let drmType: Int
    let packageFlags: Int
    /// True for packages that were not finalized, which includes most homebrew.
    let isDebug: Bool
    /// Size of the file.
    let size: Int
    /// Size the header states. A smaller file is incomplete.
    let expectedSize: Int
    let dataSize: Int
    let metadata: [NpMetadata]
    private(set) var entries: [NpEntry] = []
    /// Says why the files cannot be read, or nil when they can.
    private(set) var filesProblem: String?

    private init(_ source: RandomSource, _ name: String) throws {
        self.source = source
        self.name = name
        size = source.size
        let head = try source.readUpTo(0, 0x100)
        if head.count < 0x80 || head.u32be(0) != Self.magic { throw UserException(t("{0} is not a PS3, PSP or PS Vita package.", name)) }

        isDebug = head.u16be(4) & 0x8000 == 0
        let type = head.u16be(6)
        let items = head.u32be(0x14)
        expectedSize = try Self.position(head.i64be(0x18))
        dataOffset = try Self.position(head.i64be(0x20))
        dataSize = try Self.position(head.i64be(0x28))
        contentId = head.zeroTerminated(0x30, 0x30, encoding: .ascii)
        if isDebug {
            // Debug packages have no key of a console.
            ps3 = NpDebugCipher(digest: head.part(0x60, 16))
            psp = ps3
        } else {
            let counter = head.part(0x70, 16)
            ps3 = NpAesCipher(key: Self.ps3Key, counter: counter)
            psp = NpAesCipher(key: Self.pspKey, counter: counter)
        }
        metadata = try Self.readMetadata(source, head.u32be(8), head.u32be(12))
        drmType = Self.number(metadata, 1)
        contentType = Self.number(metadata, 2)
        packageFlags = Self.number(metadata, 3)

        // Packages of type 2 name their key in the extended header. Key 1 is the PSP key, the others belong to the PS Vita.
        let key = type == 2 && head.count >= 0xE8 && head.u32be(0xC0) == Self.extendedMagic ? head.u32be(0xE4) & 7 : 1
        platform = switch type {
        case 1: .ps3
        case 2: (0x15...0x1F).contains(contentType) || key != 1 ? .vita : .psp
        default: .unknown
        }
        switch platform {
        case .vita: filesProblem = t("The files of a PS Vita package cannot be read without its license.")
        case .unknown: filesProblem = t("The package type {0} is unknown.", type)
        case .ps3, .psp: filesProblem = try readItems(items)
        }
    }

    static func open(_ file: StorageFile) throws -> NpPackage { try open(file.open(), file.name) }

    /// Opens a package from any source, for example a web server. The source is also closed when this fails.
    static func open(_ source: RandomSource, _ name: String) throws -> NpPackage { try source.closeOnError { try NpPackage(ReadAheadSource.of($0), name) } }

    var titleId: String { Self.titleIdOf(contentId) }

    var isComplete: Bool { size >= expectedSize }

    /// The package changes an installed game: an update.
    var isUpdate: Bool { packageFlags & 0x10 != 0 }

    /// Lowest system version from the header as "4.60", or "".
    var systemVersion: String {
        if let vita = data(0x0E), vita.count >= 16, vita[12] != 0 { return Self.version(vita.u8(12), vita.u8(13)) }
        if let other = data(0x08), other.count >= 4, other[1] != 0 { return Self.version(other.u8(1), other.u8(2)) }
        return ""
    }

    /// The PARAM.SFO of the package, or nil when there is none or it cannot be read.
    func readSfo() throws -> SfoFile? {
        // PS Vita packages keep a readable copy outside of the encrypted area.
        if let info = data(0x0E), info.count >= 8 {
            let offset = info.u32be(0)
            let length = info.u32be(4)
            if length > 0 && length < 1 << 20 && offset + length <= size, let sfo = SfoFile.tryParse(try source.readAt(offset, length)) { return sfo }
        }
        do {
            return try readFile("PARAM.SFO").flatMap { SfoFile.tryParse($0) }
        } catch is EOFException {
            // The header of an incomplete download still has something to tell.
            return nil
        }
    }

    func find(_ name: String) -> NpEntry? { index[name.replacingOccurrences(of: "\\", with: "/")] }

    /// A file of the package, or nil when it is missing or larger than `maxSize`.
    func readFile(_ name: String, maxSize: Int = 16 << 20) throws -> [UInt8]? {
        guard let entry = find(name), !entry.isFolder, entry.size <= maxSize else { return nil }
        return try open(entry).readAt(0, entry.size)
    }

    /// A file of the package that is decrypted while reading, or nil when it is missing.
    func openFile(_ name: String) -> RandomSource? { find(name).flatMap { $0.isFolder ? nil : open($0) } }

    /// The content of an entry. Two files can have names that only differ in upper and lower case, so the entry itself is the safe way.
    func open(_ entry: NpEntry) -> RandomSource {
        DecryptedSource(source: source, cipher: entry.isPspData ? psp : ps3, dataOffset: dataOffset, offset: entry.offset, size: entry.size)
    }

    /// Writes the files into a folder. Existing files are replaced. `filter` chooses the entries, nil stands for all.
    func extract(_ target: StorageFolder, _ operation: Operation, filter: ((NpEntry) -> Bool)? = nil) throws {
        if let filesProblem { throw UserException(filesProblem) }
        let chosen = filter.map { entries.filter($0) } ?? entries
        let total = chosen.reduce(0) { $0 + $1.size }
        try target.requireSpace(total)
        let writer = FolderWriter(target)
        var done = 0
        for entry in chosen {
            try operation.throwIfCancelled()
            if entry.isFolder {
                try writer.folder(entry.name)
                continue
            }
            try writer.write(entry.name) { try open(entry).copyTo($0, operation, doneBefore: done, total: max(1, total), status: t("Extracting {0}", entry.name)) }
            done += entry.size
        }
        try operation.report(1, 1)
    }

    /// Compares the SHA-1 at the end of the file with its content. Nil when the package has none.
    func verify(_ operation: Operation) throws -> Bool? {
        if size < 0x100 { return nil }
        let end = size - Self.trailer
        let expected = try source.readAt(end, Self.trailer)
        if expected.prefix(20).allSatisfy({ $0 == 0 }) || expected.dropFirst(20).contains(where: { $0 != 0 }) { return nil }

        let sha1 = Digests.sha1()
        var buffer = bytes(1 << 20)
        try operation.report(0, end, text: t("Checking the package"))
        var position = 0
        while position < end {
            let count = min(buffer.count, end - position)
            try source.readFully(position, &buffer, offset: 0, count: count)
            sha1.update(buffer, offset: 0, count: count)
            position += count
            try operation.report(position, end)
        }
        return sha1.digest() == expected.part(0, 20)
    }

    /// A value of the metadata table, or nil.
    func data(_ id: Int) -> [UInt8]? { metadata.first { $0.id == id }?.data }

    func close() { source.close() }

    private static func number(_ metadata: [NpMetadata], _ id: Int) -> Int {
        guard let data = metadata.first(where: { $0.id == id })?.data, data.count >= 4 else { return 0 }
        return data.u32be(0)
    }

    private static func readMetadata(_ source: RandomSource, _ start: Int, _ count: Int) throws -> [NpMetadata] {
        var list: [NpMetadata] = []
        var offset = start
        for _ in 0..<min(count, 256) {
            if offset + 8 > source.size { break }
            let head = try source.readAt(offset, 8)
            let length = head.u32be(4)
            if length > 1 << 16 || offset + 8 + length > source.size { break }
            list.append(NpMetadata(id: head.u32be(0), data: try source.readAt(offset + 8, length)))
            offset += 8 + length
        }
        return list
    }

    /// Reads the file table and returns what is wrong with it. A damaged table leaves the header usable.
    private func readItems(_ count: Int) throws -> String? {
        if count == 0 { return nil }
        if count > Self.maxItems || count * Self.itemSize > dataSize { return t("The file table of the package is damaged.") }
        if dataOffset > size - count * Self.itemSize { return t("The package is incomplete: the file table is missing.") }

        var table = try source.readAt(dataOffset, count * Self.itemSize)
        (platform == .psp ? psp : ps3).process(0, &table, 0, table.count)
        var namesEnd = 0
        for item in stride(from: 0, to: table.count, by: Self.itemSize) { namesEnd = max(namesEnd, table.u32be(item) + table.u32be(item + 4)) }
        if namesEnd > dataSize || namesEnd > Self.maxNames || dataOffset > size - namesEnd { return t("The file table of the package is damaged.") }

        // The key of a name is the one of its file, so there are up to two readable versions of the same area.
        let stored = try source.readAt(dataOffset, namesEnd)
        func decrypted(_ cipher: NpCipher) -> [UInt8] {
            var names = stored
            cipher.process(0, &names, 0, names.count)
            return names
        }
        lazy var ps3Names = decrypted(ps3)
        lazy var pspNames = decrypted(psp)
        var list: [NpEntry] = []
        list.reserveCapacity(count)
        for i in 0..<count {
            let item = i * Self.itemSize
            let offset = table.i64be(item + 8)
            let length = table.i64be(item + 16)
            let isPspData = table[item + 24] == 0x90
            let kind = table.u8(item + 27)
            if offset < 0 || length < 0 || offset > dataSize || length > dataSize - offset { return t("The file table of the package is damaged.") }

            let name = Self.nameAt(isPspData ? pspNames : ps3Names, table.u32be(item), table.u32be(item + 4)) ?? "unnamed_\(i).raw"
            list.append(NpEntry(name: name, size: length, isFolder: (kind == 4 || kind == 18) && length == 0, kind: kind, offset: offset, isPspData: isPspData))
        }
        entries = list
        index = NameIndex(list) { $0.name }
        return nil
    }

    /// Nil for an empty name and for one that a wrong key has made unreadable.
    private static func nameAt(_ names: [UInt8], _ offset: Int, _ length: Int) -> String? {
        var end = offset + length
        while end > offset && names[end - 1] == 0 { end -= 1 }
        let name = names.text(offset, end - offset).replacingOccurrences(of: "\\", with: "/").trimStart("/").trimEnd("/")
        return name.isEmpty || name.hasControlSigns ? nil : name
    }

    /// Title ID inside of a content ID: "NPEB00001" in "EP0001-NPEB00001_00-...".
    static func titleIdOf(_ contentId: String) -> String {
        let signs = Array(contentId.unicodeScalars)
        guard let end = signs.firstIndex(of: "_") else { return "" }
        let start = (signs[..<end].lastIndex(of: "-") ?? -1) + 1
        return (7...10).contains(end - start) ? String(String.UnicodeScalarView(signs[start..<end])) : ""
    }

    private static func version(_ major: Int, _ minor: Int) -> String { hex(major) + "." + hex(minor, digits: 2) }

    private static func position(_ value: Int) throws -> Int {
        if value < 0 || value > largest { throw FormatException(t("The package is damaged: its header points outside of the file.")) }
        return value
    }
}

/// One file of a package. Reading decrypts it.
final class DecryptedSource: RandomSource, @unchecked Sendable {
    private let source: RandomSource
    private let cipher: NpCipher
    private let dataOffset: Int
    private let offset: Int
    let size: Int

    /// - Parameters:
    ///   - dataOffset: Start of the data area in the source.
    ///   - offset: Start of the file in the data area.
    init(source: RandomSource, cipher: NpCipher, dataOffset: Int, offset: Int, size: Int) {
        self.source = source
        self.cipher = cipher
        self.dataOffset = dataOffset
        self.offset = offset
        self.size = size
    }

    func read(_ position: Int, _ buffer: UnsafeMutableRawPointer, _ count: Int) throws -> Int {
        if position >= size { return -1 }
        let part = min(count, size - position)
        try source.readFully(dataOffset + offset + position, buffer, part)
        cipher.process(offset + position, buffer, part)
        return part
    }
}
