import XCTest
@testable import Core

/// Test data for the server and its disc images.
enum Ps3DiscSamples {
    static func sfo() throws -> [UInt8] { try Expected.bytes("ps3/disc.sfo") }

    /// The image that the desktop program makes of the folder of ``createGame(_:)``.
    static func image() throws -> [UInt8] { try Zlib.gunzip(Expected.bytes("ps3/disc.iso.gz")) }

    static func content(_ size: Int) -> [UInt8] { (0..<size).map { UInt8(truncatingIfNeeded: $0 * 7 + size + $0 / 251) } }

    /// Creates the same game folder as the reference program, with the same times.
    static func createGame(_ folder: DiskFolder) throws -> DiskFolder {
        let game = try folder.testFolder("Game")
        for line in try Expected.bytes("ps3/disc-files.txt").text().lines().map({ $0.trim() }) where !line.isEmpty {
            let path = line.substringBefore("|")
            let size = line.substringAfter("|")
            if size == "folder" { try game.testFolder(path) } else { try game.testFile(path, size == "sfo" ? sfo() : content(Int(size)!)) }
        }
        let paths = try [game.path] + game.walk().map { game.path + "/" + $0.path }
        let sorted = paths.map { ($0, Array($0.uppercased().utf16)) }.sorted { $1.1.lexicographicallyPrecedes($0.1) }
        for (i, (path, _)) in sorted.enumerated() { DiskFile(path).setModified(1_580_702_706_000 + i * 61 * 60_000) }
        return game
    }

    /// An image with the file system of a disc, enough to find the main program.
    static func discWithProgram(sectors: Int, program: Int) -> [UInt8] {
        var image = bytes(sectors * 2048)
        func record(_ sector: Int, _ position: Int, _ target: Int, _ size: Int, _ name: String) -> Int {
            let start = sector * 2048 + position
            let length = (33 + name.utf8.count + 1) / 2 * 2
            image[start] = UInt8(length)
            image.putI32le(start + 2, target)
            image.putI32le(start + 10, size)
            if !name.contains(";") { image[start + 25] = 2 }
            image[start + 32] = UInt8(name.utf8.count)
            image.put(start + 33, name.utf8Bytes)
            return position + length
        }
        image[16 * 2048] = 1
        image.put(16 * 2048 + 1, "CD001".utf8Bytes)
        _ = record(16, 156, 20, 2048, "\0")
        _ = record(20, record(20, 0, 20, 2048, "\0"), 21, 2048, "PS3_GAME")
        _ = record(21, record(21, 0, 21, 2048, "\0"), 22, 4096, "USRDIR")
        // The entry is in the second sector of the folder.
        _ = record(22, 0, 22, 4096, "\0")
        _ = record(23, 0, program, 100, "EBOOT.BIN;1")
        image.put(program * 2048, "SCE\0".utf8Bytes)
        return image
    }

    /// Encrypts the areas between the plain ones as on a real disc. `plain` has the first and last sector of each plain area.
    static func encrypt(_ image: [UInt8], _ key: [UInt8], _ plain: [ClosedRange<Int>]) -> [UInt8] {
        var result = image
        result.putI32be(0, plain.count)
        for (i, area) in plain.enumerated() {
            result.putI32be(8 + i * 8, area.lowerBound)
            result.putI32be(12 + i * 8, area.upperBound)
        }
        for sector in 0..<image.count / 2048 where !plain.contains(where: { $0.contains(sector) }) && sector <= plain.last!.upperBound {
            let data = image.part(sector * 2048, 2048)
            if data.allSatisfy({ $0 == 0 }) { continue }
            var start = bytes(16)
            start.putI32be(12, sector)
            result.put(sector * 2048, aesCbc(key, start, data, false))
        }
        return result
    }

    /// Puts the data into complete CD sectors.
    static func cdImage(_ data: [UInt8], _ size: Int, _ start: Int) -> [UInt8] {
        var image = noise(data.count / 2048 * size, seed: UInt64(size + start))
        for i in 0..<data.count / 2048 { image.put(i * size + start, data, from: i * 2048, count: 2048) }
        return image
    }

