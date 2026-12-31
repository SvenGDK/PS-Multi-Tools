import XCTest
@testable import Core

final class PackageSummaryTests: XCTestCase {
    private func read(_ name: String, _ changes: String = "") throws -> PackageSummary {
        try PackageSummary.read(MemorySource(TestData.change(TestData.read(name), changes)), name)
    }

    /// All parts of a split package.
    private func split(_ start: String) throws -> [MemoryFile] { SplitSamples.inMemory(try SplitSamples.packages().filter { $0.name.hasPrefix(start) }) }

    func testReadsAPackageOfThePs4() throws {
        let summary = try read("ps4.pkg")
        XCTAssertEqual(.ps4, summary.console)
        XCTAssertEqual("Sample Game \u{2122} 2", summary.title)
        XCTAssertEqual("CUSA12345", summary.titleId)
        XCTAssertEqual("EP0001-CUSA12345_00-SAMPLEGAME000001", summary.contentId)
        XCTAssertEqual(.game, summary.kind)
        XCTAssertEqual("01.03", summary.version)
        XCTAssertEqual("GD", summary.contentTypeName)
        XCTAssertEqual(6_619_136, summary.packageSize)
        XCTAssertEqual(6_619_136, summary.fileSize)
        XCTAssertTrue(summary.isComplete)
        XCTAssertEqual(try TestData.read("ps4.pkg").toHex(0xFE0, 32), summary.digest)
        XCTAssertEqual(64, summary.digest.count)
        let icon = try use(Ps4Package.open(MemorySource(TestData.read("ps4.pkg")), "ps4.pkg")) { try $0.readFile("icon0.png") }
        XCTAssertEqual(124, icon?.count)
        XCTAssertEqual(icon, summary.icon)
    }

    func testNamesTheContentLikeTheInstallationService() throws {
        func check(_ type: String, _ kind: PackageKind, _ name: String, _ changes: String, line: UInt = #line) throws {
            let summary = try read(name, changes)
            XCTAssertEqual(type, summary.contentTypeName, line: line)
            XCTAssertEqual(kind, summary.kind, line: line)
        }
        try check("GD", .update, "ps4.pkg", "78=40000000")
        try check("AC", .addOn, "ps4.pkg", "74=0000001B")
        try check("AC", .theme, "ps4.pkg", "74=0000001B,98=00000001")
        try check("AL", .addOn, "ps4.pkg", "74=0000001C")
        try check("DP", .update, "ps4.pkg", "74=0000001E")
        try check("", .other, "ps4.pkg", "74=00000019")
        try check("GD", .update, "ps5.pkg", "D0078=60000000")
        try check("AC", .addOn, "ps5.pkg", "D0074=00000021")
        try check("AL", .addOn, "ps5.pkg", "D0074=00000022")
    }

    func testReadsAPackageOfThePs5() throws {
        let summary = try read("ps5.pkg")
        XCTAssertEqual(.ps5, summary.console)
        XCTAssertEqual("Beispiel Spiel", summary.title)
        XCTAssertEqual("PPSA54321", summary.titleId)
        XCTAssertEqual("UP0002-PPSA54321_00-SAMPLEGAME000005", summary.contentId)
        XCTAssertEqual(.game, summary.kind)
        XCTAssertEqual("01.002.003", summary.version)
        XCTAssertEqual("GD", summary.contentTypeName)
        // The installation data behind the metadata is not part of the size in the header.
        XCTAssertEqual(0xF0000, summary.packageSize)
        XCTAssertEqual(998_387, summary.fileSize)
        XCTAssertTrue(summary.isComplete)
        XCTAssertEqual("", summary.digest)
        XCTAssertEqual(125, summary.icon?.count)
        XCTAssertFalse(summary.hasOnlyDetails)
    }

