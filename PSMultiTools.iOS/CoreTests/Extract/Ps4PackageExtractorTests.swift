import XCTest
@testable import Core

final class Ps4PackageExtractorTests: XCTestCase {
    private let log = Atomic<[String]>([])
    private lazy var operation = Operation { [log] line in log.run { $0.append(line) } }
    private lazy var root = try! temporaryFolder()
    private var target: DiskFolder { DiskFolder(root.path + "/target") }

    private func messageOf(_ data: [UInt8], _ passcode: String? = nil, line: UInt = #line) -> String {
        userMessage(line: line) { try use(Ps4PackageExtractor.open(TestPackageFile("test.pkg", data), passcode: passcode)) { _ in } }
    }

    /// A copy with a change.
    private func changed(_ data: [UInt8], _ change: (inout [UInt8]) -> Void) -> [UInt8] {
        var data = data
        change(&data)
        return data
    }

    func testExtractsAllFilesOfAFakePackage() throws {
        let file = TestPackageFile("app.pkg", TestPackages.ps4App)
        let expected = TestPackages.list("ps4-app")
        let package = try Ps4PackageExtractor.open(file)
        XCTAssertEqual(package.contentId, TestPackages.ps4AppId)
        XCTAssertTrue(package.isFake)
        XCTAssertEqual(package.files.sorted { $0.path < $1.path }.map { "\($0.size) \($0.path)" }, expected.map { $0.substringAfter(" ") })
        XCTAssertEqual(package.totalSize, package.files.reduce(0) { $0 + $1.size })
        XCTAssertEqual(try package.extract(target, .application, operation), expected.count)
        package.close()
        XCTAssertEqual(try TestPackages.listOf(target), expected)
        XCTAssertFalse(file.isOpen)
        // The page shows the title after the work, too.
        XCTAssertEqual(package.title, "Test package")
        XCTAssertEqual(log.value, [])
    }

    func testExtractsAPackageWithItsPasscode() throws {
        let expected = TestPackages.list("ps4-addon")
        try use(Ps4PackageExtractor.open(TestPackageFile("addon.pkg", TestPackages.ps4Addon), passcode: " \(TestPackages.passcode)\n")) {
            XCTAssertEqual($0.title, "Add-on with \u{C4}")
            XCTAssertEqual(try $0.extract(target, .application, operation), expected.count - 1)
        }
        XCTAssertEqual(try TestPackages.listOf(target), expected)
        XCTAssertEqual(expected.last, "empty 0 level/empty/")
    }

    func testExtractsAFakePackageWithoutItsPasscode() throws {
        try use(Ps4PackageExtractor.open(TestPackageFile("addon.pkg", TestPackages.ps4Addon))) { _ = try $0.extract(target, .imageAndSystem, operation) }
        let expected = TestPackages.list("ps4-addon").filter { !$0.contains("license.info") }.map { line in
            let parts = line.split(separator: " ", maxSplits: 2).map(String.init)
            return "\(parts[0]) \(parts[1]) " + (parts[2].hasPrefix("sce_sys/") ? "Sc0/" + parts[2].removePrefix("sce_sys/") : "Image0/" + parts[2])
        }
        // The image has an empty folder for the metadata.
        XCTAssertEqual(try TestPackages.listOf(target), expected + ["empty 0 Image0/sce_sys/"])
        XCTAssertEqual(log.value, ["license.info is left out: it is encrypted and only the passcode opens it."])
    }

    func testExtractsOnlyTheChosenFiles() throws {
        let chosen = ["data/random.bin", "data/empty.bin", "sce_sys/icon0.png", "not/there"]
        try use(Ps4PackageExtractor.open(TestPackageFile("app.pkg", TestPackages.ps4App))) {
            XCTAssertEqual(try $0.extract(target, .application, operation, selection: chosen), 3)
            XCTAssertEqual(try $0.extract(target, .application, operation, selection: Set(chosen)), 3)
        }
        XCTAssertEqual(try TestPackages.listOf(target), TestPackages.list("ps4-app").filter { chosen.contains(String($0.split(separator: " ", maxSplits: 2)[2])) })
    }

    func testTellsWhatIsWrongWithAPasscode() {
        XCTAssertEqual(messageOf(TestPackages.ps4App, "12345"), "The passcode needs 32 characters, but this one has 5.")
        XCTAssertEqual(messageOf(TestPackages.ps4App, TestPackages.passcode), "The passcode does not belong to this package.")
        XCTAssertEqual(messageOf(TestPackages.ps4Addon, TestPackages.zeros), "The passcode does not belong to this package.")
    }

    func testRefusesStorePackagesWithoutPasscode() throws {
        // The key of the image is made for the console instead of the publishing tools.
        let data = changed(TestPackages.ps4Addon) { data in
            let entry = (0..<data.u32be(0x10)).map { data.u32be(0x18) + $0 * 32 }.first { data.u32be($0) == 0x20 }!
            data[data.u32be(entry + 16) + 100] &+= 1
        }
        XCTAssertEqual(messageOf(data), "This is not a fake package. It can only be extracted with its passcode.")
        try Ps4PackageExtractor.open(TestPackageFile("addon.pkg", data), passcode: TestPackages.passcode).close()
    }

