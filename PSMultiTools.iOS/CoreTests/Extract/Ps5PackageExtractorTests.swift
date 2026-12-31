import XCTest
@testable import Core

final class Ps5PackageExtractorTests: XCTestCase {
    private let log = Atomic<[String]>([])
    private lazy var operation = Operation { [log] line in log.run { $0.append(line) } }
    private lazy var root = try! temporaryFolder()
    private var target: DiskFolder { DiskFolder(root.path + "/target") }

    private func open(
        _ data: [UInt8], _ passcode: String = TestPackages.zeros, name: String = "test.pkg", withInstallationData: Bool = false, withGameFiles: Bool? = nil
    ) throws -> Ps5PackageExtractor {
        let options = Ps5ExtractOptions(passcode: passcode, withGameFiles: withGameFiles, withInstallationData: withInstallationData)
        return try Ps5PackageExtractor.open(TestPackageFile(name, data), options, operation, neighbours: root)
    }

    private func messageOf(_ data: [UInt8], _ passcode: String = TestPackages.zeros, name: String = "test.pkg", line: UInt = #line) -> String {
        userMessage(line: line) { try open(data, passcode, name: name).close() }
    }

    private func pathOf(_ line: String) -> String { String(line.split(separator: " ", maxSplits: 2)[2]) }

    private func changed(_ data: [UInt8], _ change: (inout [UInt8]) -> Void) -> [UInt8] {
        var data = data
        change(&data)
        return data
    }

    /// Extracts everything and compares it with what the desktop program extracted. Returns the lines of the log.
    @discardableResult
    private func check(_ data: [UInt8], _ passcode: String, _ name: String) throws -> [String] {
        let file = TestPackageFile(name + ".pkg", data)
        let expected = TestPackages.list(name)
        let count = expected.filter { !$0.hasPrefix("empty") }.count
        log.value = []
        try use(Ps5PackageExtractor.open(file, Ps5ExtractOptions(passcode: passcode, withInstallationData: true), operation)) { package in
            XCTAssertTrue(package.hasGameFiles)
            XCTAssertEqual(package.files.sorted { $0.path < $1.path }.map { "\($0.size) \($0.path)" }, expected.prefix(count).map { $0.substringAfter(" ") })
            XCTAssertEqual(package.totalSize, package.files.reduce(0) { $0 + $1.size })
            let result = try package.extract(target, operation)
            XCTAssertEqual(result.files, count)
            XCTAssertEqual(result.encrypted, [])
        }
        XCTAssertEqual(try TestPackages.listOf(target), expected)
        XCTAssertFalse(file.isOpen)
        try target.delete()
        return log.value
    }

    func testExtractsAFakeSignedPackage() throws {
        let lines = try check(TestPackages.ps5App, TestPackages.zeros, "ps5-app")
        XCTAssertEqual(Array(lines.dropLast()), [
            "Test \u{6E2C}\u{8A66}, UP9000-PPSA00000_00-PROSPERO00000000",
            "Opening the image. It is not encrypted (fake-signed package).",
            "Reading the files with naps_pkg_layout.dat.",
        ])
        XCTAssertTrue(Pattern("\\d+ files, 1\\.\\d+ MB").matches(lines.last!), lines.last!)
    }

    func testExtractsAnEncryptedPackage() throws {
        let lines = try check(TestPackages.ps5Key, TestPackages.passcode, "ps5-key")
        XCTAssertEqual(lines[0], "Encrypted, EP1000-PPSA00001_00-ENCRYPTED0000001")
        XCTAssertEqual(lines[1], "Opening the image. It is encrypted.")
        XCTAssertEqual(lines.last, "8 files, 620 KB")
    }

