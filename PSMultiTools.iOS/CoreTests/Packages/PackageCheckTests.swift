import XCTest
@testable import Core

/// Packages of the PS5 whose damage once ended the check without a report.
final class PackageCheckTests: XCTestCase {
    private static let id = "UP0002-PPSA54321_00-SAMPLEGAME000005"

    private func check(_ data: [UInt8], _ contentId: String = "", withContent: Bool = false) throws -> (report: CheckReport, log: [String]) {
        var log: [String] = []
        let report = try use(Ps5Package.open(MemorySource(data), "ps5.pkg")) { try Ps5PackageCheck.run($0, contentId, withContent, Operation { log.append($0) }) }
        return (report, log)
    }

    /// The row of an entry in the table of the container.
    private func rowOf(_ name: String, _ data: [UInt8]) throws -> Int {
        let package = try Ps5Package.open(MemorySource(data), "ps5.pkg")
        let index = try XCTUnwrap(package.entries.firstIndex { $0.name == name }, name)
        return 0xD0000 + data.u32be(0xD0018) + index * 32
    }

    /// A content ID ends at its first zero byte, so a damaged one is too short. A console does not install such a package.
    func testReportsAContentIdWithAZeroByte() throws {
        for (length, text) in [
            (5, "The content ID UP000 has 5 instead of 36 characters."), (9, "The content ID UP0002-PP has 9 instead of 36 characters."),
            (35, "The content ID UP0002-PPSA54321_00-SAMPLEGAME00000 has 35 instead of 36 characters."), (0, "The package has no content ID."),
        ] {
            for contentId in ["", Self.id] {
                let (report, log) = try check(TestData.change(TestData.read("ps5.pkg"), hex(0xD0040 + length) + "=00"), contentId)
                XCTAssertEqual(.wrong, report.state)
                XCTAssertEqual("A console cannot install this package.", report.summary)
                XCTAssertEqual([text], report.lines.filter { $0.name == "Content ID" }.map(\.text))
                XCTAssertEqual(length == 0 ? "Beispiel   Spiel" : "Beispiel   Spiel, " + Self.id.prefix(length), log[0])
            }
        }
    }

    func testReportsSignsThatNobodyCanSee() throws {
        let (report, log) = try check(TestData.change(TestData.read("ps5.pkg"), "D0044=0107"), Self.id)
        let text = "The package has UP00\u{FFFD}\u{FFFD}-PPSA54321_00-SAMPLEGAME000005 instead of \(Self.id)."
        XCTAssertTrue(report.lines.contains(CheckLine(state: .wrong, name: "Content ID", text: text)))
        XCTAssertFalse(log.contains(where: \.hasControlSigns))
        // The user can also ask for an ID with such a sign.
        let other = CheckLine(state: .wrong, name: "Content ID", text: "The package has \(Self.id) instead of UP\u{FFFD}.")
        XCTAssertTrue(try check(TestData.read("ps5.pkg"), "UP\0").report.lines.contains(other))
    }

    func testReportsAZeroByteInTheParameters() throws {
        var data = try TestData.read("ps5.pkg")
        let place = data.indexOf((Self.id + "\"").utf8Bytes, from: 0xD3AC0)
        XCTAssertGreaterThan(place, 0)
        data.put(place + Self.id.count - 6, "\\u0000".utf8Bytes)
        let (report, _) = try check(data, Self.id)
        XCTAssertEqual(.right, report.state)
        XCTAssertTrue(report.lines.contains(CheckLine(state: .warning, name: "param.json", text: "It has another content ID: UP0002-PPSA54321_00-SAMPLEGAME\u{FFFD}.")))
    }

    func testNamesTheLineOfAMistakeInTheParameters() throws {
        var data = try TestData.read("ps5.pkg")
        data.put(data.indexOf("\"conceptId\"".utf8Bytes, from: 0xD3AC0), "}".utf8Bytes)
        XCTAssertTrue(try check(data).report.lines.contains(CheckLine(state: .wrong, name: "param.json", text: "sce_sys/param.json cannot be read. Check line 4.")))
    }

    func testReportsEntriesOutsideOfTheFile() throws {
        let data = try TestData.read("ps5.pkg")
        for (name, expected) in [
            ("icon0.png", "Damaged: .metas, icon0.png."), ("license.dat", "Damaged: .metas, license.dat."), ("param.json", "Damaged: .metas, param.json."),
            (".digests", "The list of the hashes is damaged."),
        ] {
            for (place, value) in [(16, 0xFFFF_FFF0), (20, 0x7FFF_FFFF)] {
                var damaged = data
                damaged.putI32be(try rowOf(name, data) + place, value)
                let (report, _) = try check(damaged, withContent: true)
                XCTAssertEqual(.wrong, report.state, name)
                XCTAssertTrue(report.lines.contains(CheckLine(state: .wrong, name: "Entries of the container", text: expected)), "\(name) \(place): \(report.lines)")
            }
        }
    }

    /// Two sizes that are too large for a number together must not give a small one, which would fit to the file.
    func testADamagedSizeDoesNotMakeAPackageLookComplete() throws {
        for sizes in ["7FFFFFFFFFFFFFFF7FFFFFFFFFFFFFFF", "FFFFFFFFFFFFFFFF000000000001E000", "0000000000002000FFFFFFFFFFFF0000", "80000000000000008000000000000000"] {
            try use(Ps5Package.open(MemorySource(TestData.change(TestData.read("ps5.pkg"), "D0020=\(sizes)")), "ps5.pkg")) { package in
                XCTAssertFalse(package.isComplete, sizes)
                XCTAssertEqual("A console cannot install this package.", try Ps5PackageCheck.run(package, "", true, Operation()).summary)
                XCTAssertEqual(0, try package.extractSupplement(CountedFolder(), Operation()))
            }
        }
    }
}
