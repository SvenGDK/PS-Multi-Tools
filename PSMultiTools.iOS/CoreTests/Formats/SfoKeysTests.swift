import XCTest
@testable import Core

/// The results come from the desktop program.
final class SfoKeysTests: XCTestCase {
    func testReadsTheFirmwareOfAFile() throws {
        let expected = [
            "04.8000": "4.80", "01.8000": "1.80", "6.60": "6.60", "1.005": "1.01", "1.004999": "1.00", "0.001": "0.00", "0": "", "00.0000": "",
            "abc": "", "1.2.3": "", ".5": "0.50",
            "5.": "5.00", ".": "", "9.995": "10.00", "12345678901234567890.125": "12345678901234567890.13", "1e5": "", "-1.00": "", " 1.00": "", "4": "4.00",
            "99999999999999999999999999.999": "100000000000000000000000000.00", "999999999999999999999999999999.99": "",
        ]
        for (text, firmware) in expected {
            let sfo = SfoFile()
            try sfo.set("PS3_SYSTEM_VER", text, maxLength: 64)
            XCTAssertEqual(SfoKeys.firmware(sfo), firmware, text)
        }
        let sfo = SfoFile()
        XCTAssertEqual(SfoKeys.firmware(sfo), "")
        try sfo.set("PSP2_DISP_VER", "03.600")
        try sfo.set("PSP2_SYSTEM_VER", 0)
        XCTAssertEqual(SfoKeys.firmware(sfo), "3.60")
        try sfo.set("PSP2_SYSTEM_VER", 0x0365_0000)
        XCTAssertEqual(SfoKeys.firmware(sfo), "3.65")
        try sfo.set("SYSTEM_VER", 0)
        XCTAssertEqual(SfoKeys.firmware(sfo), "Any")
    }

    func testReadsAndWritesVersions() {
        let expected: [(text: String, value: Int?)] = [
            ("5.05", 0x0505_0000), ("05.05", 0x0505_0000), ("05050000", 0x0505_0000), ("0x05050000", 0x0505_0000), ("0X9508000", 0x0950_8000),
            (" 9.50 ", 0x0950_0000), ("9.5", nil), ("105.05", nil), ("", nil), ("0x", nil), ("123456789", nil), ("g", nil), ("5,05", nil), ("1", 1),
            ("ffffffff", 0xFFFF_FFFF), ("10.01", 0x1001_0000), ("1.0a", 0x010A_0000), ("\u{665}.\u{660}\u{665}", nil),
        ]
        for (text, value) in expected { XCTAssertEqual(SfoKeys.parseVersion(text), value, text) }
        let versions = [0, 0x0505_0000, 0x0950_8000, 0x1001_0000, 1, 0xFFFF_FFFF, 0x0A0B_0000]
        XCTAssertEqual(versions.map(SfoKeys.versionText), ["Any", "5.05", "9.50", "10.01", "0.00", "FF.FF", "A.0B"])
    }

    func testKnowsTheLanguagesOfTitles() {
        let expected = [
            "TITLE_00": "Japanese", "TITLE_04": "German", "TITLE_4": "German", "TITLE_30": "Ukrainian", "STITLE_01": "English (US)",
            "TITLE_31": nil, "TITLE_": nil, "TITLE_004": nil, "TITLE": nil,
            "TITLE_1a": nil, "XTITLE_01": nil, "TITLE_+1": nil,
        ]
        for (key, language) in expected { XCTAssertEqual(SfoKeys.languageOf(key), language, key) }
        XCTAssertEqual(SfoKeys.titleLanguages(.psp).map(\.value), (0...11).map { "TITLE_\($0)" })
        XCTAssertEqual(SfoKeys.titleLanguages(.vita, prefix: "STITLE").map(\.value), (0...30).map { "STITLE_" + String($0).padStart(2, "0") })
        XCTAssertEqual(SfoKeys.find("TITLE_04", nil)?.label, "Title, German")
        XCTAssertEqual(SfoKeys.find("STITLE_04", .vita)?.maxLength, 52)
    }

    func testDescribesSwitchesAndCategories() {
        let flags = SfoKeys.flagsOf("RESOLUTION", .ps3, "")
        XCTAssertEqual(SfoKeys.describeFlags(0, flags), "None")
        XCTAssertEqual(SfoKeys.describeFlags(0x4D, flags), "1080p, 720p, 480p, 0x40")
        XCTAssertEqual(SfoKeys.describeFlags(0x202, SfoKeys.flagsOf("SOUND_FORMAT", .ps3, "")), "DTS")
        XCTAssertEqual(["TR", "SD", "GD", "HG"].map { SfoKeys.flagsOf("ATTRIBUTE", .ps3, $0).count }, [1, 1, 5, 22])
        XCTAssertTrue(SfoKeys.flagsOf("ATTRIBUTE", nil, "").isEmpty)
        XCTAssertEqual(["MS", "EG", "gd", "??", ""].map { SfoKeys.categoryName($0, .psp) }, ["Save data", "PSP game for the internal storage", "gd", "??", ""])
        XCTAssertEqual(["MS", "gd", "??"].map { SfoKeys.categoryName($0, nil) }, ["PSP save data", "Game or app", "??"])
    }

    func testRefusesValuesThatDoNotFit() throws {
        let sfo = SfoFile()
        try sfo.set("TITLE_ID", "CUSA00001", maxLength: 12)
        XCTAssertEqual(
            userMessage { try sfo.set("TITLE_ID", "CUSA00001234") },
            "TITLE_ID is too long: 12 bytes, but the field holds only 11. Letters outside of A to Z need more than one byte."
        )
        XCTAssertEqual(userMessage { try sfo.set("ATTRIBUTE", 1 << 32) }, "ATTRIBUTE: 4294967296 is not a 32-bit number.")
        XCTAssertEqual(userMessage { try sfo.set("A B", 1) }, "\"A B\" is not a valid parameter name. Use capital letters, digits and _.")
        XCTAssertEqual(userMessage { try sfo.set("", 1) }, "\"\" is not a valid parameter name. Use capital letters, digits and _.")
        try sfo.set("ATTRIBUTE", -1)
        XCTAssertEqual(sfo.number("ATTRIBUTE"), 0xFFFF_FFFF)
        XCTAssertEqual(userMessage { try sfo.rename("ATTRIBUTE", "TITLE_ID") }, "TITLE_ID already exists.")
        try sfo.rename("ATTRIBUTE", "ZZ")
        try sfo.rename("MISSING", "?")
        XCTAssertEqual(sfo.entries.map(\.key), ["TITLE_ID", "ZZ"])
        XCTAssertTrue(sfo.remove("ZZ"))
        XCTAssertFalse(sfo.remove("ZZ"))
    }

    func testAnswersDamagedFilesWithAnError() throws {
        for preset in SfoPresets.all {
            FormatSamples.checkDamaged(preset.create().toBytes(), 1000) { data in
                let form = SfoForm()
                let sfo = try SfoFile.parse(data)
                form.open(sfo)
                _ = SfoKeys.firmware(sfo)
                for entry in sfo.entries { _ = SfoKeys.describe(entry, sfo) }
                XCTAssertEqual(try SfoFile.parse(sfo.toBytes()).entries.count, sfo.entries.count)
            }
        }
        XCTAssertNil(SfoFile.tryParse([]))
        XCTAssertEqual(userMessage { try SfoFile.load(FormatSamples.File("a.sfo", bytes(4 << 20 + 1))) }, "a.sfo is too large for a PARAM.SFO file.")
    }
}