    /// Data with the description of a file system in sector 16.
    static func disc(_ sectors: Int, seed: UInt64) -> [UInt8] {
        var data = noise(sectors * 2048, seed: seed)
        data.put(16 * 2048, [1] + "CD001".utf8Bytes)
        return data
    }
}

final class DiscSourcesTests: XCTestCase {
    private var folder: DiskFolder!

    override func setUpWithError() throws { folder = try temporaryFolder() }

    /// Reads with many different positions and sizes and compares the result.
    private func compare(_ expected: [UInt8], _ source: RandomSource) throws {
        XCTAssertEqual(source.size, expected.count)
        XCTAssertEqual(try source.readAll(), expected)
        var random = JavaRandom(5)
        for _ in 0..<300 {
            let position = random.nextInt(expected.count)
            let count = min(1 + random.nextInt(8999), expected.count - position)
            XCTAssertEqual(try source.readAt(position, count), expected.part(position, count), "\(position), \(count)")
        }
        var buffer = bytes(10)
        XCTAssertEqual(try source.read(expected.count, &buffer), -1)
    }

    func testGameFolderIsTheSameDiscAsTheImageOfTheDesktopProgram() throws {
        let game = try Ps3DiscSamples.createGame(folder)
        let disc = try FolderDisc.create([game], "Game", nil)
        let image = try disc.readAll()
        // The data of the disc key is made up, and the date of the image is the one of the folder.
        XCTAssertTrue(image.part(0x840, 0x1C0).contains { $0 != 0 })
        let expected = Ps3Samples.withoutDates(try Ps3DiscSamples.image())
        let own = Ps3Samples.withoutDates(image)
        XCTAssertEqual(own.count, expected.count)
        if let place = zip(own, expected).enumerated().first(where: { $1.0 != $1.1 })?.offset {
            XCTFail("Byte \(place) of sector \(place / 2048) is \(own[place]) instead of \(expected[place])")
        }
        disc.close()
        // The same folder gives the same image again, also when files were closed.
        let second = try FolderDisc.create([game], "Game", true)
        try compare(try disc.readAll(), second)
        disc.close()
        second.close()
    }

    func testOtherFoldersBecomePlainDataDisc() throws {
        let source = try folder.testFolder("Übung 1")
        try source.testFile("VIDEO_TS/VIDEO_TS.IFO", Ps3DiscSamples.content(3000))
        let image = try use(FolderDisc.create([source], source.name, false)) { try $0.readAll() }
        XCTAssertTrue(image.prefix(16 * 2048).allSatisfy { $0 == 0 })
        XCTAssertEqual(image.text(16 * 2048 + 40, 8), "_BUNG_1 ")
        XCTAssertEqual(image.text(17 * 2048 + 40, 14, encoding: .utf16BigEndian), "Übung 1")
        XCTAssertEqual(image.part(image.count - 4096, 3000), Ps3DiscSamples.content(3000))
        XCTAssertTrue(userMessage { try FolderDisc.create([source], "Movie", true) }.hasPrefix("Movie is not a disc game."))
        XCTAssertEqual(try FolderDisc.create([folder.testFolder("empty")], "empty", nil).size, 34 * 2048)
        // Long names and letters with a longer capital form stay in their place.
        let long = try use(FolderDisc.create([source], String(repeating: "ß", count: 40), false)) { try $0.readAll() }
        XCTAssertEqual(long.text(16 * 2048 + 40, 33), String(repeating: "S", count: 32) + "\0")
        XCTAssertEqual(long.text(17 * 2048 + 40, 32, encoding: .utf16BigEndian), String(repeating: "ß", count: 16))
        // The capital form of this letter has three signs.
        let greek = try use(FolderDisc.create([source], String(repeating: "\u{390}", count: 16), false)) { try $0.readAt(16 * 2048 + 40, 33) }
        XCTAssertEqual(greek.text(), String(repeating: "_", count: 32) + "\0")
    }

