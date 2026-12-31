import XCTest
@testable import Core

/// Compares small functions with values that the desktop version has written: the input, a vertical line and the result.
final class PackageValuesTests: XCTestCase {
    /// The rows of a section with their columns.
    private func lines(_ name: String) throws -> [[String]] {
        try XCTUnwrap(TestData.sections("values.txt")[name], name).trimEnd("\n").components(separatedBy: "\n").map { $0.components(separatedBy: "|").map(plain) }
    }

    private static let escaped = Pattern("\\\\(.)")

    private func plain(_ text: String) -> String { Self.escaped.replace(text) { $0[1] == "n" ? "\n" : $0[1] == "0" ? "\0" : $0[1] } }

    private func ps5Package() throws -> Ps5Package { try Ps5Package.open(MemorySource(TestData.read("ps5.pkg")), "ps5.pkg") }

    func testKnowsTheNamesOfAllEntries() throws {
        let ps4 = try lines("names of PS4").map { (id: $0[0].toInt(radix: 16)!, name: $0[1]) }
        for (id, name) in ps4 { XCTAssertEqual(name, EntryNames.ofPs4(id)) }
        let ps5 = try lines("names of PS5").map { (id: $0[0].toInt(radix: 16)!, name: $0[1]) }
        for (id, name) in ps5 { XCTAssertEqual(name, EntryNames.ofPs5(id)) }
        // No other number up to the end of the tables has a name. The desktop class for packages names this entry, not the table of the library.
        XCTAssertEqual(ps4.count, (0...0x3000).filter { EntryNames.ofPs4($0) != nil }.count)
        XCTAssertEqual(Set(ps5.map(\.id)).union([EntryNames.imageDigests]), Set((0...ps5.map(\.id).max()! + 0x100).filter { EntryNames.ofPs5($0) != nil }))
        for id in [-1, 0xFFFF_FFFF] {
            XCTAssertNil(EntryNames.ofPs4(id))
            XCTAssertNil(EntryNames.ofPs5(id))
        }
    }

    func testFindsTheRegionOfAPackage() throws {
        for row in try lines("regions") { XCTAssertEqual(row[2], PackageRegions.of(row[0], row[1]), row.description) }
    }

    func testReadsThePartsOfAContentId() throws {
        for row in try lines("content ids") {
            XCTAssertEqual(row[1], Ps5ParamInfo.titleIdOf(row[0]), row[0])
            XCTAssertEqual(row[2], Ps5ParamInfo.regionOf(row[0]), row[0])
            XCTAssertEqual(row[3], NpPackage.titleIdOf(row[0]), row[0])
        }
    }

    func testWritesTheNumbersOfAFirmware() throws {
        for row in try lines("firmware") { XCTAssertEqual(row[1], Ps5ParamInfo.firmwareText(row[0]), row[0]) }
        XCTAssertEqual("", Ps5ParamInfo.firmwareText("0x+900"))
    }

    func testNamesTheCategoriesOfAnApp() throws {
        for row in try lines("categories") { XCTAssertEqual(row[1], Ps5ParamInfo.describeCategory(try XCTUnwrap(Int(row[0])))) }
    }

    func testCreatesTheSameParameterFiles() throws {
        let expected = try lines("presets")
        XCTAssertEqual(expected.map { $0[0] }, SfoPresets.all.map(\.name))
        XCTAssertEqual(expected.map { $0[1] }, SfoPresets.all.map { $0.console == .vita ? "Vita" : $0.console.label })
        XCTAssertEqual(expected.map { $0[2] }, SfoPresets.all.map { PackageDump.hash($0.create().toBytes()) })
    }

    func testFindsWrongValuesOfParameters() throws {
        for row in try lines("checks") {
            let sfo = SfoFile()
            try sfo.set("TITLE_ID", "CUSA00001", maxLength: 12)
            try sfo.set("NUMBER", 1)
            try sfo.set(row[0], row[1])
            XCTAssertEqual(row[2], SfoChecks.check(sfo, row[0]) ?? "null", "\(row[0]) \(row[1])")
        }
        let sfo = SfoFile()
        try sfo.set("VERSION", 1)
        XCTAssertNil(SfoChecks.check(sfo, "VERSION"))
        XCTAssertNil(SfoChecks.check(sfo, "TITLE"))
    }

