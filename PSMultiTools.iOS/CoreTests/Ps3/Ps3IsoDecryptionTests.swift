import XCTest
@testable import Core

final class Ps3IsoDecryptionTests: XCTestCase {
    private let key = "00112233445566778899AABBCCDDEEFF"
    private var folder: DiskFolder!
    private var expected: [String: String] = [:]
    private var regions: [ClosedRange<Int>] = []

    override func setUpWithError() throws {
        folder = try temporaryFolder()
        expected = try Ps3Samples.expected("ps3keys.txt")
        regions = expected["regions"]!.components(separatedBy: ",").map { Int($0.substringBefore("-"))!...Int($0.substringAfter("-"))! }
    }

    /// An image with the regions of a disc. The desktop program has made the same one, and ps3dec decrypts it.
    private func plainImage() throws -> [UInt8] {
        let game = try temporaryFolder()
        try Ps3Samples.writeGame("game", game)
        var image = try Ps3IsoBuilder.create(game, temporaryFolder(), "game.iso", false, Operation())[0].readAll()
        image.put(0, bytes(0x840))
        image.put(2048, "PlayStation3".utf8Bytes)
        image.putI32be(0, regions.count)
        for (i, region) in regions.enumerated() {
            image.putI32be(8 + i * 8, region.lowerBound)
            image.putI32be(12 + i * 8, region.upperBound)
        }
        return image
    }

    private func encrypt(_ image: [UInt8]) -> [UInt8] {
        var result = image
        for sector in 0..<image.count / 2048 where !regions.contains(where: { $0.contains(sector) }) {
            var start = bytes(16)
            start.putI32be(12, sector)
            result.put(sector * 2048, aesCbc(parseHex(key)!, start, image, false, offset: sector * 2048, count: 2048))
        }
        return result
    }

    func testDecryptsAnImage() throws {
        let plain = try plainImage()
        let encrypted = encrypt(plain)
        XCTAssertEqual(Ps3Samples.masked(encrypted), expected["encrypted"])
        XCTAssertEqual(Ps3Samples.masked(plain), expected["plain"])
        let iso = try folder.testFile("Game.iso", encrypted)
        XCTAssertEqual(try Ps3IsoDecryption.check(iso), expected["check"])
        XCTAssertEqual(try Ps3IsoDecryption.isRightKey(iso, .none, key), true)
        let result = try Ps3IsoDecryption.decrypt(iso, .none, key.lowercased(), folder, Ps3IsoDecryption.suggestName(iso.name), Operation())
        XCTAssertEqual(result.name, "Game_decrypted.iso")
        XCTAssertEqual(try result.readAll(), plain)
    }

    func testDecryptsSplitImagesAndLeavesEmptySectorsAlone() throws {
        var wanted = try plainImage()
        var encrypted = encrypt(wanted)
        // Sectors that were never written, in the middle of an encrypted region.
        encrypted.put(170 * 2048, bytes(2 * 2048))
        wanted.put(170 * 2048, bytes(2 * 2048))
        let parts = try temporaryFolder()
        let first = try parts.testFile("Game.iso.0", encrypted.part(0, 200_001))
        try parts.testFile("Game.iso.1", encrypted.part(200_001, encrypted.count - 200_001))
        let result = try Ps3IsoDecryption.decrypt(first, Neighbours(folder: parts), key, folder, "result.iso", Operation())
        XCTAssertEqual(try result.readAll(), wanted)
    }