    /// Lists can join folders from different drives.
    func testSeveralFoldersBecomeOneDisc() throws {
        let game = try Ps3DiscSamples.createGame(folder)
        let other = try folder.testFolder("Other")
        try other.testFile("ps3_game/USRDIR/eboot.bin", bytes(5))
        try other.testFile("ps3_game/USRDIR/more.dat", bytes(6))
        try other.testFile("more/last.bin", bytes(7))
        // A file hides a folder with the same name, and a folder hides a file.
        XCTAssertNotNil(try game.fileAt("PS3_DISC.SFB"))
        try other.testFile("PS3_DISC.SFB/no folder here.txt", bytes(8))
        try game.testFile("place/inside.txt", bytes(1))
        try other.testFile("PLACE", bytes(9))
        try use(Ps3Iso.open("disc", FolderDisc.create([game, other], "Game", true))) { iso in
            let files = try iso.allEntries()
            XCTAssertEqual(Set(files.map { $0.path.lowercased() }).count, files.count)
            // Of files with the same name the first one counts.
            XCTAssertEqual(try iso.find("PS3_GAME/USRDIR/EBOOT.BIN")?.size, 10_000)
            XCTAssertEqual(try iso.find("PS3_GAME/USRDIR/more.dat")?.size, 6)
            XCTAssertEqual(try iso.readFile("more/last.bin"), bytes(7))
            XCTAssertEqual(try iso.find("PS3_DISC.SFB")?.isFolder, false)
            XCTAssertEqual(try iso.find("place")?.isFolder, true)
            XCTAssertEqual(try iso.find("place/inside.txt")?.size, 1)
            XCTAssertEqual(files.count, try use(Ps3Iso.open("disc", FolderDisc.create([game], "Game", true))) { try $0.allEntries().count } + 3)
        }
    }

    func testGameFolderThatChangesWhileItIsReadStopsTheTransfer() throws {
        let game = try Ps3DiscSamples.createGame(folder)
        let disc = try FolderDisc.create([game], "Game", nil)
        try game.testFile("PS3_GAME/USRDIR/EBOOT.BIN", bytes(10))
        assertThrows(EOFException.self) { try disc.readAll() }
        disc.close()
        let job = Operation()
        job.cancel()
        assertThrows(CancellationException.self) { try FolderDisc.create([game], "Game", nil, operation: job) }
        try game.testFile("PS3_GAME/PARAM.SFO", bytes(10))
        assertThrows(UserException.self) { try FolderDisc.create([game], "Game", nil) }
    }

    func testFindsTheFilesInsideOfAllKindsOfCdSectors() throws {
        let data = Ps3DiscSamples.disc(40, seed: 3)
        for (size, start) in [(2352, 24), (2352, 16), (2048, 0), (2336, 8), (2448, 24), (2448, 16), (2340, 12), (2368, 24), (2328, 0)] {
            let image = MemorySource(Ps3DiscSamples.cdImage(data, size, start))
            let layout = try SectorLayout.of(image)
            XCTAssertEqual(layout, SectorLayout(size: size, start: start))
            var target = bytes(5 + 20 * 2048)
            try layout.read(image, 13, 20, &target, 5)
            XCTAssertEqual(target.part(5, 20 * 2048), data.part(13 * 2048, 20 * 2048))
            assertThrows(EOFException.self) { try layout.read(image, 39, 2, &target, 0) }
        }
        XCTAssertEqual(try SectorLayout.of(MemorySource(bytes(100))), .usual)
        // Large requests are read in pieces.
        let large = (0..<1200 * 2048).map { UInt8(truncatingIfNeeded: $0 / 2048 * 3 + $0) }
        var target = bytes(1100 * 2048)
        try SectorLayout.usual.read(MemorySource(Ps3DiscSamples.cdImage(large, 2352, 24)), 50, 1100, &target, 0)
        XCTAssertEqual(target, large.part(50 * 2048, 1100 * 2048))
    }

