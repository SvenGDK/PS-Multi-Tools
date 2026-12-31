import XCTest
@testable import Core

/// What the comparison with the desktop version in ``PackageScenariosTests`` and ``PackageFoldersTests`` does not show.
final class PackageInfoTests: XCTestCase {
    private static let notAPackage = " is not a package. Open a PKG or PBP file, a PARAM.SFO or the folder of a game."
    /// All test files whose content can be read.
    private let samples = ["ps3.pkg", "debug.pkg", "psp.pkg", "ps4.pkg", "ps5.pkg", "EBOOT.PBP"]

    private func open(_ name: String, _ changes: String = "") throws -> PackageInfo {
        try PackageInfo.open(MemorySource(TestData.change(TestData.read(name), changes)), name)
    }

    func testSavesTheFilesOfPackages() throws {
        for name in samples {
            try use(open(name)) { info in
                XCTAssertTrue(info.canSaveFiles)
                let target = try temporaryFolder()
                let operation = Operation()
                try info.saveFiles(info.files, target, operation)
                XCTAssertEqual(1, operation.progress.value.fraction)
                for file in info.files where !file.isFolder {
                    let saved = try TestData.content(target, file.name)
                    XCTAssertEqual(file.size, saved.count, "\(name) \(file.name)")
                    if let data = try info.readFile(file.name) { XCTAssertEqual(data, saved, "\(name) \(file.name)") }
                }
                operation.cancel()
                assertThrows(CancellationException.self) { try info.saveFiles(info.files, target, operation) }
            }
        }
    }

    func testReadsFilesFromSeveralThreads() throws {
        for name in samples {
            try use(open(name)) { info in
                let names = info.files.filter { !$0.isFolder && $0.size > 0 && $0.size <= 1 << 20 }.map(\.name)
                let expected = try names.map { PackageDump.hash(try info.readFile($0)) }
                DispatchQueue.concurrentPerform(iterations: 200) { i in
                    XCTAssertEqual(expected[i % names.count], PackageDump.hash(try? info.readFile(names[i % names.count])), "\(name) \(names[i % names.count])")
                }
            }
        }
    }

    func testAsksAWebServerOnlyAFewTimes() throws {
        // The largest number of requests for the details and for the icon.
        for (name, details, icon) in [("ps3.pkg", 1, 1), ("psp.pkg", 1, 1), ("vita.pkg", 1, 1), ("EBOOT.PBP", 1, 1), ("ps4.pkg", 1, 1), ("ps5.pkg", 3, 3)] {
            let source = CountedSource(try TestData.read(name))
            try use(PackageInfo.open(source, name)) { info in
                XCTAssertLessThanOrEqual(source.reads, details, "\(name) for the details")
                _ = try info.readIcon()
                XCTAssertLessThanOrEqual(source.reads, icon, "\(name) with the icon")
                XCTAssertFalse(source.isClosed)
            }
            XCTAssertTrue(source.isClosed, name)
        }
    }

    func testFindsTheEndOfASplitPackage() throws {
        let parts = try SplitSamples.packages()
        let folder = try TestData.save(temporaryFolder(), parts.filter { $0.name.hasPrefix("x") })
        let first = DiskFile(folder.path + "/x_0.pkg")
        try use(PackageInfo.open(first, .ps5Package, folder: folder)) { info in
            XCTAssertEqual("Beispiel Spiel", info.title)
            XCTAssertEqual("x_0.pkg", info.name)
            XCTAssertEqual(0x50000, info.size)
            XCTAssertEqual(["x_sc.pkg"], info.details.filter { $0.label == "Details from" }.map(\.value))
            XCTAssertNotNil(try info.readIcon())
        }
        let middle = DiskFile(folder.path + "/x_1.pkg")
        XCTAssertEqual("x_0.pkg is incomplete. Its details are in x_sc.pkg. Open that file.", userMessage { try PackageInfo.open(first, .ps5Package) })
        XCTAssertEqual("x_1.pkg is a middle part of a split package. Open x_sc.pkg.", userMessage { try PackageInfo.open(middle, .unknown, folder: folder) })
        try DiskFile(folder.path + "/x_sc.pkg").delete()
        let missing = "x_0.pkg is incomplete. Its details are in x_sc.pkg, which is not in the same folder."
        XCTAssertEqual(missing, userMessage { try PackageInfo.open(first, .ps5Package, folder: folder) })

        // A package with only two files has no number in the name of the first one.
        try TestData.save(folder, [("Tube.pkg", SplitSamples.find(parts, "x_0.pkg") + SplitSamples.find(parts, "x_1.pkg"))])
        let single = DiskFile(folder.path + "/Tube.pkg")
        let noEnd = "Tube.pkg is incomplete. Its details are in the missing end of the file."
        for place in [folder, nil] { XCTAssertEqual(noEnd, userMessage { try PackageInfo.open(single, .ps5Package, folder: place) }) }
        try TestData.save(folder, [("Tube_sc.pkg", SplitSamples.find(parts, "x_sc.pkg"))])
        try use(PackageInfo.open(single, .ps5Package, folder: folder)) { info in
            XCTAssertEqual("PPSA54321", info.titleId)
            XCTAssertEqual(["Tube_sc.pkg"], info.details.filter { $0.label == "Details from" }.map(\.value))
        }

        // The same with addresses of a web server. All sources are closed at the end.
        let sources = ["x_0.pkg": CountedSource(try SplitSamples.find(parts, "x_0.pkg")), "x_sc.pkg": CountedSource(try SplitSamples.find(parts, "x_sc.pkg"))]
        try use(PackageInfo.open(sources["x_0.pkg"]!, "x_0.pkg", neighbor: { sources[$0] })) { XCTAssertEqual("PPSA54321", $0.titleId) }
        XCTAssertTrue(sources.values.allSatisfy(\.isClosed))
    }

