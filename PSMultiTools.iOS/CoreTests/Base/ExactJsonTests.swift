import XCTest
@testable import Core

final class ExactJsonTests: XCTestCase {
    private var values: TestValues!

    override func setUpWithError() throws { values = try TestValues("ps5/reference.txt") }

    func testWritesTheSameTextAsTheDesktopProgram() throws {
        let samples = values.samples("json")
        XCTAssertGreaterThanOrEqual(samples.count, 4)
        for i in samples {
            let value = try ExactJson.parse(values["json.\(i).in"], "test")
            XCTAssertEqual(ExactJson.write(value), values["json.\(i).compact"])
            XCTAssertEqual(ExactJson.write(value, indent: "  "), values["json.\(i).spaces"])
            XCTAssertEqual(ExactJson.write(value, indent: "\t", newLine: "\r\n"), values["json.\(i).tabs"])
        }
    }

    func testEscapesTheSameCharactersAsTheDesktopProgram() throws {
        var expected = Set<UInt32>()
        for range in values["json.escaped"].components(separatedBy: ",") {
            expected.formUnion(try XCTUnwrap(UInt32(range.substringBefore("-"), radix: 16))...XCTUnwrap(UInt32(range.substringAfter("-"), radix: 16)))
        }
        var newer = 0
        for code in UInt32(0)...0xFFFF {
            guard let sign = Unicode.Scalar(code) else { continue }
            let isEscaped = ExactJson.write(.text(String(sign))).unicodeScalars.count != 3
            if isEscaped == expected.contains(code) { continue }
            // The two systems know different versions of Unicode, so only one of them may know the character.
            XCTAssertTrue((sign.properties.generalCategory == .unassigned) == isEscaped, String(code, radix: 16))
            newer += 1
        }
        XCTAssertLessThan(newer, 300, "\(newer) characters differ")
        XCTAssertEqual(ExactJson.write(.text("\u{1F600}")), "\"\\uD83D\\uDE00\"")
    }

    func testKeepsNumbersAndTheOrderOfNames() throws {
        let text = #"{"z":1.50,"a":-0,"big":123456789012345678901234567890,"e":1E+2,"text":"1.50","n":null}"#
        let root = try ExactJson.parse(text, "test")
        XCTAssertEqual(root.object?.names, ["z", "a", "big", "e", "text", "n"])
        XCTAssertEqual(root["n"], .null)
        XCTAssertEqual(root.written, text)
    }

    func testNamesTheLineOfAnError() throws {
        let damaged: [(String, Int)] = [
            ("", 1), ("{", 1), ("{\n\"a\": \n", 3), ("{\"a\":1}}", 1), ("{\"a\":1\n,\n\"a\":2}", 3), ("[1,\n2,\nx]", 3), ("[01]", 1), ("[1.]", 1), ("[+1]", 1), ("[NaN]", 1), ("\"\\x\"", 1),
            ("\"\\u12g4\"", 1), ("\"\\u12", 1), ("\"a\nb\"", 1), ("{a:1}", 1), ("{\"a\" 1}", 1), ("[1 2]", 1), ("[,]", 1), ("{\"a\":1}\n/* open", 2), ("tru", 1), ("[1]\u{0}x", 1), ("'a'", 1), ("/", 1),
        ]
        for (text, line) in damaged { XCTAssertEqual(userMessage { try ExactJson.parse(text, "a.json") }, "The data in a.json cannot be read. Check line \(line).", text) }
        XCTAssertEqual(ExactJson.write(try ExactJson.parse("// note\n[ [1 /* one */, ], ] // end", "test")), "[[1]]")
    }

    func testRefusesAVeryDeepText() throws {
        func nested(_ open: String, _ close: String, _ count: Int) -> String { String(repeating: open, count: count) + String(repeating: close, count: count) }
        _ = try ExactJson.parse(nested("[", "]", 64), "test")
        for text in [nested("[", "]", 65), nested("[", "", 1_000_000), nested("{\"a\":", "", 100_000)] { userMessage { try ExactJson.parse(text, "test") } }
    }

    func testReadsJsonExactlyAsTheStandardHasIt() throws {
        func read(_ text: String) throws -> Json {
            var parser = JsonParser(text, isStrict: true, allowsExtras: false)
            return try parser.read()
        }
        XCTAssertEqual(try read(" {\"a\": [1, {}, []], \"b\": null}\n").written, "{\"a\":[1,{},[]],\"b\":null}")
        for text in ["{\"a\":1,}", "[1,]", "[1, 2 ,\n]", "{} // note", "/* a */ []", "[,]", "{,}", "{\"a\":1,,\"b\":2}", "nul"] { assertThrows(JsonException.self) { try read(text) } }
    }

    func testReadsJsonOfServers() throws {
        let value = try JsonText.parse("\u{FEFF}{ rc: 0x80990015, 'a': 1, \"n\": null, \"b\": TRUE, \"l\": [1, 2,], // note\n \"o\": { \"x\": \"0x10\" }, \"d\": 1.5e3, \"big\": 1e30 }\u{0}\n")
        XCTAssertEqual(value["rc"]?.asInt, 0x8099_0015)
        XCTAssertEqual(value["o"]?["x"]?.asInt, 16)
        XCTAssertEqual(value["d"]?.asInt, 1500)
        XCTAssertEqual(value["big"]?.asInt, .max)
        XCTAssertEqual(value["b"]?.asBool, true)
        XCTAssertNil(value["n"]?.asText)
        XCTAssertEqual(value.object?.list("l").map(\.asInt), [1, 2])
        XCTAssertNil(JsonText.objectOf("[1]"))
        XCTAssertNil(JsonText.objectOf("{"))
        XCTAssertEqual(JsonText.quote("a\"b\\c\n"), #""a\"b\\c\n""#)
        for damaged in ["", "{", "[1", "{\"a\"}", "\"a", "1 2"] { assertThrows(JsonException.self) { try JsonText.parse(damaged) } }
    }
}
