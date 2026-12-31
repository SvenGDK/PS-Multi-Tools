import XCTest
@testable import Core

/// Packs blocks with the same content as the C# library did.
final class KrakenEncoderTests: XCTestCase {
    func testBlocksAreTheSameAsThoseOfTheDesktopProgramAndCanBeReadAgain() throws {
        let packer = Packer()
        let lines = try Expected.text("builder/blocks.txt").components(separatedBy: "\n").filter { !$0.isEmpty && !$0.hasPrefix("#") }
        XCTAssertFalse(lines.isEmpty)
        for line in lines {
            let parts = line.components(separatedBy: " ")
            let data = SampleBlocks.mixed(Int(parts[0])!, seed: UInt64(parts[1])!)
            XCTAssertEqual("\(parts[0]) \(parts[1]) \(packer.pack(data))", line)
            XCTAssertTrue(packer.unpack(data.count) == data, line)
        }
    }

    /// Texts, tables, sounds, pictures and noise use other ways than the mixed blocks. A line has the size, the seed, the checksum of the data and the result.
    func testOtherDataGivesTheSameBlocks() {
        let packer = Packer()
        for line in [
            "text 262144 1 c17585e4fcb748b1 44851 23285 38 38+1434+5882+14078+23314+24226+27405+34228 fe044ca0784dde2e",
            "text 100000 2 1cfc0d8df6e47a49 17919 17919 6 39+1163+4651+10992 43bd6e8b828c945e",
            "records 262144 3 513ba05cf4ee7060 44692 22383 55 79+12090+18991+22451+34387+41222 1ac3e6c97981d3b0",
            "records 131072 4 04d7beaeb155bce9 22367 22367 7 80+12028+18849 1a23504f58e35baa",
            "records 5000 5 1761b9fd5a90d22f 912 912 7 61+495+802 b117a618f79be704",
            "sound 262144 6 891c6c4d5c9ce8ea 196495 98237 55 58+98099+98130+98287+196366+196401 a527e6968e7d3125",
            "sound 40000 7 d09b70adce79323a 30086 30086 7 57 ed9a84b3576379df",
            "picture 262144 8 20dfbe62bd843dc3 75221 38272 55 32+25622+35841+38297+63566+72205 f13ffb70e16f61a9",
            "picture 200000 9 391b44968edaf1bd 57511 38626 55 32+25818+35733+38656+51646+55667 c058ea35dc8a0282",
            "noise 262144 10 ce8c7ae6437be07d 252800 126385 68 41+126427 34ac3ec68a482dd3",
            "noise 131100 11 7a0aa6f764c3bb7c 126410 126382 196 41 427c27a07b15facf",
            "noise 60000 12 fef3ee41f10f9f5a 57833 57833 4 41 96ada517f8f6276b",
        ] {
            let parts = line.components(separatedBy: " ")
            let data = SampleBlocks.make(parts[0], Int(parts[1])!, seed: UInt64(parts[2])!)
            XCTAssertEqual("\(parts[0]) \(parts[1]) \(parts[2]) \(shortHash(data)) \(packer.pack(data))", line)
            XCTAssertTrue(packer.unpack(data.count) == data, line)
        }
    }

    /// The memory of the encoder has the last block when the next one comes. That must not change the result.
    func testTheLastBlockDoesNotMatter() {
        let blocks = [("text", 262_144), ("noise", 262_144), ("records", 5000), ("picture", 262_144), ("text", 3000), ("sound", 131_073)].map {
            SampleBlocks.make($0.0, $0.1, seed: 77)
        }
        let packer = Packer()
        let first = blocks.map { packer.pack($0) }
        XCTAssertEqual(blocks.reversed().map { packer.pack($0) }, first.reversed())
        XCTAssertEqual(blocks.map { Packer().pack($0) }, first)
    }

    /// One byte value, two of them, runs, and blocks that end near the middle or the smallest sizes.
    func testSimpleBlocksCanBeReadAgain() {
        let kinds: [(Int) -> Int] = [{ _ in 0 }, { _ in 0xA5 }, { $0 % 2 }, { $0 }, { $0 / 1000 }, { $0 < 131_072 ? 1 : 2 }]
        let packer = Packer()
        for size in [1, 2, 8, 9, 31, 32, 33, 128, 129, 300, 131_071, 131_072, 131_073, 131_200, 262_144] {
            var blocks = kinds.map { kind in (0..<size).map { UInt8(truncatingIfNeeded: kind($0)) } }
            blocks.append(noise(size, seed: 9))
            for (i, data) in blocks.enumerated() {
                let result = packer.pack(data)
                XCTAssertTrue(packer.unpack(size) == data, "kind \(i), \(size) bytes: \(result)")
                XCTAssertLessThanOrEqual(packer.encoder.size, size)
            }
        }
    }
}

/// The start of a checksum, as in the lists of the desktop program.
private func shortHash(_ data: [UInt8]) -> String { String(sha256(data).toHex().lowercased().prefix(16)) }

/// Packs blocks and reads them again.
private final class Packer {
    private let decoder = KrakenDecoder()
    let encoder: KrakenEncoder

    // The encoder writes into the memory that the decoder reads.
    init() { encoder = KrakenEncoder(packed: decoder.packed) }

    /// Returns the sizes, the kinds, the places of the streams and the checksum of the packed block.
    func pack(_ data: [UInt8]) -> String {
        encoder.data.update(from: data, count: data.count)
        encoder.encode(data.count)
        let streams = encoder.streamSizes.map(String.init).joined(separator: "+")
        return "\(encoder.size) \(encoder.firstSize) \(encoder.flags) \(streams) \(shortHash(Array(decoder.packed[0..<encoder.size])))"
    }

    func unpack(_ size: Int) -> [UInt8]? {
        var data = bytes(size)
        return decoder.decode(encoder.size, encoder.firstSize, encoder.flags, &data, 0, size) == .success ? data : nil
    }
}