    func testReadsTheMetadataOfAPackageOfThePs5() throws {
        let summary = try read("ps5.pkg", "part:D0000+20000")
        XCTAssertEqual(.ps5, summary.console)
        XCTAssertEqual("Beispiel Spiel", summary.title)
        XCTAssertEqual("GD", summary.contentTypeName)
        XCTAssertEqual(0x20000, summary.fileSize)
        XCTAssertTrue(summary.hasOnlyDetails)
        XCTAssertFalse(summary.isComplete)
        XCTAssertEqual(125, summary.icon?.count)
    }

    func testReadsSplitPackagesWithoutJoiningThem() throws {
        let ps5 = try PackageMerger.find(split("x")).sets
        XCTAssertEqual(1, ps5.count)
        try use(ps5[0].open()) { source in
            let whole = try read("ps5.pkg")
            let summary = try PackageSummary.read(source, ps5[0].outputName)
            XCTAssertEqual(whole.contentId, summary.contentId)
            XCTAssertEqual(whole.packageSize, summary.packageSize)
            XCTAssertEqual(0xF0000, summary.fileSize)
            XCTAssertEqual(whole.icon, summary.icon)
        }
        // The parts of the PS4 package are only the start of it.
        let ps4 = try PackageMerger.find(split("y")).sets
        XCTAssertEqual(1, ps4.count)
        XCTAssertEqual("The parts are smaller than the package: 8.00 KB of 6.31 MB. A part is missing or incomplete.", ps4[0].problem)
        assertThrows(UserException.self) { try ps4[0].open() }
    }

    func testLeavesTheSourceOpenAndReadsLittle() throws {
        for (name, most) in [("ps4.pkg", 3), ("ps5.pkg", 3)] {
            let source = CountedSource(try TestData.read(name))
            _ = try PackageSummary.read(source, name)
            XCTAssertFalse(source.isClosed)
            XCTAssertLessThanOrEqual(source.reads, most, name)
            XCTAssertLessThanOrEqual(source.bytes, most * 0x10000, name)
            source.close()
        }
    }

    func testReadsWhatThereIsOfAnIncompletePackage() throws {
        let ps4 = try read("ps4.pkg", "cut:3000")
        XCTAssertEqual("CUSA12345", ps4.title)
        XCTAssertEqual("EP0001-CUSA12345_00-SAMPLEGAME000001", ps4.contentId)
        XCTAssertEqual("", ps4.version)
        XCTAssertNil(ps4.icon)
        XCTAssertFalse(ps4.isComplete)
        let ps5 = try read("ps5.pkg", "cut:D4000")
        XCTAssertEqual("Beispiel Spiel", ps5.title)
        XCTAssertNil(ps5.icon)
        XCTAssertFalse(ps5.isComplete)
    }

    func testSaysClearlyWhenAFileIsSomethingElse() throws {
        func problem(_ name: String, _ data: [UInt8]) -> String {
            do {
                return "\(try PackageSummary.read(MemorySource(data), name))"
            } catch {
                return describe(error)
            }
        }
        XCTAssertEqual("ps3.pkg is not a package of the PS4 or PS5.", problem("ps3.pkg", try TestData.read("ps3.pkg")))
        XCTAssertEqual("game.zip is not a package of the PS4 or PS5.", problem("game.zip", []))
        XCTAssertEqual("game.pkg is not a package of the PS4 or PS5.", problem("game.pkg", bytes(5000)))
        XCTAssertEqual("x_1.pkg is a middle part of a split package. Open x_sc.pkg.", problem("x_1.pkg", bytes(5000)))
        XCTAssertEqual("ps4.pkg is not a PS4 package.", problem("ps4.pkg", try TestData.change(TestData.read("ps4.pkg"), "cut:800")))
        let ps5 = try TestData.read("ps5.pkg")
        XCTAssertEqual("x_0.pkg is incomplete. Its details are in x_sc.pkg. Open that file.", problem("x_0.pkg", ps5.part(0, 0xA0000)))
        XCTAssertEqual("ps5.pkg is incomplete. Its details are in the missing end of the file.", problem("ps5.pkg", ps5.part(0, 0x90000)))
    }
}
