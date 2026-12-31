import Foundation

/// Unpacks an XZ file. Files with several streams one after the other are fine, too.
final class XzInput: ByteInput {
    /// Counts the bytes, because the sizes at the end of the file have to fit.
    private final class Counter: ByteInput {
        private let input: BufferedInput
        private(set) var count = 0

        init(_ input: ByteInput) { self.input = BufferedInput(input) }

        override func read(_ target: UnsafeMutableRawPointer, _ count: Int) throws -> Int {
            let read = try input.read(target, count)
            if read > 0 { self.count += read }
            return read
        }

        override func read() throws -> Int {
            let byte = try input.read()
            if byte >= 0 { count += 1 }
            return byte
        }

        override func close() { input.close() }
    }

    /// The checksum behind each block.
    private enum Check {
        case crc32(Crc32)
        case crc64(Crc64)
        case sha256(Digest)
        /// One that this program does not know.
        case other

        init(_ kind: Int) {
            switch kind {
            case 1: self = .crc32(Crc32())
            case 4: self = .crc64(Crc64())
            case 10: self = .sha256(Digests.sha256())
            default: self = .other
            }
        }

        func update(_ data: UnsafeRawBufferPointer) {
            switch self {
            case .crc32(let crc): crc.update(data)
            case .crc64(let crc): crc.update(data)
            case .sha256(let digest): digest.update(data)
            case .other: break
            }
        }

        func fits(_ expected: [UInt8]) -> Bool {
            switch self {
            case .crc32(let crc): expected.u32le(0) == crc.value
            case .crc64(let crc): UInt64(bitPattern: Int64(expected.i64le(0))) == crc.value
            case .sha256(let digest): expected == digest.digest()
            case .other: true
            }
        }
    }

    /// What the list at the end of a stream has to say about its blocks.
    private struct Blocks {
        var count = 0
        private let crc = Crc32()

        mutating func add(_ packed: Int, _ unpacked: Int) {
            var numbers = bytes(16)
            numbers.putI64le(0, packed)
            numbers.putI64le(8, unpacked)
            crc.update(numbers)
            count += 1
        }

        func fits(_ other: Blocks) -> Bool { count == other.count && crc.value == other.crc.value }
    }

    private static let magic: [UInt8] = [0xFD, 0x37, 0x7A, 0x58, 0x5A, 0]
    private let input: Counter
    /// Bytes 7 and 8 of the stream. They are repeated at its end.
    private var flags: [UInt8] = []
    private var checkSize = 0
    private var blocks = Blocks()

    // The current block.
    private var content: ByteInput?
    private var check = Check.other
    private var blockStart = 0
    private var headSize = 0
    private var packedSize: Int?
    private var unpackedSize: Int?
    private var done = 0
    private var hasEnded = false

    init(_ input: ByteInput) throws {
        self.input = Counter(input)
        super.init()
        try readHead(self.input.readUpTo(12))
    }

    override func close() { input.close() }

    override func read(_ target: UnsafeMutableRawPointer, _ count: Int) throws -> Int {
        if count == 0 { return 0 }
        while !hasEnded {
            guard let content else {
                try nextBlock()
                continue
            }
            let read = try content.read(target, count)
            if read > 0 {
                check.update(UnsafeRawBufferPointer(start: target, count: read))
                done += read
                return read
            }
            try endBlock()
        }
        return -1
    }

    private static func damage() -> DataFormatException { DataFormatException("The XZ file is damaged.") }

    private func readHead(_ head: [UInt8]) throws {
        if head.count < 12 || !head.hasAt(0, Self.magic) || head.u32le(8) != crc32(head, offset: 6, count: 2) { throw Self.damage() }
        flags = head.part(6, 2)
        if flags[0] != 0 || flags[1] > 15 { throw Self.damage() }
        checkSize = flags[1] == 0 ? 0 : 4 << ((Int(flags[1]) - 1) / 3)
        blocks = Blocks()
    }

    private func byte() throws -> Int {
        let byte = try input.read()
        if byte < 0 { throw EOFException() }
        return byte
    }

    /// Everything in the file is filled up with zeros to multiples of four bytes.
    private func skipPadding(from start: Int) throws {
        while (input.count - start) % 4 != 0 { if try byte() != 0 { throw Self.damage() } }
    }

