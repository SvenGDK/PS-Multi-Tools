import Foundation

/// One part of a decrypted PUP file.
struct PupPart: Hashable {
    let index: Int
    let flags: Int
    let offset: Int
    /// Size in the PUP file.
    let storedSize: Int
    /// Size of the decompressed part.
    let size: Int
    /// File name with "/" relative to the output folder.
    var name = ""

    var id: Int { flags >> 20 }

    /// Stored in blocks with a table that is a part of its own.
    var isBlocked: Bool { flags & 0x800 != 0 }

    var isCompressed: Bool { flags & 8 != 0 }

    /// A table with the checksums and positions of the blocks of another part.
    var isTable: Bool { flags & 1 != 0 }

    /// Parts that belong to the signature and hold no file.
    var isSpecial: Bool { flags >= 0xE000_0000 }

    var blockSize: Int { 1 << ((flags & 0xF000) >> 12 + 12) }
}

/// Result of an extraction: the number of written parts and the names of those that could not be read.
struct PupResult {
    let written: Int
    let failed: [String]
}

/// System software of PS4 and PS5. Decrypted files (PS4UPDATE1.PUP.dec) are split into their parts and decompressed. The file from the download
/// (PS4UPDATE.PUP) is a container with several encrypted files, which are written as they are.
final class PupFile: Closeable {
    private static let ps4Magic = 0x1D3D_154F
    private static let ps5Magic = 0xEEF5_1454
    private static let headerSize = 0x20
    private static let entrySize = 0x20
    private static let hashSize = 32
    private static let tableFolder = "tables/"
    private static let containerSector = 512
    private static let containerEntrySize = 48

    /// Enough for a part with 8 GB in the smallest blocks.
    private static let maxBlocks = 1 << 21

    let isPs5: Bool
    /// True for the update file as it is downloaded. Its parts are encrypted PUP files.
    let isContainer: Bool
    /// All parts with a file, in the order of the PUP file.
    let parts: [PupPart]
    private let source: RandomSource

    private init(_ source: RandomSource, isPs5: Bool, isContainer: Bool, parts: [PupPart]) {
        self.source = source
        self.isPs5 = isPs5
        self.isContainer = isContainer
        self.parts = parts
    }

    func close() { source.close() }

    // Opening

    static func open(_ file: StorageFile) throws -> PupFile {
        let source = try file.open()
        do {
            return try read(source, file.name)
        } catch {
            source.close()
            throw error
        }
    }

    private static func read(_ source: RandomSource, _ name: String) throws -> PupFile {
        let head = try source.readUpTo(0, headerSize)
        if head.count < headerSize { throw UserException(t("{0} is not a PUP file.", name)) }
        if head.hasAt(0, "SLB2") {
            let files = try readContainer(source, name, min(64, head.u32le(12)))
            return PupFile(source, isPs5: files.contains { $0.name.containsIgnoreCase("PS5") }, isContainer: true, parts: files)
        }
        let magic = head.u32le(0)
        if magic != ps4Magic && magic != ps5Magic { throw UserException(t("{0} is not a PS4 or PS5 PUP file.", name)) }
        let count = head.u16le(0x18)
        let entries = try source.readUpTo(headerSize, count * entrySize)
        if count == 0 || entries.count < count * entrySize { throw encrypted(name) }

        let size = source.size
        let parts = try (0..<count).map { i in
            let at = i * entrySize
            let part = PupPart(index: i, flags: entries.u32le(at), offset: entries.i64le(at + 8), storedSize: entries.i64le(at + 16), size: entries.i64le(at + 24))
            // The table of an encrypted file is random data, so its numbers point anywhere.
            let isInside = part.offset >= 0 && part.offset <= size && part.storedSize >= 0 && part.storedSize <= size - part.offset && part.size >= 0
            if !isInside && !part.isSpecial { throw encrypted(name) }
            return part
        }
        let named = giveNames(parts, magic == ps5Magic)
        try checkStart(source, name, named)
        return PupFile(source, isPs5: magic == ps5Magic, isContainer: false, parts: named)
    }