    func testRefusesWrongKeysAndImages() throws {
        let plain = try plainImage()
        let encrypted = encrypt(plain)
        let iso = try folder.testFile("Game.iso", encrypted)
        func decrypt(_ file: StorageFile, _ key: String, _ name: String = "x.iso") throws -> String {
            try Ps3Samples.attempt { try Ps3IsoDecryption.decrypt(file, .none, key, folder, name, Operation()).name }
        }
        XCTAssertEqual(
            try decrypt(iso, String(repeating: "1", count: 32)), "! The key does not belong to this image. The game files are still not readable after decrypting them.")
        XCTAssertEqual(try decrypt(iso, String(repeating: "1", count: 31)), "! This is not a disc key. A key has 32 characters from 0 to 9 and A to F.")
        XCTAssertEqual(try decrypt(iso, key, "game.ISO"), "! The new files would have the same names as the source files. Choose another name or folder.")
        XCTAssertEqual(try decrypt(folder.testFile("plain.iso", plain), key), expected["checkplain"])
        XCTAssertEqual(try decrypt(folder.testFile("cut.iso", Array(encrypted.dropLast(2048))), key), expected["checkcut"])
        XCTAssertEqual(try decrypt(folder.testFile("other.iso", Ps3Samples.resource("ps1.iso.gz")), key), expected["checkother"])
        let noList = try folder.testFile("none.iso", bytes(4) + encrypted.dropFirst(4))
        XCTAssertEqual(try decrypt(noList, key), "! The image has no list of encrypted regions. It is not a complete copy of a PS3 disc.")
        XCTAssertFalse(folder.testNames.contains { $0.hasPrefix("x.iso") || $0.hasSuffix(".part") })
        XCTAssertEqual(["Game.iso", "Game.v1.ISO", "Game"].map { Ps3IsoDecryption.suggestName($0) }.joined(separator: "|"), expected["names"])
    }

    /// Images have up to 50 GB, so the speed decides how long the user waits.
    func testDecryptsFastEnough() throws {
        let sectors = 256 << 9
        let key = parseHex(key)!
        let source = LargeDisc(Ps3DiscSamples.encrypt(Ps3DiscSamples.discWithProgram(sectors: 1024, program: 45), key, [0...30, sectors - 1...sectors - 1]), sectors * 2048)
        let file = FakeEncryptedFile(source)
        let start = DispatchTime.now().uptimeNanoseconds
        let result = try Ps3IsoDecryption.decrypt(file, .none, self.key, FakeGameFolder("target"), "x.iso", Operation())
        let speed = Double(source.size) / 1e6 / (Double(DispatchTime.now().uptimeNanoseconds - start) / 1e9)
        XCTAssertEqual(result.size, source.size)
        print("Ps3IsoDecryption: \(Int(speed)) MB/s")
        // The clock says little while other programs keep all processors busy.
        var load = 0.0
        getloadavg(&load, 1)
        XCTAssertGreaterThan(speed, load > Double(ProcessInfo.processInfo.activeProcessorCount) ? 100 : 600)
    }

    /// A long image in memory that repeats its last megabyte.
    private final class LargeDisc: RandomSource {
        private let data: [UInt8]
        let size: Int

        init(_ data: [UInt8], _ size: Int) {
            // The volume descriptor has to know the size.
            var data = data
            data.putI32le(16 * 2048 + 80, size / 2048)
            data.put(1 << 20, noise(1 << 20))
            self.data = data
            self.size = size
        }

        func read(_ position: Int, _ buffer: UnsafeMutableRawPointer, _ count: Int) -> Int {
            if position >= size { return -1 }
            let inside = position < 1 << 20 ? position : 1 << 20 | position % (1 << 20)
            let part = min(count, size - position, (position < 1 << 20 ? 1 : 2) << 20 - inside)
            data.withUnsafeBytes { buffer.copyMemory(from: $0.baseAddress! + inside, byteCount: part) }
            return part
        }
    }

    private final class FakeEncryptedFile: StorageFile {
        private let source: RandomSource

        init(_ source: RandomSource) { self.source = source }

        let name = "large.iso"
        let modified = 0
        let location = "large.iso"
        let identity = "large.iso"
        var size: Int { source.size }

        func open() -> RandomSource { source }

        func edit() throws -> RandomTarget { throw IOException() }

        func replace(_ data: [UInt8]) throws { throw IOException() }

        func rename(_ name: String) throws -> StorageEntry { throw IOException() }

        func delete() throws { throw IOException() }
    }
}