    func testClosesTheSourceWhenAFileCannotBeOpened() throws {
        for (name, data) in [
            ("x.pkg", bytes(500)), ("x.zip", bytes(500)), ("x.pbp", "\0PBP".utf8Bytes), ("ps4.pkg", try TestData.read("ps4.pkg").part(0, 0x100)),
            ("ps5.pkg", try TestData.read("ps5.pkg").part(0, 0x9000)),
        ] {
            let source = CountedSource(data)
            assertThrows(UserException.self) { try PackageInfo.open(source, name) }
            XCTAssertTrue(source.isClosed, name)
        }
        XCTAssertEqual("x.zip" + Self.notAPackage, userMessage { try PackageInfo.open(MemorySource(bytes(500)), "x.zip") })
        XCTAssertEqual("x.iso" + Self.notAPackage, userMessage { try PackageInfo.open(MemoryFile("x.iso", bytes(9)), .ps3Iso) })
    }

    func testReadsWhatThereIsOfAnIncompletePackage() throws {
        try use(open("ps3.pkg", "cut:C00")) { info in
            XCTAssertEqual("The file is incomplete: 4.55 KB is missing at the end. Download or copy it again.", info.warning)
            XCTAssertNotNil(info.sfo)
            XCTAssertNotNil(try info.readIcon())
            XCTAssertNotNil(try info.readFile("SND0.AT3"))
            XCTAssertNil(try info.readFile("USRDIR/EBOOT.BIN"))
            XCTAssertEqual(0, try info.readTrophies().count)
            XCTAssertNil(try info.verify(Operation()))
        }
        try use(open("ps4.pkg", "cut:3000")) { info in
            XCTAssertEqual("The file is incomplete: 6.30 MB is missing at the end. Download or copy it again.", info.warning)
            XCTAssertEqual("CUSA12345", info.title)
            XCTAssertFalse(info.files.isEmpty)
            for file in info.files { XCTAssertNil(try info.readFile(file.name), file.name) }
        }
        try use(open("ps5.pkg", "cut:D4000")) { info in
            XCTAssertEqual("Beispiel Spiel", info.title)
            XCTAssertNotNil(info.json)
            XCTAssertNil(try info.readIcon())
        }
    }

    func testListsThePicturesAndReadsTheFirstOneThatWorks() throws {
        try use(open("ps5.pkg")) { info in
            XCTAssertEqual(.ps5, info.console)
            XCTAssertTrue(info.pictures().contains { $0.name == "icon0.png" })
            // Both exist, so only one of them is listed.
            for picture in info.pictures() where picture.name.hasSuffix(".dds") { XCTAssertNil(info.find(picture.name.dropLast(4) + ".png")) }
            for picture in info.pictures() { if let data = try info.readPicture(picture.name) { XCTAssertGreaterThan(try Pictures.sizeOf(data).width, 0, picture.name) } }
            XCTAssertEqual(try info.readFile("icon0.png"), try info.readPicture("missing.png", "param.json", "icon0.png"))
            XCTAssertNil(try info.readPicture("missing.png"))
        }
    }

    func testGivesOnlySmallFilesAsBytes() throws {
        try use(open("ps3.pkg")) { info in
            XCTAssertEqual(4001, try info.readFile("usrdir/eboot.bin")?.count)
            XCTAssertNil(try info.readFile("USRDIR/EBOOT.BIN", maxSize: 4000))
            XCTAssertNil(try info.readFile("USRDIR"))
            XCTAssertNil(try info.readFile("missing"))
            XCTAssertEqual("The file missing is missing.", userMessage { try info.openFile(PackageFile(name: "missing", size: 1)) })
        }
    }

    func testPutsTitlesIntoOneLine() {
        XCTAssertEqual("One two three four", oneLine("  One\r\ntwo\tthree\n\n four \r"))
        XCTAssertEqual("", oneLine("\r\n \t"))
    }

    func testReadsTheValuesOfThePublishingTools() {
        XCTAssertEqual(["c_date": "20200101", "sdk_ver": "07508000", "x": ""], PackageInfo.publishingInfo("c_date=20200101, sdk_ver=07508000,c_date=1,other,x="))
        for (digits, date) in [("20200131", "2020-01-31"), ("20200229", "2020-02-29")] { XCTAssertEqual(date, PackageInfo.dateText(digits)) }
        for text in ["20210229", "20201301", "20200100", "2020013", "00000101", "", "today"] { XCTAssertEqual(text, PackageInfo.dateText(text)) }
    }
}