    func testReadsTheConfigurationOfAPackage() throws {
        for row in try lines("configurations") {
            let actual = try PackageDump.attempt {
                try Ps5PackageTables.parse(row[0]).map { table in
                    "[\(table.title): \(table.columns.joined(separator: ", "))] \(table.rows.map { $0.joined(separator: ", ") }.joined(separator: " / ")) "
                }.joined()
            }
            XCTAssertEqual(row[1], actual, row[0])
        }
        assertThrows(FormatException.self) { try Ps5PackageTables.parse("") }
    }

    /// The text comes as UTF-8 to the parser, whatever its first line says.
    func testIgnoresTheEncodingInTheFirstLine() throws {
        for encoding in ["UTF-16", "Shift_JIS", "nothing", "utf-8"] {
            let first = "<?xml version=\"1.0\"\n encoding=\"\(encoding)\"?>\n"
            let tables = try Ps5PackageTables.parse(first + "<a><config><x>\u{E4}\u{6E2C}</x></config></a>")
            XCTAssertEqual([["config", "x", "\u{E4}\u{6E2C}"]], tables.first?.rows, encoding)
            XCTAssertEqual("The configuration in the package is damaged. Check line 4.", userMessage { try Ps5PackageTables.parse(first + "<a>\n</b>") })
        }
    }

    func testReadsTheParametersOfAnApp() throws {
        for row in try lines("parameters") {
            let actual = try PackageDump.attempt {
                let param = try Ps5ParamInfo.parse(row[0])
                return [
                    param.title, param.titleId, param.contentId, param.conceptId, param.contentVersion, param.masterVersion, param.sdkVersion, param.requiredFirmware,
                    param.drmType, param.deeplinkUri, param.category.map { String($0) } ?? "none", param.categoryText,
                ].joined(separator: ", ")
            }
            XCTAssertEqual(row[1], actual, row[0])
        }
    }

    /// Lines at the start of the text count, so the number fits to what an editor shows.
    func testCountsEmptyLinesAtTheStart() {
        XCTAssertEqual("param.json is damaged. Check line 4.", userMessage { try Ps5ParamInfo.parse("\u{FEFF}\n\r\n{\n\"a\" 5}\n\0") })
        XCTAssertEqual("param.json is damaged. Check line 1.", userMessage { try Ps5ParamInfo.parse("\u{FEFF}\0") })
    }

    func testWritesTheParametersOfAnApp() throws {
        let json = try use(ps5Package()) { try XCTUnwrap($0.param).toJson() }
        XCTAssertEqual(try TestData.sections("values.txt")["json"]?.trimEnd(), json)
    }

    func testDecryptsEntriesWithThePasscode() throws {
        try use(ps5Package()) { package in
            for row in try lines("decrypted") {
                let entry = try XCTUnwrap(package.find(row[0]), row[0])
                XCTAssertEqual(row[2], PackageDump.hash(try package.decrypt(entry, String(repeating: row[1], count: 32))), "\(row[0]) \(row[1])")
            }
            let license = try XCTUnwrap(package.find("license.dat"))
            for count in [0, 1, 31, 33] { XCTAssertNil(try package.decrypt(license, String(repeating: "0", count: count))) }
            XCTAssertNil(try package.decrypt(license, String(repeating: "\u{E4}", count: 32)))
        }
    }

    func testSavesTheInstallationData() throws {
        let target = try temporaryFolder()
        try use(ps5Package()) { package in
            let expected = try lines("supplement")
            XCTAssertEqual(Int(expected[0][1]), try package.extractSupplement(target, Operation()))
            for row in expected.dropFirst() {
                XCTAssertEqual(row[1], PackageDump.hash(try TestData.content(target, row[0])), row[0])
                XCTAssertEqual(row[2], PackageDump.hash(try package.readSupplement(row[0])), row[0])
            }
            XCTAssertNil(try package.readSupplement("common/etc/missing.xml"))
            XCTAssertNil(try package.readSupplement("common/etc/pfsimage.xml", maxSize: 100))
        }
    }

    func testFindsTheSectionsOfAProgramFile() throws {
        let sections = try use(PbpFile.open(MemorySource(TestData.read("EBOOT.PBP")), "EBOOT.PBP")) { $0.sections.map { [$0.name, String($0.offset), String($0.size)] } }
        XCTAssertEqual(try lines("sections"), sections)
    }
}