    func testExtractsPackagesOfOlderPrograms() throws {
        let plain = "Opening the image. It is not encrypted."
        let encrypted = "Opening the image. It is encrypted."
        let unpacked = "Opening the inner image (not packed)."
        let packed = "Opening the inner image (in a PFSC container)."
        XCTAssertEqual(try check(TestPackages.ps5Plain, TestPackages.passcode, "ps5-plain")[1...2], [plain, unpacked])
        XCTAssertEqual(try check(TestPackages.ps5Zlib, TestPackages.passcode, "ps5-zlib")[1...2], [plain, packed])
        XCTAssertEqual(try check(TestPackages.ps5Kraken, TestPackages.passcode, "ps5-kraken")[1...2], [encrypted, packed])
        XCTAssertEqual(try check(TestPackages.ps5Direct, TestPackages.passcode, "ps5-direct").dropFirst(), [encrypted, "6 files, 608 KB"])
        XCTAssertEqual(try check(TestPackages.ps5Inner, TestPackages.passcode, "ps5-plain")[1...2], [encrypted, unpacked])
    }

    func testExtractsWhatCanBeReadWithAnOldBlockTable() throws {
        let expected = TestPackages.list("ps5-old")
        let files = expected.filter { !$0.hasPrefix("error") }
        try use(open(TestPackages.ps5Old, TestPackages.passcode)) { package in
            XCTAssertEqual(userMessage { try package.extract(target, operation) }, expected.last?.removePrefix("error "))
            XCTAssertEqual(try TestPackages.listOf(target), files)
            let readable = Set(files.map(pathOf))
            let missing = package.files.map(\.path).filter { !readable.contains($0) }
            XCTAssertEqual(missing, ["level/one/map.bin", "level/two/b.txt"])

            // The others can be extracted without an error.
            try target.delete()
            let result = try package.extract(target, operation, selection: package.files.map(\.path).filter { !missing.contains($0) })
            XCTAssertEqual(result.files, files.filter { !$0.hasPrefix("empty") }.count)
            XCTAssertEqual(try TestPackages.listOf(target), files.dropLast())
        }
    }

    func testExtractsOnlyTheChosenFiles() throws {
        try use(open(TestPackages.ps5Key, TestPackages.passcode, withInstallationData: true)) { package in
            let chosen = ["level/one/map.bin", "empty.txt", "sce_sys/nptitle.dat", "sce_suppl/common/etc/pfsimage.xml", "not/there"]
            XCTAssertEqual(try package.extract(target, operation, selection: chosen).files, 4)
            XCTAssertEqual(try TestPackages.listOf(target), TestPackages.list("ps5-key").filter { chosen.contains(pathOf($0)) })
            XCTAssertEqual(try package.extract(target, operation, selection: []).files, 0)
        }
    }

    func testSavesMetadataThatThePasscodeDoesNotOpen() throws {
        // The image of a fake-signed package can be read with any passcode, but not its license.
        let expected = TestPackages.list("ps5-app")
        try use(open(TestPackages.ps5App, TestPackages.passcode, name: "app.pkg")) { package in
            let result = try package.extract(target, operation)
            XCTAssertTrue(result.encrypted.contains("license.dat"))
            XCTAssertEqual(result.files, expected.filter { !$0.hasPrefix("empty") && !$0.contains("sce_suppl") }.count)
            let written = try TestPackages.listOf(target)
            let raw = written.filter { $0.contains("encrypted/") }
            XCTAssertEqual(raw.count, result.encrypted.count)
            XCTAssertTrue(raw.map(pathOf).contains("encrypted/app.pkg_400"))
            XCTAssertTrue(Set(written).subtracting(raw).isSubset(of: expected))
            XCTAssertEqual(written.filter { !$0.hasPrefix("empty") }.map(pathOf).sorted(), package.files.map(\.path).sorted())
            XCTAssertTrue(log.value.contains("license.dat is encrypted for the console. It is saved as it is: encrypted/app.pkg_400"))
        }
    }

