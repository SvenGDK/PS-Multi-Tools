import Foundation

/// What a file in a resource container is.
enum RcoKind: CaseIterable, Sendable {
    case picture
    case sound
    case text
    case other

    /// Name of the group, for a filter.
    var label: String {
        switch self {
        case .picture: t("Pictures")
        case .sound: t("Sounds")
        case .text: t("Texts")
        case .other: t("Other files")
        }
    }
}

/// A file in a resource container.
struct RcoEntry: Hashable {
    /// Table and name with ending, for example "texturetable/icon_ok.png".
    let path: String
    let kind: RcoKind
    /// Position in the file area.
    let offset: Int
    /// Size in the container.
    let storedSize: Int
    let size: Int
    let isPacked: Bool
    /// True for a packed file that cannot be decompressed completely.
    let isDamaged: Bool

    var name: String { path.substringAfterLast("/") }

    var folder: String { path.substringBeforeLast("/", "") }

    /// Ending with point, such as ".png".
    var `extension`: String { FileNames.ending(name) }
}

/// What is written besides the files themselves.
struct RcoOptions: Hashable {
    /// DDS textures also as PNG.
    var texturesAsPng = false
    /// String tables and the list of all entries also as XML.
    var textAsXml = false
}

/// Resource container (.rco) of PS Vita, PS4 and PS5 with pictures, sounds, string tables and layouts of system apps.
final class RcoFile {
    private static let maxSize = 1 << 30
    private static let maxInMemory = 1 << 27

    let entries: [RcoEntry]
    private let file: StorageFile
    private let document: RcoDocument

    private init(_ file: StorageFile, _ document: RcoDocument, _ entries: [RcoEntry]) {
        self.file = file
        self.document = document
        self.entries = entries
    }

    static func open(_ file: StorageFile, operation: Operation = Operation()) throws -> RcoFile {
        if file.size > maxSize { throw UserException(t("{0} is too large for a resource file.", file.name)) }
        return try use(file.open()) { source in
            let start = try source.readUpTo(0, 4)
            if start.hasAt(0, "\0PRF") { throw UserException(t("{0} is a PSP or PS3 resource file. Open it with the tool \"PS3 and PSP resource files\".", file.name)) }
            if !start.hasAt(0, "RCOF") { throw UserException(t("{0} is not a PS Vita, PS4 or PS5 resource file.", file.name)) }
            let document = try RcoDocument.parse(source)
            var reader = EntryReader(source, document, operation)
            return RcoFile(file, document, try reader.read())
        }
    }

    var name: String { file.name }

    /// Entries of one kind, or of all kinds, whose path contains a text.
    func filter(_ kind: RcoKind?, _ search: String) -> [RcoEntry] {
        let text = search.trim()
        return entries.filter { (kind == nil || $0.kind == kind) && $0.path.containsIgnoreCase(text) }
    }

    /// The decompressed content of a file.
    func read(_ entry: RcoEntry) throws -> [UInt8] { try use(file.open()) { try read($0, entry) } }

    /// The list of all entries with their values as XML.
    func toXml() -> String {
        let names = Dictionary(entries.map { ($0.offset, $0.path) }) { first, _ in first }
        return document.toXml { names[$0.offset] ?? "" }
    }

    /// Writes files into a folder and returns their number. Damaged files are left out. The log names them and those that cannot be converted.
    func extract(_ folder: StorageFolder, _ entries: [RcoEntry], _ options: RcoOptions, _ operation: Operation) throws -> Int {
        try use(file.open()) { source in
            let writer = FolderWriter(folder)
            for (index, entry) in entries.enumerated() {
                let part = operation.part(Double(index) / Double(entries.count), Double(index + 1) / Double(entries.count))
                try part.report(0, 1, text: t("Extracting {0}", entry.name))
                if entry.isDamaged {
                    operation.log(Self.damageOf(entry.path))
                    continue
                }
                try writer.write(entry.path) { try write(source, entry, $0, part) }
                if options.texturesAsPng && entry.extension == ".dds" {
                    try convert(entry, operation) { try writer.write(entry.path + ".png", DdsImage.decode(read(source, entry)).toPng()) }
                }
                if options.textAsXml && entry.extension == ".cxml" {
                    try convert(entry, operation) { try writer.write(entry.path + ".xml", RcoDocument.parse(read(source, entry)).toXml().utf8Bytes) }
                }
            }
            if options.textAsXml { try writer.write("entries.xml", toXml().utf8Bytes) }
            return entries.filter { !$0.isDamaged }.count
        }
    }

