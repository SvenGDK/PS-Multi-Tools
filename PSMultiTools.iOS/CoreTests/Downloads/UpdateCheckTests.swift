import XCTest
@testable import Core

final class UpdateCheckTests: XCTestCase {
    private func find(_ own: String, _ list: String?) throws -> NewVersion? { try UpdateCheck.find(own) { _, _ in list } }

    func testComparesVersionsByTheirNumbers() {
        for (newer, older) in [("17.0.1", "17.0.0"), ("17.10", "17.9.9"), ("18", "17.99"), ("17.0.0.1", "17.0"), (" 17.1 ", "17.0"), ("17.0.0", "16.9.9-test"), ("1.0", "unknown")] {
            XCTAssertTrue(UpdateCheck.isNewer(newer, older), "\(newer) \(older)")
            XCTAssertFalse(UpdateCheck.isNewer(older, newer), "\(older) \(newer)")
        }
        for (a, b) in [("17.1", "17.1.0"), ("17.0.0", "17.0.0"), ("17.1.0", "17.1.0-test")] { XCTAssertFalse(UpdateCheck.isNewer(a, b) || UpdateCheck.isNewer(b, a)) }
        for damaged in ["", "x", "17.x", "17..1", "-17.1", "17.1.2.3.4", "99999999999", "\u{661}\u{668}.0"] { XCTAssertFalse(UpdateCheck.isNewer(damaged, "1.0"), damaged) }
    }

    func testFindsANewerVersionInTheList() {
        let list = """
        { "version": "17.1.0", "notes": " New: iPhone \\n", "packages": { "win-x64": { "url": "https://example.invalid/win.zip" }, "ios": { "url": "https://example.invalid/app.ipa", "sha256": "00" } } }
        """
        XCTAssertEqual(try find("17.0.0", list), NewVersion(name: "17.1.0", notes: "New: iPhone", file: "https://example.invalid/app.ipa"))
        XCTAssertNil(try find("17.1.0", list))
        XCTAssertNil(try find("17.2.0", list))
    }

    func testAVersionWithoutAFileForIosIsNoUpdate() {
        let list = #"{ "version": "17.1.0", "packages": { "android": { "url": "https://example.invalid/app.apk" }, "ios": { "url": "https://example.invalid/app.ipa" } } }"#
        XCTAssertEqual(try find("1.0.0", list)?.file, "https://example.invalid/app.ipa")
        XCTAssertNil(try find("1.0.0", #"{ "version": "17.1.0" }"#))
        XCTAssertNil(try find("1.0.0", list.replacingOccurrences(of: "\"ios\"", with: "\"other\"")))
        XCTAssertNil(try find("1.0.0", list.replacingOccurrences(of: "https://example.invalid/app.ipa", with: "http://example.invalid/app.ipa")))
        XCTAssertNil(try find("1.0.0", list.replacingOccurrences(of: "\"ios\": {", with: "\"ios\": 5, \"x\": {")))
    }

    func testSaysWhatIsWrongWithTheList() {
        XCTAssertEqual(userMessage { try find("17.0.0", nil) }, "The version information is not available.")
        for damaged in ["", "{", "[]", "{}", #"{ "version": "new" }"#, "<html></html>"] { XCTAssertEqual(userMessage { try find("17.0.0", damaged) }, "The version information is damaged.", damaged) }
    }

    func testAsksForTheListOfTheProject() throws {
        var asked: [String] = []
        _ = try UpdateCheck.find("17.0.0") { url, _ in
            asked.append(url)
            return #"{ "version": "1.0" }"#
        }
        XCTAssertEqual(asked, ["https://raw.githubusercontent.com/SvenGDK/PS-Multi-Tools/main/LatestBuild.json"])
    }
}