    func testDecryptsDiscImagesWhileTheyAreRead() throws {
        let key = noise(16, seed: 7)
        var plain = Ps3DiscSamples.discWithProgram(sectors: 120, program: 45)
        plain.put(46 * 2048, noise(74 * 2048, seed: 8))
        // Sectors that were never written stay empty on an encrypted disc.
        plain.put(70 * 2048, bytes(3 * 2048))
        let encrypted = Ps3DiscSamples.encrypt(plain, key, [0...30, 50...60, 100...119])
        var expected = plain
        expected.put(0, encrypted, count: 2048)
        XCTAssertNotEqual(encrypted.part(45 * 2048, 2048), plain.part(45 * 2048, 2048))
        let source = try EncryptedDisc.open(MemorySource(encrypted), key)
        XCTAssertTrue(source is EncryptedDisc)
        try compare(expected, source)

        // An image that is decrypted already keeps the list of its areas.
        let done = MemorySource(expected)
        XCTAssertTrue(try EncryptedDisc.open(done, key) === done)
        // Without encrypted areas there is nothing to do.
        let whole = MemorySource(Ps3DiscSamples.encrypt(plain, key, [0...119]))
        XCTAssertTrue(try EncryptedDisc.open(whole, key) === whole)
        let small = MemorySource(bytes(100))
        XCTAssertTrue(try EncryptedDisc.open(small, key) === small)
    }

    func testSeveralThreadsReadTheSameEncryptedImage() throws {
        let key = noise(16, seed: 7)
        let plain = Ps3DiscSamples.discWithProgram(sectors: 400, program: 45)
        let source = try EncryptedDisc.open(MemorySource(Ps3DiscSamples.encrypt(plain, key, [0...30, 390...399])), key)
        let wrong = Atomic(0)
        DispatchQueue.concurrentPerform(iterations: 200) { i in
            let position = 31 * 2048 + i * 3000
            if (try? source.readAt(position, 5000)) != plain.part(position, 5000) { wrong.add(1) }
        }
        XCTAssertEqual(wrong.value, 0)
    }

    func testReadsCutOffAndDamagedEncryptedImagesWithoutCrash() throws {
        let key = bytes(16)
        let plain = Ps3DiscSamples.discWithProgram(sectors: 60, program: 45)
        let encrypted = Ps3DiscSamples.encrypt(plain, key, [0...30, 50...59])
        for size in [17 * 2048, 21 * 2048 + 100, 40 * 2048 + 1000, 45 * 2048 + 3, 45 * 2048 + 40] {
            let source = try EncryptedDisc.open(MemorySource(Array(encrypted.prefix(size))), key)
            XCTAssertEqual(try source.readAll().count, size)
        }
        // Complete blocks at the end of a sector that was cut off can still be read.
        XCTAssertEqual(try EncryptedDisc.open(MemorySource(Array(encrypted.prefix(45 * 2048 + 40))), key).readAt(45 * 2048, 32), plain.part(45 * 2048, 32))
        var random = JavaRandom(9)
        for _ in 0..<300 {
            var damaged = encrypted
            for _ in 0..<20 { damaged[random.nextInt(24 * 2048)] = UInt8(truncatingIfNeeded: random.nextInt()) }
            damaged[3] = UInt8(1 + random.nextInt(39))
            XCTAssertEqual(try EncryptedDisc.open(MemorySource(damaged), key).readAll().count, damaged.count)
        }
    }