    private func convert(_ entry: RcoEntry, _ operation: Operation, _ write: () throws -> Void) throws {
        do {
            try write()
        } catch let error as UserException {
            operation.log(Texts.titled(entry.path, error.message))
        }
    }

    private func read(_ source: RandomSource, _ entry: RcoEntry) throws -> [UInt8] {
        if entry.isDamaged { throw UserException(Self.damageOf(entry.name)) }
        if entry.size > Self.maxInMemory { throw UserException(t("The file is too large.")) }
        let output = ByteArrayOutput(capacity: entry.size)
        try write(source, entry, output, Operation())
        return output.data
    }

    private func write(_ source: RandomSource, _ entry: RcoEntry, _ output: ByteOutput, _ operation: Operation) throws {
        let position = document.filesStart + entry.offset
        if !entry.isPacked { return try source.copyTo(output, operation, position: position, count: entry.storedSize) }
        var written = 0
        try ZlibReader.read(source, position, entry.storedSize) { data, count in
            try output.write(data, 0, count)
            written += count
            try operation.report(written, entry.size)
        }
    }

    /// Without the header of a packed file nobody can tell a damage from another way to pack it.
    static func damageOf(_ name: String) -> String { t("{0} is damaged or uses an unknown compression method.", name) }

    /// Kind and ending of a file by its first bytes.
    static func recognize(_ start: [UInt8], _ size: Int) -> (kind: RcoKind, ending: String) {
        if start.hasAt(0, "\u{89}PNG\r\n\u{1A}\n") && size > 8 { return (.picture, ".png") }
        if DdsImage.isDds(start) { return (.picture, ".dds") }
        if start.hasAt(0, "GXT\0") { return (.picture, ".gxt") }
        if start.hasAt(0, "MIG.00.1PSP") { return (.picture, ".gim") }
        if start.hasAt(0, [0xFF, 0xD8, 0xFF]) { return (.picture, ".jpg") }
        if start.hasAt(0, [2, 2, 0, 0xFF]) { return (.picture, ".gtf") }
        if start.hasAt(0, "VAGp") { return (.sound, ".vag") }
        if start.hasAt(0, "RIFF") {
            let isAtrac9 = start.count > 0x30 && start.u16le(0x14) == 0xFFFE && start.u32le(0x2C) == 0x47E1_42D2
            return (.sound, isAtrac9 ? ".at9" : ".wav")
        }
        if RcoDocument.isDocument(start) { return (.text, ".cxml") }
        if start.hasAt(0, "UIBL") { return (.other, ".uibl") }
        if size > 12 && start.hasAt(4, "ftyp") { return (.other, ".mp4") }

        var first = 0
        while first < start.count {
            if start.hasAt(first, [0xEF, 0xBB, 0xBF]) { first += 3 } else if [32, 9, 13, 10].contains(start[first]) { first += 1 } else { break }
        }
        switch start.at(first) {
        case 60: return start.text(first).containsIgnoreCase("<svg") ? (.picture, ".svg") : (.text, ".xml")
        case 123, 91: return (.text, ".json")
        default: return (.other, ".bin")
        }
    }
}

/// Finds all files in the tree of nodes and gives them names.
private struct EntryReader {
    /// The kind of a file is in its first bytes.
    private static let startSize = 2048
    private static let maxEntry = 1 << 29

