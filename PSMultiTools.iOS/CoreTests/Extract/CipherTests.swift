import CryptoKit
import XCTest
@testable import Core

final class CipherTests: XCTestCase {
    private let dataKey = TestPackages.random(16, place: 800)
    private let tweakKey = TestPackages.random(16, place: 1600)

    func testCalculatesSha3LikeTheSystem() {
        XCTAssertEqual(Sha3.hash([]).toHex(), "A7FFC6F8BF1ED76651C14756A061D662F580FF4DE43B49FA82D80A4B80F8434A")
        XCTAssertEqual(Sha3.hash("ab".utf8Bytes, "c".utf8Bytes).toHex(), "3A985DA74FE225B2045C172D6BD390BD855F086E3E9D525B46BFE24511431532")
        guard #available(macOS 26, iOS 26, *) else { return }
        let data = TestPackages.random(70_000)
        for count in Array(0...300) + [65_536, 69_990] {
            XCTAssertEqual(Sha3.hash(data, offset: 7, count: count), Array(SHA3_256.hash(data: data[7..<7 + count])), "\(count) bytes")
        }
    }

    func testDecryptsSectorsLikeTheSharedCipher() {
        let plain = TestPackages.random(0x60000)
        let shared = AesXts(dataKey: dataKey, tweakKey: tweakKey, decrypt: false)
        let cipher = SectorCipher(dataKey: dataKey, tweakKey: tweakKey)
        for size in [0x1000, 0x10000] {
            let first = 0x8000_0000_0005
            var data = plain
            for at in stride(from: 0, to: data.count, by: size) { shared.process(first + at / size, &data, at, size) }
            var output = bytes(plain.count + 3)
            let input = bytes(5) + data
            input.withUnsafeBytes { input in output.withUnsafeMutableBytes { cipher.decrypt(first, size, input.baseAddress! + 5, plain.count, $0.baseAddress! + 3) } }
            XCTAssertEqual(output.part(3, plain.count), plain, "\(size)")
            // The same memory can be input and output.
            data.withUnsafeMutableBytes { cipher.decrypt(first, size, $0.baseAddress!, plain.count, $0.baseAddress!) }
            XCTAssertEqual(data, plain, "\(size)")
        }
    }

    func testReadsPartsOfAnEncryptedImage() throws {
        // The image ends inside of a sector. The missing bytes count as zeros, so the last sector is only right up to there.
        let plain = TestPackages.random(1_500_000)
        let shared = AesXts(dataKey: dataKey, tweakKey: tweakKey, decrypt: false)
        var stored = plain + bytes(3232)
        for sector in 16..<stored.count / 0x1000 { shared.process(sector, &stored, sector * 0x1000, 0x1000) }
        let image = EncryptedImage(source: MemorySource(stored), dataKey: dataKey, tweakKey: tweakKey, firstEncrypted: 16)
        var random = JavaRandom(5)
        var buffer = bytes(1_200_000)
        for round in 0..<300 {
            let position = random.nextInt(plain.count)
            let count = min(plain.count - position, round % 10 == 0 ? random.nextInt(1_100_000) : random.nextInt(20_000))
            try image.readFully(position, &buffer, offset: 9, count: count)
            XCTAssertEqual(buffer.part(9, count), plain.part(position, count))
        }
        XCTAssertEqual(try image.read(stored.count, &buffer, offset: 0, count: 10), -1)
    }

    func testKnowsTheNamesOfEntriesLikeTheDesktopLibraries() {
        func hash(_ name: (Int) -> String?) -> String {
            TestPackages.hash((0...0xFFFF).compactMap { id in name(id).map { "\(String(id, radix: 16)) \($0)\n" } }.joined().utf8Bytes)
        }
        XCTAssertEqual(hash(ImageEntryNames.ofPs4), "5d9fa94b94bfb4131c1cae13d0b3564acbea36fc7c0e8772c1557dbdfe1ad56d")
        XCTAssertEqual(hash(ImageEntryNames.ofPs5), "83f1c05317b82c66d7337c05a81f4c3b2ebb915df808600d55fba6f8dc9c85c4")
        XCTAssertNil(ImageEntryNames.ofPs4(0xFFFF_FFFF))
    }

    func testDecryptsWithThePublishedKeys() {
        // The key only opens what was made for it.
        XCTAssertNil(PackageKeys.decryptRsa(TestPackages.random(256), RsaKey.fake))
        XCTAssertNil(PackageKeys.decryptRsa(bytes(255), RsaKey.metadata))
        XCTAssertNil(PackageKeys.decryptRsa([UInt8](repeating: 0xFF, count: 256), RsaKey.metadata))
        XCTAssertNil(PackageKeys.decryptRsa(bytes(256), RsaKey.fake))
        // One stays one with every key, and its zeros in front are part of the result.
        XCTAssertEqual(RsaKey.fake.decrypt(bytes(255) + [1]), bytes(255) + [1])
        XCTAssertEqual(RsaKey.metadata.decrypt(bytes(255) + [1]), bytes(255) + [1])
    }
}