    func testFindsKeysNextToTheImageAndInTheFolderForKeys() throws {
        for path in ["PS3ISO/Sport", "REDKEY/Sport", "PS3ISO/REDKEY"] { try folder.testFolder(path) }
        let tree = SharedTree(share: NetServerShare(folder: folder))
        func key(_ path: String...) throws -> UInt8? {
            tree.forget()
            return try SharedKeys.find(tree, path)?.first
        }
        XCTAssertNil(try key("PS3ISO", "Sport", "A.iso"))
        try folder.testFile("PS3ISO/REDKEY/B.dkey", "no key".utf8Bytes)
        try folder.testFile("REDKEY/A.dkey", "\u{FEFF}\n 0101 0101-01010101 0101010101010101 \nmore".utf8Bytes)
        XCTAssertEqual(try key("PS3ISO", "Sport", "A.iso"), 1)
        try folder.testFile("REDKEY/Sport/A.key", [UInt8](repeating: 2, count: 16))
        XCTAssertEqual(try key("PS3ISO", "Sport", "A.iso.0"), 2)
        try folder.testFile("PS3ISO/Sport/a.DKEY", String(repeating: "03", count: 16).utf8Bytes)
        XCTAssertEqual(try key("PS3ISO", "Sport", "A.iso"), 3)
        XCTAssertNil(try key("PS3ISO", "B.iso"))
    }

    func testJoinsThePartsOfSplitFiles() throws {
        let sizes = [
            ("Game.iso.0", 3000), ("Game.iso.1", 3000), ("Game.iso.2", 500), ("Game.iso.4", 9), ("data.66600", 10), ("data.66601", 5), ("single.iso.0", 7),
            ("gap.66600", 3), ("gap.66602", 3), ("lone.66601", 6), ("lone.iso.1", 8), ("two.iso.00", 4), ("two.iso.0", 3), ("two.iso.1", 2), ("plain.0", 1),
        ]
        for (name, size) in sizes { try folder.testFile(name, Ps3DiscSamples.content(size)) }
        let tree = SharedTree(share: NetServerShare(folder: folder))
        func size(_ name: String) throws -> Int? { try tree.open([name]).map { file in use(file.source) { $0.size } } }
        XCTAssertEqual(try size("Game.iso.0"), 6500)
        XCTAssertEqual(try size("game.ISO"), 6500)
        XCTAssertEqual(try size("Game.iso.1"), 3000)
        XCTAssertEqual(try size("data.66600"), 15)
        XCTAssertEqual(try size("data"), 15)
        XCTAssertEqual(try size("single.iso"), 7)
        XCTAssertNil(try size("Game"))
        // An image tells the console how large it is. For other files a missing part would not be noticed.
        for name in ["gap", "gap.66600"] { XCTAssertEqual(userMessage { _ = try size(name) }, "Part gap.66601 is missing.") }
        // Parts behind a gap and parts without a first one are files of their own.
        XCTAssertEqual(try size("gap.66602"), 3)
        XCTAssertEqual(try size("Game.iso.4"), 9)
        XCTAssertEqual(try size("lone.66601"), 6)
        XCTAssertNil(try size("lone"))
        XCTAssertEqual(try size("lone.iso.1"), 8)
        XCTAssertNil(try size("lone.iso"))
        // This name does not belong to the parts with one digit.
        XCTAssertEqual(try size("two.iso.00"), 4)
        XCTAssertEqual(try size("two.iso.0"), 5)
        // Only images have parts with this ending.
        XCTAssertEqual(try size("plain.0"), 1)
        XCTAssertNil(try size("plain"))
        XCTAssertEqual(try tree.list([])?.map(\.name), sizes.map(\.0).sorted { compareCapitals($0, $1) < 0 })

        XCTAssertEqual(SharedTree.partNames("a.iso.0").prefix(2), ["a.iso.0", "a.iso.1"])
        XCTAssertEqual(SharedTree.partNames("a.66600").last, "a.66699")
        XCTAssertEqual(SharedTree.partNames("a.iso.66600")[1], "a.iso.66601")
        for name in ["a.iso", "a.iso.1", "a.iso.00", "a.66601", "a.iso.100", "a.0"] { XCTAssertEqual(SharedTree.partNames(name), []) }
        XCTAssertEqual(try tree.find(["DATA.66600"])?.file?.identity, folder.path + "/data.66600")
    }
}