    /// The header of an encrypted PUP file from the update container looks the same, only the data behind it differs. The first compressed part has to start
    /// with a zlib header.
    private static func checkStart(_ source: RandomSource, _ name: String, _ parts: [PupPart]) throws {
        guard let part = parts.first(where: { $0.isCompressed && !$0.isBlocked && $0.storedSize >= 2 }) else { return }
        let start = try source.readAt(part.offset, 2)
        if start[0] & 0x0F != 8 || start.u16be(0) % 31 != 0 { throw encrypted(name) }
    }

    fileprivate static func damaged() -> FormatException { FormatException(t("The compressed block is damaged.")) }

    private static func encrypted(_ name: String) -> UserException {
        UserException(t("{0} is encrypted or damaged. Only decrypted files can be split. They are created on a console and usually end with .PUP.dec.", name))
    }

    /// The container has a list of positions in sectors, sizes in bytes and names.
    private static func readContainer(_ source: RandomSource, _ name: String, _ count: Int) throws -> [PupPart] {
        if count == 0 { throw UserException(t("{0} is empty.", name)) }
        return try (0..<count).map { i in
            let entry = try source.readAt(headerSize + i * containerEntrySize, containerEntrySize)
            let offset = entry.u32le(0) * containerSector
            let size = entry.u32le(4)
            if offset + size > source.size { throw UserException(t("{0} is incomplete or damaged.", name)) }
            let own = String(decoding: entry[16..<48].prefix { $0 != 0 }.map { $0 < 128 ? $0 : 63 }, as: UTF8.self)
            return PupPart(index: i, flags: 0, offset: offset, storedSize: size, size: size, name: FileNames.clean(own, fallback: "part\(i + 1).PUP"))
        }
    }

    private static func giveNames(_ parts: [PupPart], _ isPs5: Bool) -> [PupPart] {
        struct Number: Hashable {
            let name: String
            let id: Int
        }
        var named = parts.filter { !$0.isSpecial }
        for (i, part) in named.enumerated() {
            if part.isTable, let owner = parts.at(part.id), owner.isBlocked {
                named[i].name = "\(tableFolder)\(part.id)_for_\(owner.id).img"
            } else {
                named[i].name = isPs5 ? "parts/\(part.id).bin" : nameOf(part.id) ?? "unknown/\(part.id).img"
            }
        }
        // Several parts belong to the same device, for example one per hardware revision. They get their number, so none replaces another.
        let byName = Dictionary(grouping: named, by: \.name)
        let byNumber = Dictionary(grouping: named) { Number(name: $0.name, id: $0.id) }
        return named.map { part in
            if byName[part.name]!.count == 1 { return part }
            var part = part
            let isUnique = byNumber[Number(name: part.name, id: part.id)]!.count == 1
            part.name = withNumber(part.name, isUnique ? "\(part.id)" : "\(part.id)_\(part.index)")
            return part
        }
    }

    /// "orbis_swu.self" becomes "orbis_swu_512.self". The device names have no real ending.
    private static func withNumber(_ name: String, _ number: String) -> String {
        let (stem, ending) = FileNames.split(name)
        return [".bin", ".img", ".self", ".xml"].contains(ending) ? "\(stem)_\(number)\(ending)" : "\(name)_\(number)"
    }