    private func nextBlock() throws {
        blockStart = input.count
        let size = try byte()
        if size == 0 { return try endStream() }
        headSize = (size + 1) * 4
        let head = try [UInt8(size)] + input.readExactly(headSize - 1)
        if head.u32le(headSize - 4) != crc32(head, count: headSize - 4) { throw Self.damage() }
        var numbers = NumberReader(head.part(0, headSize - 4), position: 2)
        packedSize = head[1] & 0x40 != 0 ? try numbers.next() : nil
        unpackedSize = head[1] & 0x80 != 0 ? try numbers.next() : nil
        if head[1] & 0x3C != 0 { throw Self.damage() }
        var filters: [(id: Int, properties: [UInt8])] = []
        for _ in 0...head[1] & 3 {
            let id = try numbers.next()
            filters.append((id, try numbers.bytes(numbers.next())))
        }
        // The last one unpacks, the others change the unpacked data.
        guard let packer = filters.popLast(), packer.id == 0x21, packer.properties.count == 1 else { throw Self.damage() }
        var content: ByteInput = try Lzma2Input(input, packer.properties.u8(0), total: unpackedSize)
        for filter in filters.reversed() { content = try Self.filtered(content, filter.id, filter.properties) }
        self.content = content
        check = Check(Int(flags[1]))
        done = 0
    }

    private static func filtered(_ content: ByteInput, _ id: Int, _ properties: [UInt8]) throws -> ByteInput {
        if id == 3 {
            if properties.count != 1 { throw damage() }
            return DeltaInput(content, properties.u8(0) + 1)
        }
        let kinds: [Int: BranchKind] = [4: .x86, 5: .powerPc, 6: .ia64, 7: .arm, 8: .armThumb, 9: .sparc, 10: .arm64, 11: .riscV]
        guard let kind = kinds[id], properties.isEmpty || properties.count == 4 else { throw damage() }
        return try BranchInput(content, kind, start: properties.isEmpty ? 0 : properties.u32le(0))
    }

    private func endBlock() throws {
        content = nil
        let packed = input.count - blockStart - headSize
        if packedSize ?? packed != packed || unpackedSize ?? done != done { throw Self.damage() }
        try skipPadding(from: blockStart)
        if checkSize > 0, try !check.fits(input.readExactly(checkSize)) { throw DataFormatException("The checksum of a block is wrong.") }
        blocks.add(headSize + packed + checkSize, done)
    }

    /// Reads the list of the blocks and the end of the stream. Its first byte was read already.
    private func endStream() throws {
        let start = input.count - 1
        let crc = Crc32()
        crc.update([0])

        func number() throws -> Int {
            var value = 0
            for i in 0..<9 {
                let byte = try byte()
                crc.update([UInt8(byte)])
                value |= (byte & 0x7F) << (7 * i)
                if byte & 0x80 == 0 { return value }
            }
            throw Self.damage()
        }

        let count = try number()
        if count != blocks.count { throw Self.damage() }
        var listed = Blocks()
        for _ in 0..<count { listed.add(try number(), try number()) }
        if !listed.fits(blocks) { throw Self.damage() }
        while (input.count - start) % 4 != 0 {
            if try byte() != 0 { throw Self.damage() }
            crc.update([0])
        }
        let listSize = input.count - start + 4
        if try input.readExactly(4).u32le(0) != crc.value { throw Self.damage() }
        let end = try input.readExactly(12)
        let fits = end.hasAt(10, "YZ") && end.u32le(0) == crc32(end, offset: 4, count: 6) && end.part(8, 2) == flags && (end.u32le(4) + 1) * 4 == listSize
        if !fits { throw Self.damage() }
        try nextStream()
    }

    /// Between two streams there can be zeros, always a multiple of four.
    private func nextStream() throws {
        while true {
            let part = try input.readUpTo(4)
            if part.isEmpty {
                hasEnded = true
                return
            }
            if part.count < 4 { throw Self.damage() }
            if part.contains(where: { $0 != 0 }) { return try readHead(part + input.readUpTo(8)) }
        }
    }
}

/// Reads the numbers of an XZ block: seven bits in each byte, the lowest first.
private struct NumberReader {
    private let data: [UInt8]
    private var position: Int

    init(_ data: [UInt8], position: Int) {
        self.data = data
        self.position = position
    }

    mutating func next() throws -> Int {
        var value = 0
        for i in 0..<9 {
            guard let byte = data.at(position) else { break }
            position += 1
            value |= Int(byte & 0x7F) << (7 * i)
            if byte & 0x80 == 0 { return value }
        }
        throw DataFormatException("The XZ file is damaged.")
    }

    mutating func bytes(_ count: Int) throws -> [UInt8] {
        if count > data.count - position { throw DataFormatException("The XZ file is damaged.") }
        position += count
        return data.part(position - count, count)
    }
}
