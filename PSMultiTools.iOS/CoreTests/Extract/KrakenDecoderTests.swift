import XCTest
@testable import Core

final class KrakenDecoderTests: XCTestCase {
    private static let margin = 32
    private let decoder = KrakenDecoder()

    /// The blocks lie between some bytes that must not change.
    private var target = bytes(KrakenDecoder.blockSize + 2 * KrakenDecoderTests.margin)

    /// Blocks that the desktop program packed in all forms of the format, with the first bytes of their checksum. Behind each of them are damaged forms of it.
    private struct Blocks {
        private let data = try! Zlib.gunzip(TestPackages.resource("kraken-blocks.gz"))
        private var at = 0

        mutating func number() -> Int {
            at += 4
            return data.i32le(at - 4)
        }

        mutating func byte() -> UInt8 {
            at += 1
            return data[at - 1]
        }

        mutating func bytes(_ count: Int) -> [UInt8] {
            at += count
            return data.part(at - count, count)
        }
    }

    private func fill(_ packed: [UInt8]) { for (i, byte) in packed.enumerated() { decoder.packed[i] = byte } }

    private func decode(_ packed: [UInt8], _ packedSize: Int, _ firstSize: Int, _ flags: Int, _ size: Int) -> (KrakenResult, [UInt8]) {
        fill(packed)
        target.withUnsafeMutableBytes { _ = memset($0.baseAddress!, 0x55, $0.count) }
        let result = decoder.decode(packedSize, firstSize, flags, &target, Self.margin, size)
        XCTAssertTrue((0..<Self.margin).allSatisfy { target[$0] == 0x55 && target[Self.margin + size + $0] == 0x55 })
        return (result, sha256(target.part(Self.margin, size)).part(0, 8))
    }

    func testDecompressesGoodAndDamagedBlocksLikeTheDesktopProgram() {
        var blocks = Blocks()
        var good = 0
        var damaged = 0
        for number in 0..<blocks.number() {
            let packedSize = blocks.number()
            let firstSize = blocks.number()
            let flags = blocks.number()
            let size = blocks.number()
            let expected = blocks.bytes(8)
            let packed = blocks.bytes(packedSize)
            let kinds = (blocks.number(), blocks.number())
            let (result, hash) = decode(packed, packedSize, firstSize, flags, size)
            XCTAssertEqual(result, .success, "block \(number)")
            XCTAssertEqual(hash, expected, "block \(number)")

            // Old packages do not have the flags.
            let first = size > KrakenDecoder.halfSize ? firstSize : packedSize
            XCTAssertEqual(decoder.findFlags(0, first, min(size, KrakenDecoder.halfSize), true), kinds.0, "block \(number)")
            if first < packedSize { XCTAssertEqual(decoder.findFlags(first, packedSize, size - KrakenDecoder.halfSize, false), kinds.1, "block \(number)") }

            for variant in 0..<blocks.number() {
                var changed = packed
                for _ in 0..<blocks.number() {
                    let place = blocks.number()
                    changed[place] = blocks.byte()
                }
                let end = blocks.number()
                let damagedFirst = blocks.number()
                let damagedFlags = blocks.number()
                let damagedSize = blocks.number()
                let (damagedResult, damagedHash) = decode(changed, end, damagedFirst, damagedFlags, damagedSize)
                let status = KrakenResult.allCases[blocks.number()]
                let wanted = blocks.bytes(8)
                XCTAssertEqual(damagedResult, status, "block \(number), form \(variant)")
                if status == .success { XCTAssertEqual(damagedHash, wanted, "block \(number), form \(variant)") } else { damaged += 1 }
            }
            good += 1
        }
        XCTAssertEqual(good, 72)
        XCTAssertEqual(damaged, 465)
    }

    func testRefusesSizesThatNoBlockHas() {
        for (packedSize, size) in [(0, 1), (1, 0), (-1, 1), (5, 0x40001), (0x40001, 0x40000), (5, -1)] {
            XCTAssertEqual(decoder.decode(packedSize, 3, 2, &target, 0, size), .malformed, "\(packedSize) \(size)")
        }
        // The first half cannot be empty or larger than both together.
        for firstSize in [0, -5, 101] { XCTAssertEqual(decoder.decode(100, firstSize, 0x22, &target, 0, 0x30000), .malformed, "\(firstSize)") }
        XCTAssertEqual(decoder.decode(0, 0, 0, &target, 0, 0), .success)
    }

    /// Writes numbers with the highest bit first, from both ends of a part.
    private struct TwoWayWriter {
        private var frontBits: [Bool] = []
        private var backBits: [Bool] = []

        mutating func front(_ value: Int, _ count: Int) { frontBits += Self.bits(value, count) }

        mutating func back(_ value: Int, _ count: Int) { backBits += Self.bits(value, count) }

        private static func bits(_ value: Int, _ count: Int) -> [Bool] { (0..<count).reversed().map { value >> $0 & 1 == 1 } }