    /// Usual file names of the PS4 parts, as other programs use them, too.
    private static func nameOf(_ id: Int) -> String? {
        switch id {
        case 3: "wlan_firmware.bin"
        case 5: "secure_modules.bin"
        case 6: "system_fs_image.img"
        case 8: "eap_fs_image.img"
        case 9: "recovery_fs_image.img"
        case 11: "preinst_fs_image.img"
        case 12: "system_ex_fs_image.img"
        case 34: "torus2_firmware.bin"
        case 257: "eula.xml"
        case 512, 514: "orbis_swu.self"
        case 3337: "cp_firmware.bin"
        case 1, 13, 32, 36, 40, 42, 44, 46: "dev/sflash0s0x32b"
        case 2, 14, 33, 37, 43: "dev/sflash0s0x33"
        case 48: "dev/sflash0s0x38"
        case 4, 35, 38, 39, 45: "dev/sflash0s1.cryptx2b"
        case 10: "dev/sflash0s1.cryptx40"
        case 7: "dev/da0x2"
        case 16...22: "dev/sbram0"
        case 3328, 3335, 3336: "dev/sc_fw_update0"
        case 3329: "dev/cd0"
        case 3330: "dev/da0"
        case 15, 782, 783: "test"
        case 769, 770: "update"
        default: nil
        }
    }

    // Extracting

    /// Writes the parts into a folder. A part that cannot be read does not stop the others.
    /// - Parameter withTables: Also writes the block tables, which only matter for research.
    func extract(_ folder: StorageFolder, _ withTables: Bool, _ operation: Operation) throws -> PupResult {
        let chosen = parts.filter { withTables || !$0.name.hasPrefix(Self.tableFolder) }
        // Damaged sizes can be so large that their sum does not fit into a number.
        let total = max(1, chosen.reduce(0) { $1.size > Int.max - $0 ? Int.max : $0 + $1.size })
        try folder.requireSpace(total)
        let writer = FolderWriter(folder)
        var failed: [String] = []
        var done = 0
        for part in chosen {
            let facts = [
                isContainer ? nil : t("part {0}", part.id), ByteSize.format(part.size), part.isBlocked ? t("in blocks") : nil, part.isCompressed ? t("compressed") : nil,
            ]
            operation.log(Texts.titled(part.name, Texts.listOf(facts)))
            try operation.report(done, total, text: t("Extracting {0}", part.name))
            do {
                try writer.write(part.name) { try write(part, $0, operation, done, total) }
            } catch where error is FormatException || error is EOFException {
                failed.append(part.name)
                operation.log(t("{0} could not be unpacked: {1}", part.name, describe(error)))
            }
            // The upper half stays free, so the progress inside of a part cannot be too large for a number.
            done = part.size > Int.max / 2 - done ? Int.max / 2 : done + part.size
        }
        try operation.report(1, 1)
        return PupResult(written: chosen.count - failed.count, failed: failed)
    }

    private func write(_ part: PupPart, _ output: TargetOutput, _ operation: Operation, _ done: Int, _ total: Int) throws {
        if !part.isCompressed { return try source.copyTo(output, operation, position: part.offset, count: part.storedSize, doneBefore: done, total: total) }
        if part.isBlocked { return try writeBlocks(part, output, operation, done, total) }
        var left = part.size
        if left == 0 { return }
        let end = try ZlibReader.read(source, part.offset, part.storedSize) { data, count in
            if count > left { throw PupFile.damaged() }
            try output.write(data, 0, count)
            left -= count
            try operation.report(done + (part.size - left), total)
        }
        if end == .damaged { throw PupFile.damaged() }
        if left > 0 { throw EOFException() }
    }

    /// Every block is stored as it is or as zlib data. The table holds a checksum per block and then position and length per block. Lengths are filled up to
    /// 16 bytes, the lowest four bits tell how many bytes were added.
    private func writeBlocks(_ part: PupPart, _ output: TargetOutput, _ operation: Operation, _ done: Int, _ total: Int) throws {
        let blockSize = part.blockSize
        let count = part.size == 0 ? 0 : (part.size - 1) / blockSize + 1
        guard let table = parts.first(where: { $0.isTable && $0.id == part.index }) else { throw FormatException(t("The table of its blocks is missing.")) }
        if count > Self.maxBlocks { throw FormatException(t("The table of its blocks is too large.")) }
        let places = try readPlaces(table, count, operation)
        let blocks = PupBlockReader(source, output)
        defer { blocks.close() }
        var position = part.offset
        for i in 0..<count {
            let before = i * blockSize
            try operation.report(done + before, total)
            let wanted = min(blockSize, part.size - before)
            let offset = places.u32le(i * 8)
            let size = places.u32le(i * 8 + 4)
            let padded = size & ~0xF
            let used = padded - (size & 0xF)
            // The first block has the offset 0 and starts with the part. Blocks without offset follow the one before.
            if offset != 0 { position = part.offset + offset }
            if used == wanted {
                try blocks.copy(position, wanted)
                position += padded
            } else if try blocks.inflate(position, used, wanted) {
                position += padded
            } else {
                // The last block is stored without filling when packing does not make it smaller.
                if size != wanted { throw FormatException(t("Block {0} is damaged.", i)) }
                try output.seek(before)
                try blocks.copy(position, wanted)
                position += size
            }
        }
    }

