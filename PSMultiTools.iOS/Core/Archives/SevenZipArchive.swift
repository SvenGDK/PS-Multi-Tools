import Foundation

/// Reads a 7z archive. Its files are in blocks, and each block is one packed stream for all of its files.
final class SevenZipArchive {
    struct Entry {
        fileprivate(set) var name = ""
        fileprivate(set) var size = 0
        fileprivate(set) var isFolder = false
        /// The entry deletes a file of an older archive.
        fileprivate(set) var isDeletion = false
        /// The rights of a Unix file in the upper half and the attributes of Windows in the lower one, nil when there are none.
        fileprivate(set) var attributes: Int?
        /// Time of the last change in milliseconds since 1970, 0 when it is not known.
        fileprivate(set) var time = 0
        fileprivate var hasContent = true
        fileprivate var crc: Int?

        var isLink: Bool { (attributes ?? 0) >> 28 == 0xA }
    }

    private struct Coder {
        var method: [UInt8] = []
        var properties: [UInt8] = []
        var inputs = 1
    }

    /// A block of files and the way to unpack it.
    private struct Block {
        var coders: [Coder] = []
        /// Which coder an input gets its data from. The inputs of all coders are counted together.
        var links: [Int: Int] = [:]
        /// The inputs that get their data from the archive.
        var packedInputs: [Int] = []
        /// By coder.
        var sizes: [Int] = []
        var crc: Int?
        var fileCount = 1
        /// Number of its first packed stream.
        var firstStream = 0

        /// The coder whose data no other one takes.
        var main: Int { coders.indices.first { !links.values.contains($0) } ?? 0 }
        var size: Int { sizes[main] }
        var isEncrypted: Bool { coders.contains { $0.method == [6, 0xF1, 7, 1] } }
    }

    private struct Streams {
        /// Places and sizes of the packed streams.
        var packed: [(start: Int, size: Int)] = []
        var blocks: [Block] = []
        /// Sizes and checksums of the files in the blocks.
        var files: [(size: Int, crc: Int?)] = []
    }

    private static let headSize = 32
    private static let magic: [UInt8] = [0x37, 0x7A, 0xBC, 0xAF, 0x27, 0x1C]
    /// The list of an archive with a million files has about 100 MB.
    private static let mostList = 256 << 20

    private let source: RandomSource
    private var streams = Streams()
    private var hasSecretList = false
    private(set) var entries: [Entry] = []

    // Where the reader is.
    private var nextEntry = 0
    private var nextBlock = 0
    /// The unpacked data of the current block, the number of its files that are still to come, and the current one.
    private var block: ByteInput?
    private var filesLeft = 0
    private var file: ByteInput?

    init(_ source: RandomSource) throws {
        self.source = source
        let head = try source.readUpTo(0, Self.headSize)
        if head.count < Self.headSize || !head.hasAt(0, Self.magic) || head[6] != 0 || head.u32le(8) != crc32(head, offset: 12, count: 20) { throw Self.damage() }
        let offset = head.i64le(12)
        let size = head.i64le(20)
        if offset < 0 || size < 0 || offset > source.size - Self.headSize || size > source.size - Self.headSize - offset || size > Self.mostList { throw Self.damage() }
        // An archive without files has no list.
        if size == 0 { return }
        var list = try source.readAt(Self.headSize + offset, size)
        if crc32(list) != head.u32le(28) { throw DataFormatException("The checksum of the list is wrong.") }
        // The list can be packed itself, also several times.
        for _ in 0..<4 where list[0] == 0x17 {
            var reader = Reader(list, position: 1)
            let streams = try readStreams(&reader)
            guard let block = streams.blocks.first, block.size <= Self.mostList, block.size > 0 else { throw Self.damage() }
            // Only the names are secret then, but nobody can go on without them.
            if block.isEncrypted {
                hasSecretList = true
                return
            }
            let content = try open(block, streams)
            defer { content.close() }
            list = try content.readAll()
            if let crc = block.crc, crc != crc32(list) { throw DataFormatException("The checksum of the list is wrong.") }
        }
        if list[0] != 1 { throw Self.damage() }
        try readList(list)

        let filled = entries.indices.filter { entries[$0].hasContent }
        if filled.count > streams.files.count { throw Self.damage() }
        for (index, file) in zip(filled, streams.files) {
            entries[index].size = file.size
            entries[index].crc = file.crc
        }
    }