    func testExtractsOnlyTheMetadataOfStorePackages() throws {
        let data = changed(TestPackages.ps5Key) { $0[5] = 0x80 }
        let text = "The game files of store packages are encrypted with a key that only a console has. They cannot be extracted."
        try use(open(data)) { package in
            XCTAssertFalse(package.hasGameFiles)
            XCTAssertEqual(package.title, "Encrypted")
            XCTAssertEqual(try package.extract(target, operation).files, package.files.count)
            let written = try TestPackages.listOf(target)
            XCTAssertTrue(written.map(pathOf).allSatisfy { $0.hasPrefix("sce_sys/") || $0.hasPrefix("encrypted/") })
            XCTAssertTrue(Set(written.filter { $0.contains("sce_sys/") }).isSubset(of: TestPackages.list("ps5-key")))
        }
        XCTAssertEqual(userMessage { try open(data, withGameFiles: true) }, text)
        XCTAssertEqual(userMessage { try Ps5Image.open(TestPackageFile("a.pkg", data), TestPackages.passcode, operation) }, text)
    }

    func testTakesTheDetailsOfASplitPackageFromItsLastPart() throws {
        let data = TestPackages.ps5Key
        let end = data.i64le(0x58)
        let first = data.part(0, end)
        let last = data.part(end, data.count - end)
        let alone = messageOf(first, TestPackages.passcode, name: "game_0.pkg")
        XCTAssertEqual(alone, "game_0.pkg is incomplete. Its details are in game_sc.pkg, which is not in the same folder.")
        XCTAssertEqual(messageOf(first, TestPackages.passcode, name: "game.pkg"), "game.pkg is incomplete. Its details are in the missing end of the file.")
        XCTAssertEqual(messageOf(bytes(5000), TestPackages.passcode, name: "game_1.pkg"), "game_1.pkg is a middle part of a split package. Open game_sc.pkg.")

        try root.write("game_sc.pkg", last)
        let expected = TestPackages.list("ps5-key").filter { !$0.contains("sce_suppl") }
        try use(open(first, TestPackages.passcode, name: "game_0.pkg", withInstallationData: true)) { package in
            XCTAssertEqual(package.title, "Encrypted")
            _ = try package.extract(target, operation)
            XCTAssertEqual(try TestPackages.listOf(target), expected)
        }
        try target.delete()
        // A package with only two files has no number in the name of the first one.
        try use(open(first, TestPackages.passcode, name: "game.pkg", withInstallationData: true)) { package in
            _ = try package.extract(target, operation)
            XCTAssertEqual(try TestPackages.listOf(target), expected)
        }
        try target.delete()
        // The entries that cannot be read get the name of the part that has them.
        try use(open(last, name: "game_sc.pkg")) { package in
            XCTAssertFalse(package.hasGameFiles)
            _ = try package.extract(target, operation)
            XCTAssertTrue(try TestPackages.listOf(target).map(pathOf).contains { $0.hasPrefix("encrypted/game_sc.pkg_") })
        }
        try root.find("game_sc.pkg")?.delete()
        let message = userMessage { try Ps5Image.open(TestPackageFile("game_sc.pkg", last), TestPackages.passcode, operation) }
        XCTAssertEqual(message, "This package contains only metadata, no game files.")
        try root.write("game_sc.pkg", bytes(5000))
        XCTAssertEqual(messageOf(first, TestPackages.passcode, name: "game_0.pkg"), "game_0.pkg is damaged or incomplete. This is not a PS5 package.")
    }

