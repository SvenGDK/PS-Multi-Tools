import XCTest
@testable import Core

/// The values that a package takes from param.json.
final class PackageParamTests: XCTestCase {
    private let id = "\"contentId\": \"UP9000-PPSA00000_00-PROSPERO00000000\""

    private func read(_ text: String, _ isApplication: Bool = true, _ hasProgram: Bool = true) throws -> PackageParam {
        try PackageParam.read(text.utf8Bytes, isApplication, hasProgram)
    }

    func testMissingValuesAreAddedAndTheRestStaysAsItIs() throws {
        let text = "\u{FEFF}{\r\n  \(id),\r\n  \"x\": \"Größe \\u00e4 😀\"\r\n}"
        let application = try read(text)
        let versions = "\"sdkVersion\": \"0x0200000000000000\",\"requiredSystemSoftwareVersion\": \"0x0200000000000000\","
        XCTAssertEqual(application.data.text(), "\u{FEFF}{\"applicationDrmType\": \"standard\"," + versions + "\r\n  \(id),\r\n  \"x\": \"Größe \\u00e4 😀\"\r\n}")
        XCTAssertEqual(application.contentId, "UP9000-PPSA00000_00-PROSPERO00000000")
        XCTAssertEqual([application.contentVersion, application.masterVersion, application.drmType, application.titleName], ["01.000.000", "01.00", "standard", ""])
        XCTAssertEqual([application.packedContentVersion, application.sdkVersionNumber], [0x0100_0000, 0x0200_0000_0000_0000])
        XCTAssertTrue(application.needsLicense)

        // Only applications with a program need a license, and add-ons have no version of the SDK.
        XCTAssertEqual(try read(text, true, false).drmType, "free")
        let addOn = try read("{ \(id) }", false, false)
        XCTAssertEqual(addOn.data.text(), "{\"requiredSystemSoftwareVersion\": \"0x0200000000000000\", \(id) }")
        XCTAssertFalse(addOn.needsLicense)
        XCTAssertEqual(addOn.sdkVersion, "")
    }

    func testTheKindOfLicenseBecomesTheOneOfTheFullVersion() throws {
        func kind(_ value: String) throws -> String { try read("{ \(id), \"applicationDrmType\" :\n\"\(value)\", \"b\": \"c\" }").drmType }
        XCTAssertEqual(try ["free", "upgradable", "", "a\\\"b", "demo", "demo2"].map(kind), ["standard", "standard", "standard", "standard", "demo", "standard"])
        XCTAssertEqual(try read("{ \(id), \"applicationDrmType\": \"upgradable\" }", true, false).drmType, "upgradable")
    }

    func testVersionsAreReadInAllForms() throws {
        func versions(_ system: String, _ sdk: String) throws -> [String] {
            let param = try read("{ \(id), \"requiredSystemSoftwareVersion\": \"\(system)\", \"sdkVersion\": \"\(sdk)\" }")
            return [param.displaySystemVersion, hex(param.sdkVersionNumber)]
        }
        XCTAssertEqual(try versions("0x0451000000000000", "0x0500000000000033"), ["04.510.000.00000000", "500000000000033"])
        XCTAssertEqual(try versions("0x0", "0x00000"), ["02.000.000.00000000", "200000000000000"])
        XCTAssertEqual(try versions(" 0X9 ", "0xFFFFFFFFFFFFFFFF"), ["00.000.000.00000009", "FFFFFFFFFFFFFFFF"])
        XCTAssertEqual(try versions("0x12345678901234567", "0x10000000000000000"), ["00.000.000.00000000", "0"])
        XCTAssertEqual(try versions("0x+123", "0x+5"), ["00.000.000.00000000", "0"])
        XCTAssertEqual(try versions("", "0x"), ["00.000.000.00000000", "0"])

        let packed = ["99.999.999": 0x9999_9999, "01.0a0.000": 0x0100_0000, " 01 . 200 . 3 ": 0x0120_0003, "001.0000.": 0, "1.2.3": 0x0100_2003]
        for (version, number) in packed { XCTAssertEqual(try read("{ \(id), \"contentVersion\": \"\(version)\" }").packedContentVersion, number, version) }
    }

    func testTheTitleIsTheOneOfTheDefaultLanguageOrTheFirstOne() throws {
        func title(_ languages: String) throws -> String { try read("{ \(id), \"localizedParameters\": \(languages) }").titleName }
        XCTAssertEqual(try title(#"{ "defaultLanguage": "de-DE", "en-US": { "titleName": "US" }, "de-DE": { "titleName": "\u00c4 \ud83d\ude00 \"\/" } }"#), "Ä 😀 \"/")
        XCTAssertEqual(try title(#"{ "defaultLanguage": "xx", "b": 1, "c": { "titleName": "" }, "d": { "titleName": "D" }, "e": { "titleName": "E" } }"#), "D")
        XCTAssertEqual(try title(#"{ "defaultLanguage": 1, "d": { "titleName": "D" }, "en-US": { "titleName": "US" } }"#), "US")
        XCTAssertEqual(try title(#"[ { "titleName": "D" } ]"#), "")
    }

    func testAConsoleOnlyReadsValidJson() {
        let problems = [
            ("{ \(id), }", "Line 1, column 56: There is a comma after the last value."),
            ("{ \(id) // comment\n}", "Line 1, column 55: Unexpected character. A comma may be missing before it."),
            ("{\n  \(id),\n  \"a\": [1, 2,]\n}", "Line 3, column 14: There is a comma after the last value."),
            ("{ \(id), \"a\": 0x10 }", "Line 1, column 62: The number has a wrong format."),
            ("{ \(id)", "Line 1, column 54: The file ends too early. It is damaged or incomplete."),
            ("{ \(id) } x", "Line 1, column 57: There is more text after the last bracket."),
        ]
        for (text, problem) in problems { XCTAssertEqual(userMessage { try read(text) }, "sce_sys/param.json cannot be read. " + problem) }
        for text in ["[]", "{}", "null", "\"text\""] { XCTAssertEqual(userMessage { try read(text) }, "sce_sys/param.json has no values.") }
        XCTAssertEqual(userMessage { try read("{ \(id), \"a\": { \"b\": 1, \"\\u0062\": 2 } }") }, "param.json is damaged.")
    }
}