    /// True when at least a part of the archive needs a password.
    var isEncrypted: Bool { hasSecretList || streams.blocks.contains(where: \.isEncrypted) }

    fileprivate static func damage() -> DataFormatException { DataFormatException("The 7z archive is damaged.") }

    /// The numbers of the list. Every access behind its end is an error.
    private struct Reader {
        private let data: [UInt8]
        private(set) var position: Int

        init(_ data: [UInt8], position: Int) {
            self.data = data
            self.position = position
        }

        var left: Int { data.count - position }

        mutating func bytes(_ count: Int) throws -> [UInt8] {
            if count < 0 || count > left { throw damage() }
            position += count
            return data.part(position - count, count)
        }

        mutating func byte() throws -> Int {
            if left == 0 { throw damage() }
            position += 1
            return Int(data[position - 1])
        }

        /// The highest bits of the first byte tell how many bytes follow. The rest of it has the highest bits of the number.
        mutating func number() throws -> Int {
            let first = try byte()
            var value = 0
            for i in 0..<8 {
                let mask = 0x80 >> i
                if first & mask == 0 { return value | (first & (mask - 1)) << (8 * i) }
                value |= try byte() << (8 * i)
            }
            if value < 0 { throw damage() }
            return value
        }

        /// A number of things that need at least one byte each.
        mutating func count() throws -> Int {
            let count = try number()
            if count > left { throw damage() }
            return count
        }

        /// One bit for each thing, highest bit first.
        mutating func flags(_ count: Int) throws -> [Bool] {
            let packed = try bytes((count + 7) / 8)
            return (0..<count).map { packed[$0 / 8] & 0x80 >> UInt8($0 % 8) != 0 }
        }

        /// The same with a byte in front that tells if all bits are set.
        mutating func optionalFlags(_ count: Int) throws -> [Bool] { try byte() != 0 ? [Bool](repeating: true, count: count) : flags(count) }

        mutating func checksums(_ count: Int) throws -> [Int?] {
            let flags = try optionalFlags(count)
            return try flags.map { $0 ? try bytes(4).u32le(0) : nil }
        }

        mutating func expect(_ kind: Int) throws { if try byte() != kind { throw damage() } }
    }

    // MARK: The list

    private func readList(_ list: [UInt8]) throws {
        var reader = Reader(list, position: 1)
        while true {
            switch try reader.byte() {
            case 0: return
            case 2:
                while try reader.byte() != 0 { _ = try reader.bytes(reader.number()) }
            case 3: _ = try readStreams(&reader)
            case 4: streams = try readStreams(&reader)
            case 5: try readFiles(&reader)
            default: throw Self.damage()
            }
        }
    }

    private func readStreams(_ reader: inout Reader) throws -> Streams {
        var streams = Streams()
        var hasFiles = false
        while true {
            switch try reader.byte() {
            case 0:
                if !hasFiles { streams.files = streams.blocks.map { ($0.size, $0.crc) } }
                return streams
            case 6: try readPacked(&reader, &streams)
            case 7: try readBlocks(&reader, &streams)
            case 8:
                try readParts(&reader, &streams)
                hasFiles = true
            default: throw Self.damage()
            }
        }
    }

    private func readPacked(_ reader: inout Reader, _ streams: inout Streams) throws {
        var place = try reader.number()
        if place > source.size - Self.headSize { throw Self.damage() }
        place += Self.headSize
        let count = try reader.count()
        while true {
            switch try reader.byte() {
            case 0: return
            case 9:
                for _ in 0..<count {
                    let size = try reader.number()
                    if size > source.size - place { throw EOFException() }
                    streams.packed.append((place, size))
                    place += size
                }
            case 10: _ = try reader.checksums(count)
            default: throw Self.damage()
            }
        }
    }

    private func readBlocks(_ reader: inout Reader, _ streams: inout Streams) throws {
        try reader.expect(11)
        let count = try reader.count()
        // The list could stand elsewhere, but no program does that.
        try reader.expect(0)
        var stream = 0
        for _ in 0..<count {
            var block = try readBlock(&reader)
            block.firstStream = stream
            stream += block.packedInputs.count
            streams.blocks.append(block)
        }
        if stream > streams.packed.count { throw Self.damage() }
        try reader.expect(12)
        for i in 0..<count { for _ in streams.blocks[i].coders { streams.blocks[i].sizes.append(try reader.number()) } }
        while true {
            switch try reader.byte() {
            case 0: return
            case 10: for (i, crc) in try reader.checksums(count).enumerated() { streams.blocks[i].crc = crc }
            default: throw Self.damage()
            }
        }
    }