    func testTellsWhatIsWrongWithAPasscodeOrAFile() {
        let good = TestPackages.ps5Key
        XCTAssertEqual(messageOf(good, "123"), "The passcode needs 32 characters.")
        XCTAssertEqual(messageOf(good, TestPackages.zeros), "The passcode or the key is wrong.")
        XCTAssertEqual(messageOf(TestPackages.ps5Kraken, TestPackages.zeros), "The passcode or the key is wrong.")
        XCTAssertEqual(messageOf(bytes(3)), "test.pkg is not a PS5 package.")
        XCTAssertEqual(messageOf(bytes(3000)), "test.pkg is not a PS5 package.")
        XCTAssertEqual(messageOf(TestPackages.ps4App), "test.pkg is a PS4 package.")

        // A package that is still being downloaded.
        XCTAssertEqual(messageOf(good.part(0, 700_000), TestPackages.passcode), "test.pkg is incomplete. Its details are in the missing end of the file.")
        let missing = changed(good) { $0.putI64le(0x18, good.count) }
        XCTAssertEqual(messageOf(missing, TestPackages.passcode), "The package is incomplete. 65,536 bytes of its image are missing.")

        let container = good.i64le(0x58)
        let tooMany = "test.pkg is damaged or incomplete. The container of the package is damaged. It has too many entries."
        XCTAssertEqual(messageOf(changed(good) { $0[container + 0x11] = 2 }), tooMany)
        XCTAssertEqual(messageOf(changed(good) { $0[container + 0x18] = 0x7F }), "test.pkg is damaged or incomplete. The package is damaged or not complete.")
        XCTAssertEqual(messageOf(changed(good) { $0[container + 0x45] = 0 }, TestPackages.passcode), "The content ID EP100 has 5 instead of 36 characters.")
        // Nobody can see some signs, so they are shown as a replacement character.
        let hidden = changed(good) { $0.put(container + 0x43, [7, 0]) }
        XCTAssertEqual(messageOf(hidden, TestPackages.passcode), "The content ID EP1\u{FFFD} has 4 instead of 36 characters.")
        let noId = changed(good) { $0[container + 0x40] = 0 }
        XCTAssertEqual(messageOf(noId, TestPackages.passcode), "The package has no content ID. It is needed together with the passcode.")

        let twice = TestPackages.ps5Plain
        let name = "a.txt\0".utf8Bytes
        let place = twice.indexOf(name)
        XCTAssertEqual(twice.indexOf(name, from: place + 1), -1)
        let sameNames = changed(twice) { $0[place] = 0x62 }
        XCTAssertEqual(messageOf(sameNames, TestPackages.passcode), "The file system of the package is damaged. It has two files with the same name.")
    }

    func testTellsWhereADamagedPackageIsDamaged() throws {
        let good = TestPackages.ps5Key
        XCTAssertTrue(try use(open(good, TestPackages.passcode)) { $0.files.contains { $0.path == "level/one/noise.bin" } })

        // The noise is stored in the image as it is, so every changed bit of it would be in the file. The digests of the image show it.
        let block = 3
        var data = changed(good) { $0[0x10000 * (block + 1) + 500] &+= 1 }
        try use(open(data, TestPackages.passcode)) { package in
            XCTAssertEqual(userMessage { try package.extract(target, operation) }, "'level/one/noise.bin' is damaged. Block \(block) of the image is damaged.")
            XCTAssertTrue(Set(try TestPackages.listOf(target).filter { !$0.hasPrefix("empty") }).isSubset(of: TestPackages.list("ps5-key")))
            XCTAssertEqual(try package.extract(target, operation, selection: ["eboot.bin"]).files, 1)
        }
        // Without the digests, the blocks of the compression notice most damages. The digest of the superblock decides whether they are used.
        let superblock = (good.i64le(0x20) - 0x10000) / 0x10000
        data[placeOf(good, 0x40A) + superblock * 32] &+= 1
        try use(open(data, TestPackages.passcode)) { _ = try $0.extract(target, operation) }
        let written = Set(try TestPackages.listOf(target))
        let changed = TestPackages.list("ps5-key").filter { !$0.contains("sce_suppl") && !written.contains($0) }
        XCTAssertEqual(changed.map(pathOf), ["level/one/noise.bin", "sce_sys/imagedigs.dat"])
    }

    func testNeverFailsInAnUnclearWayWhenAPackageIsDamaged() throws {
        var random = JavaRandom(4)
        for (good, passcode) in [(TestPackages.ps5Plain, TestPackages.passcode), (TestPackages.ps5App, TestPackages.zeros)] {
            var data = good
            let container = good.i64le(0x58)
            let superblock = good.i64le(0x20)
            let head = Array(0..<0x100) + Array(container..<container + 0x100)
            let places = head + Array(stride(from: superblock, to: superblock + 0x400, by: 3)) + Array(stride(from: superblock + 0x10000, to: superblock + 0x13000, by: 5))
            for place in places {
                data[place] = UInt8(random.nextInt(256))
                do {
                    try use(open(data, passcode)) { package in
                        _ = try package.extract(NoFolder(), Operation(), selection: package.files.map(\.path).filter { !$0.contains("noise") && !$0.contains("random") })
                    }
                } catch is UserException {
                    // Every message for the user is fine here.
                }
                data[place] = good[place]
            }
        }
    }