        private static func pack(_ bits: [Bool]) -> [UInt8] {
            stride(from: 0, to: bits.count, by: 8).map { start in (0..<8).reduce(0) { $0 << 1 | (start + $1 < bits.count && bits[start + $1] ? 1 : 0) } }
        }

        var bytes: [UInt8] { Self.pack(frontBits) + Self.pack(backBits).reversed() }
    }

    /// New bytes and a match behind them.
    private typealias Command = (count: Int, distance: Int, length: Int)

    /// An array without codes. Its head has two forms. The literals, and distances without a scale, always have the long one, because a high bit in front of them
    /// has another meaning.
    private func array(_ data: [UInt8], isShort: Bool = true) -> [UInt8] {
        (isShort ? [0x80 | UInt8(data.count >> 8)] : [0, UInt8(data.count >> 8)]) + [UInt8(data.count & 0xFF)] + data
    }

    private func bitCount(_ number: Int) -> Int { Int.bitWidth - number.leadingZeroBitCount }

    /// The bytes of a half as the format describes them, one by one.
    private func expand(_ seed: [UInt8], _ literals: [UInt8], _ commands: [Command], _ isDelta: Bool) -> [UInt8] {
        var result = seed
        var literal = 0
        var last = 8
        func add(_ count: Int) {
            for _ in 0..<count {
                result.append(isDelta ? literals[literal] &+ result[result.count - last] : literals[literal])
                literal += 1
            }
        }
        for command in commands {
            add(command.count)
            last = command.distance
            for _ in 0..<command.length { result.append(result[result.count - last]) }
        }
        add(literals.count - literal)
        return result
    }

    private func check(_ packed: [UInt8], _ expected: [UInt8], _ isDelta: Bool, _ name: String) {
        XCTAssertNotEqual(packed.count, expected.count, "A half with its full size counts as stored.")
        fill(packed)
        var result = [UInt8](repeating: 0x55, count: expected.count + 64)
        let flags = KrakenDecoder.matches | (isDelta ? KrakenDecoder.deltaLiterals : 0)
        XCTAssertEqual(decoder.decode(packed.count, 0, flags, &result, 0, expected.count), .success, name)
        XCTAssertEqual(result, expected + [UInt8](repeating: 0x55, count: 64), name)
    }

    /// Distances can be a multiple of a number plus a rest. None of the packages at hand has this form, so the blocks are written by hand.
    func testReadsDistancesWithAScale() {
        let seed = Array("ABCDEFGH".utf8)
        for (scale, wanted) in [(1, [8, 12, 40]), (4, [8, 21, 63]), (16, [16, 23, 160]), (128, [30, 128, 200]), (128, [1, 3, 7]), (7, [6, 1, 9])] {
            var codes: [UInt8] = []
            var rests: [UInt8] = []
            var bits = TwoWayWriter()
            // The number of long lengths comes first from the back. A one stands for none of them.
            bits.back(1, 1)
            for (i, distance) in wanted.enumerated() {
                // The factor plus 8 has three bits behind its first one in the code, and the others are in the stream.
                let factor = scale == 1 ? distance : distance / scale
                let number = factor + 8
                let count = bitCount(number) - 4
                codes.append(UInt8(count << 3 | number >> count & 7))
                rests.append(UInt8(distance - factor * scale))
                if i % 2 == 0 { bits.front(number, count) } else { bits.back(number, count) }
            }
            let literals = TestPackages.random(200 + wanted.count)
            let commands: [Command] = wanted.enumerated().map { ($0 == 0 ? 200 : 1, $1, 16) }
            var packed = seed + array(literals, isShort: false)
            packed += array(wanted.indices.map { ($0 == 0 ? 3 : 1) | 14 << 2 | 3 << 6 })
            packed += [UInt8(127 + scale)] + array(codes)
            if scale > 1 { packed += array(rests) }
            packed += array([200 - 3]) + bits.bytes
            for isDelta in [false, true] { check(packed, expand(seed, literals, commands, isDelta), isDelta, "scale \(scale), \(isDelta)") }
        }
    }