    private func readBlock(_ reader: inout Reader) throws -> Block {
        var block = Block()
        let coderCount = try reader.count()
        if !(1...32).contains(coderCount) { throw Self.damage() }
        var inputs = 0
        for _ in 0..<coderCount {
            let flags = try reader.byte()
            var coder = Coder()
            coder.method = try reader.bytes(flags & 15)
            if flags & 0x10 != 0 {
                coder.inputs = try reader.count()
                // No coder has more than one output.
                if try reader.number() != 1 || coder.inputs > 32 { throw Self.damage() }
            }
            if flags & 0x20 != 0 { coder.properties = try reader.bytes(reader.number()) }
            if flags & 0x80 != 0 { throw Self.damage() }
            inputs += coder.inputs
            block.coders.append(coder)
        }
        if inputs < coderCount { throw Self.damage() }
        for _ in 0..<coderCount - 1 {
            let input = try reader.number()
            let coder = try reader.number()
            if input >= inputs || coder >= coderCount || block.links[input] != nil || block.links.values.contains(coder) { throw Self.damage() }
            block.links[input] = coder
        }
        let packedCount = inputs - (coderCount - 1)
        if packedCount == 1 {
            block.packedInputs = (0..<inputs).filter { block.links[$0] == nil }
        } else {
            for _ in 0..<packedCount { block.packedInputs.append(try reader.number()) }
        }
        return block
    }

    /// How the content of the blocks is divided into files.
    private func readParts(_ reader: inout Reader, _ streams: inout Streams) throws {
        var kind = try reader.byte()
        if kind == 13 {
            for i in streams.blocks.indices {
                let count = try reader.number()
                if count > reader.left + 1 { throw Self.damage() }
                streams.blocks[i].fileCount = count
            }
            kind = try reader.byte()
        }
        // The size of the last file of a block is the rest of the block.
        for block in streams.blocks where block.fileCount > 0 {
            var rest = block.size
            for _ in 0..<block.fileCount - 1 {
                let size = kind == 9 ? try reader.number() : 0
                if size > rest { throw Self.damage() }
                streams.files.append((size, nil))
                rest -= size
            }
            streams.files.append((rest, block.fileCount == 1 ? block.crc : nil))
        }
        if kind == 9 { kind = try reader.byte() }
        while kind != 0 {
            if kind == 10 {
                let missing = streams.files.indices.filter { streams.files[$0].crc == nil }
                for (i, crc) in zip(missing, try reader.checksums(missing.count)) { streams.files[i].crc = crc }
            } else {
                _ = try reader.bytes(reader.number())
            }
            kind = try reader.byte()
        }
    }

    private func readFiles(_ reader: inout Reader) throws {
        let count = try reader.count()
        entries = [Entry](repeating: Entry(), count: count)
        var empty: [Int] = []
        var emptyFiles: [Bool] = []
        var deletions: [Bool] = []
        while true {
            let kind = try reader.byte()
            if kind == 0 { break }
            let size = try reader.number()
            var part = Reader(try reader.bytes(size), position: 0)
            switch kind {
            case 14:
                let flags = try part.flags(count)
                empty = flags.indices.filter { flags[$0] }
            case 15: emptyFiles = try part.flags(empty.count)
            case 16: deletions = try part.flags(empty.count)
            case 17: try readNames(&part)
            case 20: try readValues(&part, 8) { entries[$0].time = WindowsTime.milliseconds($1.i64le(0)) }
            case 21: try readValues(&part, 4) { entries[$0].attributes = $1.u32le(0) }
            // Other times, places in the archive and padding.
            default: break
            }
        }
        for (i, index) in empty.enumerated() {
            entries[index].hasContent = false
            entries[index].isFolder = !(emptyFiles.at(i) ?? false)
            entries[index].isDeletion = deletions.at(i) ?? false
        }
    }

    /// Names in UTF-16, each with a zero behind it.
    private func readNames(_ reader: inout Reader) throws {
        try reader.expect(0)
        let data = try reader.bytes(reader.left & ~1)
        var name: [UInt16] = []
        var index = 0
        for place in stride(from: 0, to: data.count, by: 2) where index < entries.count {
            let unit = UInt16(data.u16le(place))
            if unit != 0 {
                name.append(unit)
                continue
            }
            entries[index].name = String(decoding: name, as: UTF16.self)
            name = []
            index += 1
        }
        if index < entries.count { throw Self.damage() }
    }