    func testRefusesOtherAndDamagedFiles() {
        let good = TestPackages.ps4App
        XCTAssertEqual(messageOf(bytes(100)), "test.pkg is not a PS4 package.")
        XCTAssertEqual(messageOf(bytes(10_000)), "test.pkg is not a PS4 package.")
        XCTAssertEqual(messageOf(TestPackages.ps5App), "test.pkg is not a PS4 package.")
        XCTAssertEqual(messageOf(changed(good) { $0[0x77] = 0x20 }), "test.pkg is a PS5 package.")
        XCTAssertEqual(messageOf(good.part(0, 1_400_000)), "The package is incomplete: 1.34 MB of 1.38 MB. Merge the parts of a split package first.")
        XCTAssertEqual(messageOf(changed(good) { $0[0x18] = 0x7F }), "test.pkg is damaged or incomplete.")
        XCTAssertEqual(messageOf(changed(good) { $0[0x11] = 1 }), "test.pkg is damaged or incomplete.")

        let image = good.i64be(0x410)
        XCTAssertEqual(messageOf(changed(good) { $0[image] = 9 }), "test.pkg is damaged or has an unknown format.")
        for (place, value) in [(0x410, 1 << 40), (0x410, -5), (0x410, Int.max), (0x410, Int.min), (0x418, -5), (0x418, Int.min), (0x418, 0x1000)] {
            XCTAssertEqual(messageOf(changed(good) { $0.putI64be(place, value) }), "test.pkg is damaged or has an unknown format.", "\(place) \(value)")
        }
        // With another seed the keys are wrong, and everything behind the first block becomes random.
        XCTAssertEqual(messageOf(changed(good) { $0[image + 0x370] &+= 1 }), "test.pkg is damaged or has an unknown format.")
    }

    func testNeverFailsInAnUnclearWayWhenAPackageIsDamaged() throws {
        var data = TestPackages.ps4App
        let image = data.i64be(0x410)
        for (number, place) in (Array(stride(from: 0, to: 0x1000, by: 4)) + Array(stride(from: image, to: image + 0x600, by: 4))).enumerated() {
            let old = data[place]
            data[place] = UInt8(truncatingIfNeeded: Int(old) + 1 + number % 255)
            do {
                try Ps4PackageExtractor.open(TestPackageFile("test.pkg", data)).close()
            } catch is UserException {
                // Every message for the user is fine here.
            }
            data[place] = old
        }

        var random = JavaRandom(8)
        let size = data.i64be(0x418)
        for _ in 0..<200 {
            let places = (0..<3).map { _ in image + 0x10000 + random.nextInt(size - 0x10000) }
            for place in places { data[place] &+= 1 }
            do {
                try use(Ps4PackageExtractor.open(TestPackageFile("test.pkg", data))) { _ = try $0.extract(NoFolder(), .application, Operation()) }
            } catch is UserException {
                // The extraction stops at the damaged block.
            }
            for place in places { data[place] &-= 1 }
        }
    }

    func testStopsAtADamagedFileAndKeepsTheOnesInFrontOfIt() throws {
        // The sector is in the middle of the packed data.
        let data = changed(TestPackages.ps4App) { $0.put($0.i64be(0x410) + 0xD8000, bytes(0x1000)) }
        try use(Ps4PackageExtractor.open(TestPackageFile("app.pkg", data))) { package in
            XCTAssertEqual(userMessage { try package.extract(target, .application, operation) }, "The package is damaged: a block of the image cannot be unpacked.")
        }
        let written = try TestPackages.listOf(target).filter { !$0.hasPrefix("empty") }
        let expected = TestPackages.list("ps4-app")
        XCTAssertTrue(!written.isEmpty && written.count < expected.count)
        XCTAssertTrue(Set(written).isSubset(of: expected))
    }

    func testPassesOnTheErrorsOfTheDrive() throws {
        let file = TestPackageFile("app.pkg", TestPackages.ps4App)
        try use(Ps4PackageExtractor.open(file)) { package in
            file.failFrom = 900_000
            XCTAssertThrowsError(try package.extract(target, .application, operation)) { XCTAssertEqual(($0 as? IOException)?.message, "The cable is out.") }
            file.failFrom = Int.max
            _ = try package.extract(target, .application, operation)
        }
        XCTAssertEqual(try TestPackages.listOf(target), TestPackages.list("ps4-app"))
    }

    func testStopsWhenItIsCancelled() throws {
        try use(Ps4PackageExtractor.open(TestPackageFile("app.pkg", TestPackages.ps4App))) { package in
            let folder = ChangedFolder(target)
            folder.onCreate = { [operation] in if $0 == "eboot.bin" { operation.cancel() } }
            assertThrows(CancellationException.self) { try package.extract(folder, .application, operation) }
            XCTAssertEqual(try TestPackages.listOf(target).filter { $0.contains("eboot") || $0.contains(".part") }, [])
            _ = try package.extract(target, .application, Operation())
        }
        XCTAssertEqual(try TestPackages.listOf(target), TestPackages.list("ps4-app"))
        assertThrows(CancellationException.self) { try Ps4PackageExtractor.open(TestPackageFile("app.pkg", TestPackages.ps4App), operation: operation) }
    }

    func testNeedsEnoughSpace() throws {
        let folder = ChangedFolder(root)
        folder.free = 1000
        try use(Ps4PackageExtractor.open(TestPackageFile("app.pkg", TestPackages.ps4App))) { package in
            let message = userMessage { try package.extract(folder, .application, operation) }
            XCTAssertTrue(message.hasPrefix("Not enough space in "), message)
            XCTAssertEqual(try package.extract(folder, .application, operation, selection: ["data/deep/er/one.bin", "many/file00.dat"]), 2)
        }
    }
}
