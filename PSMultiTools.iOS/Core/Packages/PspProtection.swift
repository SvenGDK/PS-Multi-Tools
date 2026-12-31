// The keys, the formats and the order of the steps come from pkg2zip (pkg2zip_psp.c and pkg2zip_aes.c), https://github.com/lusid1/pkg2zip.
// It is in the public domain. The code in this file is new.
import Foundation

/// The second protection of files in packages for the PSP. Its keys are the same for all games and are in every PSP.
enum PspProtection {
    private static let key38 = parseHex("12468D7E1C42209BBA5426835EB03303")!
    private static let key39 = parseHex("C43BB6D653EE67493EA95FBC0CED6F8A")!
    private static let key63 = parseHex("9C9B1372F8C640CF1C62F5D592DDB582")!
    private static let hash3 = parseHex("E350ED1D910A1FD029BB1C3EF34077FB")!
    private static let hash4 = parseHex("135FA47CAB395BA476B8CCA98F3A0445")!
    private static let hash5 = parseHex("678D7FA32A9CA0D1508AD8385E4B017E")!
    private static let pgdMagic = "\0PGD"
    fileprivate static let pgdSize = 0x90

    /// The key stream of one file. The stream is the decryption of counted blocks, each combined with the one before. Several threads can use it.
    final class Stream: Sendable {
        private let start: [UInt8]

        fileprivate init(_ start: [UInt8]) { self.start = start }

        /// Decrypts bytes in place. `block` is the number of the first 16 bytes in the file.
        func process(_ block: Int, _ data: inout [UInt8], _ offset: Int, _ count: Int) {
            precondition(offset >= 0 && offset + count <= data.count)
            if count > 0 { data.withUnsafeMutableBytes { process(block, $0.baseAddress! + offset, count) } }
        }

        func process(_ block: Int, _ data: UnsafeMutableRawPointer, _ count: Int) {
            if count <= 0 { return }
            let size = (count + 15) / 16 * 16
            let counters = [UInt8](unsafeUninitializedCapacity: size) { buffer, filled in
                let words = UnsafeMutableRawPointer(buffer.baseAddress!)
                start.withUnsafeBytes { start in
                    for i in 0..<size / 16 {
                        (words + i * 16).copyMemory(from: start.baseAddress!, byteCount: 12)
                        words.storeBytes(of: UInt32(truncatingIfNeeded: block + i + 1).littleEndian, toByteOffset: i * 16 + 12, as: UInt32.self)
                    }
                }
                filled = size
            }
            var before = bytes(16)
            if block != 0 {
                before = start
                before.putI32le(12, block)
            }
            let stream = aesCbc(PspProtection.key63, before, counters, true)
            stream.withUnsafeBytes { stream in
                let stream = stream.baseAddress!
                let whole = count & ~7
                for i in stride(from: 0, to: whole, by: 8) {
                    data.storeBytes(of: (data + i).loadUnaligned(as: UInt64.self) ^ stream.load(fromByteOffset: i, as: UInt64.self), toByteOffset: i, as: UInt64.self)
                }
                for i in whole..<count {
                    data.storeBytes(of: data.load(fromByteOffset: i, as: UInt8.self) ^ stream.load(fromByteOffset: i, as: UInt8.self), toByteOffset: i, as: UInt8.self)
                }
            }
        }
    }

    /// The stream of a file.
    /// - Parameters:
    ///   - mac: Signature of the header, see ``macOf(_:_:)``.
    ///   - key: 16 bytes behind the signed ones.
    ///   - seed: 16 more bytes of the header.
    static func streamOf(_ mac: [UInt8], _ key: [UInt8], _ seed: [UInt8]) -> Stream {
        let start = xor(mac, AesEcb(key: key38, decrypt: true).process(key), seed, hash3, hash5)
        return Stream(xor(AesEcb(key: key39, decrypt: true).process(start), hash4))
    }

    /// The stream of a disc image. Its key has a second encryption.
    static func streamOfImage(_ header: [UInt8]) -> Stream {
        streamOf(macOf(header, 0xC0), AesEcb(key: key63, decrypt: true).process(header.part(0xC0, 16)), header.part(0xA0, 16))
    }