    /// Values that not every file has to have.
    private func readValues(_ reader: inout Reader, _ size: Int, _ take: (Int, [UInt8]) -> Void) throws {
        let flags = try reader.optionalFlags(entries.count)
        try reader.expect(0)
        for i in entries.indices where flags[i] { take(i, try reader.bytes(size)) }
    }

    // MARK: The content

    /// The next entry and its content, nil at the end. The files of a block are packed together, so they can only be read in this order.
    func next() throws -> (entry: Entry, content: ByteInput)? {
        // The rest of a file that nobody wanted.
        _ = try file?.skip(Int.max)
        file = nil
        if nextEntry == entries.count { return nil }
        let entry = entries[nextEntry]
        nextEntry += 1
        if !entry.hasContent { return (entry, inputOf([])) }
        while filesLeft == 0 {
            block?.close()
            let next = streams.blocks[nextBlock]
            nextBlock += 1
            filesLeft = next.fileCount
            block = filesLeft > 0 ? try open(next, streams) : nil
        }
        filesLeft -= 1
        let sized = SizedInput(block!, entry.size)
        let content = entry.crc.map { CheckedInput(sized, $0) } ?? sized
        file = content
        return (entry, content)
    }

    private func open(_ block: Block, _ streams: Streams) throws -> ByteInput {
        var firstInputs: [Int] = []
        var inputs = 0
        for coder in block.coders {
            firstInputs.append(inputs)
            inputs += coder.inputs
        }

        /// The unpacked data of a coder.
        func output(_ index: Int) throws -> ByteInput {
            let coder = block.coders[index]
            let inputs = try (firstInputs[index]..<firstInputs[index] + coder.inputs).map { input in
                if let link = block.links[input] { return try output(link) }
                guard let place = block.packedInputs.firstIndex(of: input) else { throw Self.damage() }
                let stream = streams.packed[block.firstStream + place]
                return BufferedInput(SourceInput(source, position: stream.start, end: stream.start + stream.size), size: 1 << 17)
            }
            return SizedInput(try Self.decoder(coder, inputs, block.sizes[index]), block.sizes[index])
        }

        return try output(block.main)
    }

    private static func decoder(_ coder: Coder, _ inputs: [ByteInput], _ size: Int) throws -> ByteInput {
        let input = inputs[0]
        let properties = coder.properties
        if coder.method == [3, 3, 1, 0x1B] {
            if inputs.count != 4 { throw damage() }
            return try Bcj2Input(inputs[0], inputs[1], inputs[2], inputs[3], size)
        }
        if inputs.count != 1 { throw damage() }
        switch coder.method {
        case [0]: return input
        case [0x21]:
            guard let dictionary = properties.first else { throw damage() }
            return try Lzma2Input(input, Int(dictionary), total: size)
        case [3, 1, 1]: return try LzmaInput(input, properties, size)
        case [4, 1, 8]: return InflaterInput(input, inflater: Inflater(raw: true))
        case [4, 1, 9]: return try Deflate64Input(input)
        case [4, 2, 2]: return try Bzip2Input(input)
        case [3]:
            guard let distance = properties.first else { throw damage() }
            return DeltaInput(input, Int(distance) + 1)
        case [4], [3, 3, 1, 3]: return try branches(input, .x86, properties)
        case [5], [3, 3, 2, 5]: return try branches(input, .powerPc, properties)
        case [6], [3, 3, 4, 1]: return try branches(input, .ia64, properties)
        case [7], [3, 3, 5, 1]: return try branches(input, .arm, properties)
        case [8], [3, 3, 7, 1]: return try branches(input, .armThumb, properties)
        case [9], [3, 3, 8, 5]: return try branches(input, .sparc, properties)
        case [10]: return try branches(input, .arm64, properties)
        case [11]: return try branches(input, .riscV, properties)
        default: throw DataFormatException("Compression method \(coder.method.toHex()) is unknown.")
        }
    }

    /// The properties can have the place of the first byte in the program.
    private static func branches(_ input: ByteInput, _ kind: BranchKind, _ properties: [UInt8]) throws -> ByteInput {
        try BranchInput(input, kind, start: properties.count == 4 ? properties.u32le(0) : 0)
    }
}