    /// Matches can overlap themselves. Every distance and every length has to give the same bytes as a copy byte by byte, also at the end of the block.
    func testCopiesMatchesOfAllLengthsAndDistances() {
        let seed = Array("12345678".utf8)
        var random = JavaRandom(77)
        for round in 0..<4000 {
            let first = 8 + random.nextInt(round % 3 == 0 ? 8 : 60)
            let distance = 8 + random.nextInt(first)
            let length = round % 5 == 0 ? 17 + random.nextInt(600) : 2 + random.nextInt(15)
            let literals = random.nextBytes(first + random.nextInt(3) * random.nextInt(20))
            let expected = expand(seed, literals, [(first, distance, length)], round % 2 == 1)

            // The distance plus 248: the four lowest bits are in the code, the first one tells how many follow, and the others are in the stream.
            let number = distance + 248
            let count = bitCount(number >> 4) - 1
            var lengths = [UInt8(first - 3)]
            if length > 16 { lengths.append(UInt8(min(length - 17, 255))) }
            let long = length - 272
            var bits = TwoWayWriter()
            bits.back(long < 0 ? 1 : 2, long < 0 ? 1 : 3)
            bits.front(number >> 4, count)
            if long >= 0 { bits.front(long + 64, bitCount(long + 64) * 2 - 7) }

            func packed(_ isShort: Bool) -> [UInt8] {
                let command = UInt8(3 | min(length - 2, 15) << 2 | 3 << 6)
                let code = UInt8((count - 4) << 4 | number & 15)
                return seed + array(literals, isShort: false) + array([command], isShort: isShort) + array([code], isShort: false) + array(lengths) + bits.bytes
            }
            check(packed(packed(true).count != expected.count), expected, round % 2 == 1, "\(round)")
        }
    }

    /// Short commands are done in groups, long ones and very small distances on their own. All of them together have to give what the format describes.
    func testRunsManyCommandsInARow() {
        let seed = Array("abcdefgh".utf8)
        var random = JavaRandom(55)
        for round in 0..<400 {
            let isDelta = round % 2 == 1
            // Distances with the scale 1 can also be smaller than 8.
            let smallest = round % 3 == 0 ? 1 : 8
            let rareness = round % 5 == 0 ? 60 : 8
            var expected = seed
            var literals: [UInt8] = []
            var commands: [UInt8] = []
            var codes: [UInt8] = []
            var lengths: [UInt8] = []
            var bits = TwoWayWriter()
            bits.back(1, 1)
            var last = [8, 8, 8]
            func add(_ count: Int) {
                for new in random.nextBytes(count) {
                    literals.append(new)
                    expected.append(isDelta ? new &+ expected[expected.count - last[0]] : new)
                }
            }
            for _ in 0..<1 + random.nextInt(600) {
                let count = random.nextInt(rareness) == 0 ? 3 + random.nextInt(40) : random.nextInt(3)
                add(count)
                if count >= 3 { lengths.append(UInt8(count - 3)) }

                // The same distance again, one of the two before it, or a new one.
                let kind = random.nextInt(4)
                if kind == 3 {
                    let distance = smallest + random.nextInt(min(expected.count, 1 << (3 + random.nextInt(11))) - smallest + 1)
                    let number = distance + 8
                    let count = bitCount(number) - 4
                    if codes.count % 2 == 0 { bits.front(number, count) } else { bits.back(number, count) }
                    codes.append(UInt8(count << 3 | number >> count & 7))
                    last = [distance, last[0], last[1]]
                } else {
                    last.insert(last.remove(at: kind), at: 0)
                }

                let length = random.nextInt(rareness) == 0 ? 17 + random.nextInt(200) : 2 + random.nextInt(15)
                for _ in 0..<length { expected.append(expected[expected.count - last[0]]) }
                if length >= 17 { lengths.append(UInt8(length - 17)) }
                commands.append(UInt8(min(count, 3) | min(length - 2, 15) << 2 | kind << 6))
            }
            add(random.nextInt(40))

            func packed(_ isShort: Bool) -> [UInt8] {
                let arrays = array(commands, isShort: isShort) + [128] + array(codes) + array(lengths)
                return seed + array(literals, isShort: false) + arrays + bits.bytes
            }
            check(packed(packed(true).count != expected.count), expected, isDelta, "\(round)")
        }
    }

    func testBringsTheBytesOfAllPatternsBackIntoTheirOrder() {
        let expected = [
            "f3d6db1abb482da5", "55aba0dcd7e4df82", "6ac7ee8bc71e746d", "1e014189789cc175", "77223c85c007076a", "0c1b083ef2c2645e",
            "4e00cdab32afec59", "8803f21e34684842", "54286eefb2458411", "ce216d70d5b6664d", "662bcaee67ce46b6", "785c010f09933685",
        ]
        for (i, hash) in expected.enumerated() {
            let all = [0x40000, 0x10000 + 1003, 77].flatMap { size in restored(TestPackages.random(size), i + 1) }
            XCTAssertEqual(String(TestPackages.hash(all).prefix(16)), hash, "pattern \(i + 1)")
        }
        XCTAssertTrue(ByteOrders.isKnown(0) && ByteOrders.isKnown(12) && !ByteOrders.isKnown(13) && !ByteOrders.isKnown(-1))
        let data = TestPackages.random(100)
        XCTAssertEqual(restored(data, 0), data)
    }
}

/// The bytes in the order that a pattern had before.
func restored(_ data: [UInt8], _ pattern: Int) -> [UInt8] {
    var result = bytes(data.count)
    data.withUnsafeBytes { input in result.withUnsafeMutableBytes { ByteOrders.restore(input.baseAddress!, input.count, pattern, $0.baseAddress!) } }
    return result
}
