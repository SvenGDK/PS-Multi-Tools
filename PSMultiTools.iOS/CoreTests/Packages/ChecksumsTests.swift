import CryptoKit
import XCTest
@testable import Core

/// The system has SHA3-256 since version 26 and no CRC-32C, so both are written out. Other ways to calculate them show whether they are right.
final class ChecksumsTests: XCTestCase {
    func testCalculatesSha3LikeTheSystem() throws {
        XCTAssertEqual("A7FFC6F8BF1ED76651C14756A061D662F580FF4DE43B49FA82D80A4B80F8434A", Sha3.hash([]).toHex())
        XCTAssertEqual("3A985DA74FE225B2045C172D6BD390BD855F086E3E9D525B46BFE24511431532", Sha3.hash("abc".utf8Bytes).toHex())
        guard #available(macOS 26, *) else { throw XCTSkip("This version of macOS has no SHA3-256.") }
        let data = TestData.noise(3, 3000)
        // A block has 136 bytes, so its borders are the interesting places.
        for size in Array(0...300) + [407, 408, 409, 1000, 3000] {
            XCTAssertEqual(Array(SHA3_256.hash(data: data.prefix(size))), Sha3.hash(data, offset: 0, count: size), "\(size)")
        }
        let expected = Array(SHA3_256.hash(data: data[7..<2900]))
        XCTAssertEqual(expected, Sha3.hash(data.part(7, 93), data.part(100, 1), [], data.part(101, 2799)))
        let hash = Sha3()
        for at in stride(from: 7, to: 2900, by: 11) { hash.update(data, offset: at, count: min(11, 2900 - at)) }
        XCTAssertEqual(expected, hash.digest())
    }

    func testCalculatesCrc32C() {
        XCTAssertEqual(0xE306_9283, Crc32C.of("123456789".utf8Bytes))
        /// Bit by bit, as the definition says.
        func simple(_ data: ArraySlice<UInt8>) -> Int {
            var crc = UInt32.max
            for byte in data {
                crc ^= UInt32(byte)
                for _ in 0..<8 { crc = crc >> 1 ^ (crc & 1 == 1 ? 0x82F6_3B78 : 0) }
            }
            return Int(~crc)
        }
        let data = TestData.noise(4, 70_000)
        for (start, count) in (0...40).map({ ($0, 40 - $0) }) + [(0, 70_000), (1, 65_536), (3, 64_001), (70_000, 0)] {
            XCTAssertEqual(simple(data[start..<start + count]), Crc32C.of(data, offset: start, count: count), "\(start) \(count)")
        }
    }

    func testIsFastEnoughForLargePackages() {
        let data = TestData.noise(5, 64 << 20)
        XCTAssertGreaterThan(TestData.speed("SHA3-256", data.count) { XCTAssertEqual(Sha3.size, Sha3.hash(data, offset: 0, count: data.count).count) }, 60)
        XCTAssertGreaterThan(TestData.speed("CRC-32C", data.count) { XCTAssertNotEqual(0, Crc32C.of(data)) }, 200)
    }
}