    /// Content of a file with the ending .EDAT, or nil when it has another kind of protection.
    /// The file starts with a header, whose size is in it. A block with the letters PGD and the data follow.
    static func openEdat(_ source: RandomSource) throws -> RandomSource? {
        let start = try source.readUpTo(0, 0x10)
        if start.count < 0x10 { return nil }
        let place = start.u8(0x0C)
        var header = try source.readUpTo(place, pgdSize)
        if header.count < pgdSize || !isPgd(header) { return nil }
        // The signature is the one of the encrypted header.
        let mac = macOf(header, 0x70)
        let key = header.part(0x70, 16)
        streamOf(mac, key, header.part(0x10, 16)).process(0, &header, 0x30, 0x30)
        let size = header.u32le(0x44)
        if header.u32le(0x4C) != pgdSize || size > source.size - place - pgdSize { return nil }
        return EdatSource(source, place + pgdSize, streamOf(mac, key, header.part(0x30, 16)), size)
    }

    /// KEYS.BIN of a PS1 game: with it, the game starts on every PSP. Nil when the disc has another kind of protection.
    static func keysOf(_ disc: RandomSource) throws -> [UInt8]? {
        let magic = try disc.readUpTo(0, 16)
        let place = magic.hasAt(0, "PSTITLE") ? 0x200 : magic.hasAt(0, "PSISO") ? 0x400 : 0
        if place == 0 { return nil }
        let header = try disc.readUpTo(place, pgdSize)
        if header.count < pgdSize || !isPgd(header) { return nil }
        return xor(macOf(header, 0x70), AesEcb(key: key38, decrypt: true).process(header.part(0x70, 16)), hash3)
    }

    private static func isPgd(_ header: [UInt8]) -> Bool { header.hasAt(0, pgdMagic) && header.u32le(4) == 1 && header.u32le(8) == 1 }

    /// AES-CMAC of the first bytes. Their number is a multiple of 16.
    static func macOf(_ data: [UInt8], _ count: Int) -> [UInt8] {
        let key = AesEcb(key: key38, decrypt: false).process(bytes(16))
        var last = bytes(16)
        for i in 0..<16 { last[i] = key[i] << 1 | (i < 15 ? key[i + 1] >> 7 : 0) }
        if key[0] & 0x80 != 0 { last[15] ^= 0x87 }
        var signed = data.part(0, count)
        for i in 0..<16 { signed[count - 16 + i] ^= last[i] }
        return aesCbc(key38, bytes(16), signed, false).part(count - 16, 16)
    }

    private static func xor(_ parts: [UInt8]...) -> [UInt8] { (0..<16).map { i in parts.reduce(0) { $0 ^ $1[i] } } }
}

/// The data of a protected file. Reading decrypts it.
private final class EdatSource: RandomSource {
    private let source: RandomSource
    private let start: Int
    private let stream: PspProtection.Stream
    let size: Int

    init(_ source: RandomSource, _ start: Int, _ stream: PspProtection.Stream, _ size: Int) {
        self.source = source
        self.start = start
        self.stream = stream
        self.size = size
    }

    func read(_ position: Int, _ buffer: UnsafeMutableRawPointer, _ count: Int) throws -> Int {
        if position >= size { return -1 }
        let part = min(count, size - position)
        let skip = position % 16
        var data = try source.readAt(start + position - skip, skip + part)
        stream.process(position / 16, &data, 0, data.count)
        data.withUnsafeBytes { buffer.copyMemory(from: $0.baseAddress! + skip, byteCount: part) }
        return part
    }
}

/// The disc image of a PSP game in the last part of its program (DATA.PSAR), which starts with NPUMDIMG. It has encrypted blocks, most of them also compressed.
final class PspDiscImage {
    private static let magic = "NPUMDIMG"
    private static let headerSize = 0x100
    private static let row = 32
    private static let sector = 2048
    private static let mostSectors = 16
    private static let blocksAtOnce = 16
    /// The mark of a block without encryption.
    private static let plain = 4

    private let source: RandomSource
    private let stream: PspProtection.Stream
    private let blockSize: Int
    private let blocks: Int
    private let table: Int
    /// Size of the image in bytes.
    let size: Int