    /// Position and length of each block. The checksums in front of them are not needed.
    private func readPlaces(_ table: PupPart, _ count: Int, _ operation: Operation) throws -> [UInt8] {
        let start = count * Self.hashSize
        let size = start + count * 8
        if (table.isCompressed ? table.size : table.storedSize) < size { throw FormatException(t("The table of its blocks is too short.")) }
        if !table.isCompressed { return try source.readAt(table.offset + start, size - start) }
        var places = bytes(size - start)
        var position = 0
        let end = try ZlibReader.read(source, table.offset, table.storedSize) { data, length in
            try operation.throwIfCancelled()
            let from = max(position, start)
            let to = min(position + length, size)
            if from < to { places.put(from - start, data, from: from - position, count: to - from) }
            position += length
        }
        if end == .damaged { throw PupFile.damaged() }
        if position < size { throw EOFException() }
        return places
    }
}

/// Copies and decompresses blocks with the same buffers.
private final class PupBlockReader: Closeable {
    private let source: RandomSource
    private let output: TargetOutput
    private let inflater = Inflater()
    /// Reads the data behind the header of two bytes and does not compare the checksum.
    private let unchecked = Inflater(raw: true)
    private var packed = bytes(1 << 16)
    private var plain = bytes(1 << 16)

    init(_ source: RandomSource, _ output: TargetOutput) {
        self.source = source
        self.output = output
    }

    func close() {
        inflater.close()
        unchecked.close()
    }

    func copy(_ position: Int, _ count: Int) throws {
        var done = 0
        while done < count {
            let read = try source.read(position + done, &plain, count: min(count - done, plain.count))
            if read <= 0 { throw EOFException() }
            try output.write(plain, 0, read)
            done += read
        }
    }

    /// Decompresses a block. False when it is not zlib data of the wanted size. Then a part of it can be written already, and it can still be a block that is
    /// stored as it is. Fails when the block has this size, but a wrong checksum.
    func inflate(_ position: Int, _ length: Int, _ wanted: Int) throws -> Bool {
        if length <= 2 || length > source.size - position { return false }
        do {
            return try fills(inflater, position, length, wanted) { try output.write(plain, 0, $0) }
        } catch is DataFormatException {
            do {
                if try fills(unchecked, position + 2, length - 2, wanted, { _ in }) { throw PupFile.damaged() }
            } catch is DataFormatException {}
            return false
        }
    }

    /// True when the data has the wanted size. Reads up to its end, because the checksum is behind the last byte.
    private func fills(_ inflater: Inflater, _ position: Int, _ length: Int, _ wanted: Int, _ sink: (Int) throws -> Void) throws -> Bool {
        inflater.reset()
        var at = 0
        var done = 0
        while !inflater.isFinished {
            let count = try inflater.inflate(&plain)
            if count > 0 {
                done += count
                if done > wanted { return false }
                try sink(count)
                continue
            }
            if inflater.isFinished || inflater.needsDictionary || at >= length { break }
            let read = try source.read(position + at, &packed, count: min(length - at, packed.count))
            if read <= 0 { break }
            inflater.setInput(packed, count: read)
            at += read
        }
        return done == wanted
    }
}