    private let source: RandomSource
    private let document: RcoDocument
    private let operation: Operation
    private var entries: [RcoEntry] = []
    private var used = Set<String>()
    private var counters: [String: Int] = [:]

    init(_ source: RandomSource, _ document: RcoDocument, _ operation: Operation) {
        self.source = source
        self.document = document
        self.operation = operation
    }

    mutating func read() throws -> [RcoEntry] {
        try read(document.root, "")
        return entries
    }

    private mutating func read(_ node: RcoNode, _ folder: String) throws {
        for file in node.attributes where file.type == .file && file.size > 0 { try add(node, file, folder) }
        for child in node.children { try read(child, child.children.isEmpty ? folder : folder + FileNames.clean(child.name) + "/") }
    }

    private mutating func add(_ node: RcoNode, _ file: RcoAttribute, _ folder: String) throws {
        try operation.throwIfCancelled()
        // "origsize" is the decompressed size of "src". When it is the stored size, the file is not packed.
        let size = file.name == "src" ? Int(node["origsize"].trim()) : nil
        let position = document.filesStart + file.offset
        let stored = try source.readUpTo(position, min(file.size, Self.startSize))
        let plain = try size == file.size ? nil : decompress(position, file.size, size, stored)
        let (kind, ending) = plain.flatMap { $0.size == 0 ? nil : RcoFile.recognize($0.start, $0.size) } ?? RcoFile.recognize(stored, file.size)

        var name = node["id"]
        if name.isEmpty {
            let number = (counters[node.name] ?? 0) + 1
            counters[node.name] = number
            name = node.name + String(number)
        }
        // More sizes of the same picture: src_4k, src_lv1 ...
        if file.name.hasPrefix("src_") { name += file.name.dropFirst(3) }
        let stem = folder + FileNames.clean(name)
        var path = stem + ending
        var number = 2
        while !used.insert(path.lowercased()).inserted {
            path = "\(stem) (\(number))\(ending)"
            number += 1
        }
        let isDamaged = plain?.isComplete == false
        // The value for the size of a damaged file can be damaged, too.
        let plainSize = isDamaged ? size.flatMap { (0...Self.maxEntry).contains($0) ? $0 : nil } : plain?.size
        entries.append(
            RcoEntry(path: path, kind: kind, offset: file.offset, storedSize: file.size, size: plainSize ?? file.size, isPacked: plain != nil, isDamaged: isDamaged)
        )
    }

    /// PS Vita packs files with zlib. Nil when the content is not packed.
    /// - Parameters:
    ///   - plainSize: The size that the file has to get, or nil when it is not known.
    ///   - stored: The first bytes in the container.
    private func decompress(_ position: Int, _ size: Int, _ plainSize: Int?, _ stored: [UInt8]) throws -> PlainFile? {
        let isZlib = size >= 7 && stored.count >= 2 && stored[0] & 0x0F == 8 && stored.u16be(0) % 31 == 0
        // With another size than the stored one a file has to be packed. All others only are when they start like zlib data of the usual kind.
        let isPacked = plainSize != nil || isZlib && stored[0] == 0x78
        if !isZlib { return isPacked ? PlainFile(start: [], size: 0, isComplete: false) : nil }
        var start: [UInt8] = []
        var total = 0
        let end = try ZlibReader.read(source, position, size, smallStart: Self.startSize) { data, count in
            try operation.throwIfCancelled()
            if start.count < Self.startSize { start.append(contentsOf: data[0..<min(count, Self.startSize - start.count)]) }
            total += count
            if total > Self.maxEntry { throw FormatException(t("The resource file is damaged. An entry is larger than allowed.")) }
        }
        let isComplete = end == .complete || end == .cut && total == plainSize
        return isComplete || isPacked ? PlainFile(start: start, size: total, isComplete: isComplete) : nil
    }

    /// The first bytes and the size of a file that was packed. For a damaged one only what comes before the damage.
    private struct PlainFile {
        let start: [UInt8]
        let size: Int
        let isComplete: Bool
    }
}