    private init(_ source: RandomSource, _ header: [UInt8]) throws {
        self.source = source
        stream = PspProtection.streamOfImage(header)
        blockSize = header.i32le(0x0C) * Self.sector
        if blockSize < Self.sector || blockSize > Self.mostSectors * Self.sector { throw Self.damaged() }
        var header = header
        stream.process(0, &header, 0x40, 0x60)
        // The sectors of the image, including the last one.
        let sectors = header.u32le(0x64) - header.u32le(0x54) - 1
        let perBlock = blockSize / Self.sector
        blocks = (sectors + perBlock - 1) / perBlock
        table = header.u32le(0x6C)
        if sectors <= 0 || table + blocks * Self.row > source.size { throw Self.damaged() }
        size = blocks * blockSize
    }

    /// Nil when the data is no disc image.
    static func open(_ source: RandomSource) throws -> PspDiscImage? {
        let header = try source.readUpTo(0, headerSize)
        return header.count == headerSize && header.hasAt(0, magic) ? try PspDiscImage(source, header) : nil
    }

    private static func damaged(_ cause: Error? = nil) -> FormatException { FormatException(t("The disc image in the package is damaged."), cause: cause) }

    /// One part of the image for one thread.
    private final class Piece {
        private struct Block {
            let place: Int
            let size: Int
            let isPlain: Bool
        }

        private let image: PspDiscImage
        private let decoder = Lzrc()
        private var blocks: [Block] = []
        private var stored: [UInt8]
        private(set) var data: [UInt8]

        init(_ image: PspDiscImage) {
            self.image = image
            stored = bytes(blocksAtOnce * image.blockSize)
            data = bytes(blocksAtOnce * image.blockSize)
        }

        var size: Int { blocks.count * image.blockSize }

        func read(_ first: Int) throws -> Bool {
            blocks.removeAll(keepingCapacity: true)
            let count = min(blocksAtOnce, image.blocks - first)
            if count <= 0 { return false }
            let list = try image.source.readAt(image.table + first * row, count * row)
            for i in 0..<count {
                let numbers = (0..<7).map { list.u32le(i * row + $0 * 4) }
                let flags = numbers[6] ^ numbers[0] ^ numbers[3]
                let block = Block(place: numbers[4] ^ numbers[2] ^ numbers[3], size: numbers[5] ^ numbers[1] ^ numbers[2], isPlain: flags & plain != 0)
                if block.size < 1 || block.size > image.blockSize || block.place + block.size > image.source.size { throw damaged() }
                try image.source.readFully(block.place, &stored, offset: i * image.blockSize, count: block.size)
                blocks.append(block)
            }
            return true
        }

        func decode() throws {
            let blockSize = image.blockSize
            try stored.withUnsafeMutableBufferPointer { stored in
                try data.withUnsafeMutableBufferPointer { data in
                    for (i, block) in blocks.enumerated() {
                        let input = UnsafeMutableBufferPointer(rebasing: stored[(i * blockSize)..<(i * blockSize + block.size)])
                        let output = UnsafeMutableBufferPointer(rebasing: data[(i * blockSize)..<((i + 1) * blockSize)])
                        if !block.isPlain { image.stream.process(block.place / 16, input.baseAddress!, block.size) }
                        if block.size == blockSize {
                            output.baseAddress!.update(from: input.baseAddress!, count: blockSize)
                            continue
                        }
                        do {
                            if try decoder.decode(UnsafeBufferPointer(input), output) != blockSize { throw damaged() }
                        } catch let error as Lzrc.DamagedDataException {
                            throw damaged(error)
                        }
                    }
                }
            }
        }
    }

    /// Writes the image. `doneBefore` and `total` are for the progress of several files.
    func write(_ output: ByteOutput, _ operation: Operation, doneBefore: Int = 0, total: Int? = nil) throws {
        var next = 0
        var done = doneBefore
        try OrderedWork.process(operation, { Piece(self) }, { piece in
            defer { next += Self.blocksAtOnce }
            return try piece.read(next)
        }, { try $0.decode() }, { piece in
            try output.write(piece.data, 0, piece.size)
            done += piece.size
            try operation.report(done, total ?? self.size)
        })
    }
}