    func testPassesOnTheErrorsOfTheDriveAndStopsWhenItIsCancelled() throws {
        let file = TestPackageFile("key.pkg", TestPackages.ps5Key)
        let options = Ps5ExtractOptions(passcode: TestPackages.passcode)
        try use(Ps5PackageExtractor.open(file, options, operation)) { package in
            file.failFrom = 300_000
            XCTAssertThrowsError(try package.extract(target, operation, selection: ["level/one/noise.bin"])) {
                XCTAssertEqual(($0 as? IOException)?.message, "The cable is out.")
            }
            file.failFrom = Int.max
            let folder = ChangedFolder(target)
            folder.onFolder = { [operation] in operation.cancel() }
            assertThrows(CancellationException.self) { try package.extract(folder, operation, selection: ["eboot.bin", "level/one/map.bin", "level/one/noise.bin"]) }
            XCTAssertFalse(try target.walk().contains { $0.path.contains("noise") })
        }
        file.failFrom = 100
        assertThrows(IOException.self) { try Ps5PackageExtractor.open(file, options, Operation()) }
        XCTAssertFalse(file.isOpen)
        assertThrows(CancellationException.self) { try Ps5PackageExtractor.open(TestPackageFile("key.pkg", TestPackages.ps5Key), options, operation) }
    }

    func testNeedsEnoughSpace() throws {
        let folder = ChangedFolder(root)
        folder.free = 1000
        try use(open(TestPackages.ps5Key, TestPackages.passcode)) { package in
            let message = userMessage { try package.extract(folder, operation) }
            XCTAssertTrue(message.hasPrefix("Not enough space in "), message)
            XCTAssertEqual(try package.extract(folder, operation, selection: ["level/two/a.txt"]).files, 1)
        }
    }

    func testReadsSingleFiles() throws {
        let expected = Dictionary(uniqueKeysWithValues: TestPackages.list("ps5-key").map { (pathOf($0), $0.substringBefore(" ")) })
        try use(Ps5Image.open(TestPackageFile("key.pkg", TestPackages.ps5Key), TestPackages.passcode, operation)) { image in
            XCTAssertEqual(image.emptyFolders, ["level/nothing"])
            XCTAssertEqual(image.files.map(\.path), image.files.map(\.path).sorted())
            for file in image.files { XCTAssertEqual(TestPackages.hash(try image.readFile(file.path, operation)), expected[file.path]) }
            XCTAssertEqual(userMessage { try image.readFile("level/one/noise.bin", operation, maxSize: 1000) }, "The file is too large.")
            XCTAssertEqual(userMessage { try image.readFile("none", operation) }, "The package has no file 'none'.")

            let saved = try image.extractFile("level/one/map.bin", target, "my map.bin", operation)
            XCTAssertEqual(saved.name, "my map.bin")
            XCTAssertEqual(TestPackages.hash(try saved.readAll()), expected["level/one/map.bin"])
            XCTAssertEqual(try image.extract(target, operation, selection: ["empty.txt", "eboot.bin"]), 2)
        }
        let lost = "level/two/b.txt cannot be read. The package was built with an old version of LibProsperoPkg that did not store how its data is packed."
        try use(Ps5Image.open(TestPackageFile("old.pkg", TestPackages.ps5Old), TestPackages.passcode, operation)) { image in
            XCTAssertEqual(userMessage { try image.readFile("level/two/b.txt", operation) }, lost)
            XCTAssertEqual(userMessage { try image.extractFile("level/two/b.txt", target, "b.txt", operation) }, lost)
            XCTAssertNil(try target.find("b.txt"))
        }
    }

    /// Place of an entry of the container.
    private func placeOf(_ data: [UInt8], _ id: Int) -> Int {
        let container = data.i64le(0x58)
        let row = (0..<data.u32be(container + 0x10)).map { container + data.u32be(container + 0x18) + $0 * 32 }.first { data.u32be($0) == id }!
        return container + data.u32be(row + 16)
    }
}
