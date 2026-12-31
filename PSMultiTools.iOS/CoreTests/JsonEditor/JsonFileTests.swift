import XCTest
@testable import Core

final class JsonFileTests: XCTestCase {
    private let sample = "{\r\n  \"a\": [1, {\"b\": -2.5e3}],\r\n  \"ü\": \"x\\n\\u00e9\",\r\n  \"c\": true\r\n}\r\n"

    /// The desktop program shows the English texts of .NET for these errors. Here they are plain texts that can be translated.
    private func messageFor(_ text: String) -> String {
        func has(_ part: String) -> Bool { text.contains(part) }
        if (has("instead reached end of data") && !has("string")) && !has("digit") || has("Expected depth to be zero") { return JsonReader.tooShort }
        if has("Expected end of string") { return JsonReader.noQuote }
        if has("start of a property name") { return JsonReader.noName }
        if has("after a property name") { return JsonReader.noColon }
        if has("invalid start of a value") || has("invalid JSON literal") { return JsonReader.noValue }
        if has("hex digit following") || has("escapable character") { return JsonReader.backslash }
        if has("is invalid within a JSON string") { return JsonReader.controlSign }
        if has("number") || has("digit") || has("leading zero") { return JsonReader.noNumber }
        if has("without a matching open") { return JsonReader.wrongBracket }
        if has("after a single JSON value") { return JsonReader.behindEnd }
        if has("maximum configured depth") { return JsonReader.tooDeep }
        return text
    }

    /// What is different, nil when the text has the expected result.
    private func compare(_ text: String, _ expected: [Int], _ messages: [String]) -> String? {
        let result = JsonFile.tryParse(text)
        let shown = "<" + String(text.replacingOccurrences(of: "\r", with: "\\r").replacingOccurrences(of: "\n", with: "\\n").prefix(90)) + ">"
        switch expected[0] {
        case 1, 2:
            guard let file = result.file else { return "\(shown) is refused: \(result.problem?.description ?? "")" }
            return file.hasExtras == (expected[0] == 2) ? nil : "\(shown): hasExtras is \(file.hasExtras)"
        case 0:
            let wanted = JsonProblem(message: messageFor(messages[expected[3]]), line: expected[1], column: expected[2])
            guard let problem = result.problem else { return "\(shown) is read" }
            return problem == wanted ? nil : "\(shown): \(problem), expected: \(wanted)"
        default: return result.problem == nil ? "\(shown) is read" : nil
        }
    }

    func testFindsTheSameErrorsAtTheSamePlaces() throws {
        let expected = try Expected.read("json/errors.json")
        let messages = try expected.at("messages").strings
        var differences: [String] = []
        for entry in try expected.at("single").items {
            if let difference = compare(entry.items[0].string, entry.items.dropFirst().map(\.int), messages) { differences.append(difference) }
        }
        var cuts = try expected.at("cuts").items.makeIterator()
        let units = Array(sample.utf16)
        for i in units.indices {
            func text(_ insert: String, skip: Int = 0) -> String { String(decoding: units[0..<i] + Array(insert.utf16) + units[(i + skip)...], as: UTF16.self) }
            for changed in [String(decoding: units[0..<i], as: UTF16.self), text("", skip: 1), text("x"), text(","), text("\""), text("}")] {
                if let difference = compare(changed, try XCTUnwrap(cuts.next()).items.map(\.int), messages) { differences.append(difference) }
            }
        }
        XCTAssertNil(cuts.next())
        // The desktop program stops at comments, although it can read them, and does not know the place of a half character.
        let better = ["{\"\\ud83d\":1}", "{\"\\ude00\\ud83d\":1}", "{}/* c", "/*", "//", "{/"]
        XCTAssertEqual(differences.filter { line in !better.contains { line.hasPrefix("<\($0)>") } }, [])
        XCTAssertEqual(differences.count, better.count)
    }

    func testChangesOnlyWhatWasEdited() throws {
        let texts = try Expected.read("json/texts.json")
        let cases = try Expected.read("json/edits.json").items
        XCTAssertFalse(cases.isEmpty)
        for item in cases {
            let name = try XCTUnwrap(item.textAt("name"))
            let script = try item.at("script").strings
            let file = try JsonFile.parse(XCTUnwrap(texts.textAt(name)))
            var error: String?
            do {
                for step in script.chunked(2) { try edit(file.root, step[0].components(separatedBy: "|"), step[1]) }
            } catch let problem as UserException {
                error = problem.message
            }
            XCTAssertEqual(error, item.textAt("error"), "\(name) \(script)")
            // The desktop program writes { } and [ ] without the blank.
            let text = file.toText().replacingOccurrences(of: "[ ]", with: "[]").replacingOccurrences(of: "{ }", with: "{}")
            if error == nil { XCTAssertTrue(text.isExactly(item.textAt("text") ?? ""), "\(name) \(script):\n\(text)\nexpected:\n\(item.textAt("text") ?? "")") }
        }
    }

    private func edit(_ root: JsonGroup, _ path: [String], _ value: String) throws {
        let rest = String(value.dropFirst())
        switch value.first {
        case "-": root.take(path)
        case "+": (root.find(path) as? JsonList)?.items.append(try JsonNode.parse(rest))
        case "*": (root.find(path) as? JsonList)?.items.remove(at: try XCTUnwrap(Int(rest)))
        case "\"": try root.put(path, JsonValue.of(JsonNode.parse(value).asText))
        default: try root.put(path, JsonNode.parse(value))
        }
    }

    func testKeepsAnUnchangedFileByteForByte() throws {
        let texts = try Expected.read("json/texts.json")
        for name in ["real", "sorted", "compact", "padded", "one", "two", "single", "spaced", "wide"] {
            let data = try XCTUnwrap(texts.textAt(name)).utf8Bytes
            XCTAssertEqual(try JsonFile.read(data, "param.json").toBytes(), data, name)
        }
    }

    func testLeavesCommentsOutEverywhere() throws {
        let file = try JsonFile.parse("{\n  /* a */ \"a\": /* b */ 1, // c\n  \"b\": 2,\n}")
        XCTAssertTrue(file.hasExtras)
        try file.root.put(["c"], JsonValue.of(3))
        XCTAssertEqual(file.toText(), "{\n  \"a\": 1,\n  \"b\": 2,\n  \"c\": 3\n}")
        XCTAssertFalse(try JsonFile.parse(file.toText()).hasExtras)
    }

    func testNamesTheRealErrorWhenAFileHasCommentsToo() {
        XCTAssertEqual(JsonFile.tryParse("// names\n{\n  \"a\": 1\n  \"b\": 2\n}").problem, JsonProblem(message: JsonReader.noComma, line: 4, column: 3))
        XCTAssertEqual(JsonFile.tryParse("{}/* c").problem?.description, "Line 1, column 7: " + JsonReader.tooShort)
        XCTAssertEqual(JsonFile.tryParse("{\n \"\\ud83d\": 1}").problem, JsonProblem(message: "The name of a key contains an incomplete character.", line: 2, column: 2))
    }

    func testReadsTheEncodingsOfOtherEditors() throws {
        for item in try Expected.read("json/decode.json").items {
            let data = try XCTUnwrap(parseHex(XCTUnwrap(item.textAt("data"))))
            func message(_ work: () throws -> Void) throws -> String? {
                do {
                    try work()
                } catch let error as UserException {
                    return error.message
                }
                return nil
            }
            var text: String?
            let error = try message { text = try JsonFile.decode(data, "param.json") }
            XCTAssertEqual(text, item.textAt("text"))
            XCTAssertEqual(error, item.textAt("error"))
            XCTAssertEqual(try message { _ = try JsonFile.read(data, "param.json") }, item.textAt("readError"))
        }
    }

    func testRefusesFilesThatAreTooLarge() {
        XCTAssertEqual(userMessage { try JsonFile.read([UInt8](repeating: 32, count: 8 << 20 + 1), "big.json") }, "big.json is too large for this file type.")
    }

    func testNeverFailsWithASystemError() throws {
        var random = JavaRandom(5)
        let signs = Array("{}[]\",:\\/*u01.-+eE tfn\n\u{1F600}ü\0".utf16)
        for _ in 0..<20_000 {
            var text = Array(sample.utf16)
            for _ in 0..<1 + random.nextInt(4) {
                let place = random.nextInt(text.count)
                if random.next(1) != 0 { text.insert(signs[random.nextInt(signs.count)], at: place) } else { text[place] = signs[random.nextInt(signs.count)] }
            }
            if let file = JsonFile.tryParse(String(decoding: text, as: UTF16.self)).file { XCTAssertNoThrow(try JsonFile.parse(file.toText())) }
        }
    }

    /// The reader itself gets texts with half characters only from other callers.
    func testRefusesHalfCharacters() {
        for units: [UInt16] in [[34, 0xD83D, 34], [34, 0xDE00, 34], [34, 0xDE00, 0xD83D, 34], [34, 0xD83D], [34, 0xD83D, 0xD83D, 0xDE00, 34]] {
            let reader = JsonReader(signs: units, tolerance: .none)
            XCTAssertThrowsError(try reader.next()) { XCTAssertEqual(($0 as? JsonException)?.problem.message, JsonReader.notValid) }
        }
        XCTAssertNoThrow(try JsonReader(signs: [34, 0xD83D, 0xDE00, 34], tolerance: .none).next())
    }

    func testReadsAndChangesValuesByTheirPath() throws {
        let root = try JsonFile.parse(#"{"a":{"b":"x","n":5,"f":1.5,"z":null},"list":[1],"on":true}"#).root
        XCTAssertEqual(root.text("a", "b"), "x")
        XCTAssertEqual(root.text("a", "n"), "5")
        XCTAssertEqual(root.text("on"), "true")
        XCTAssertEqual(root.text("list"), "")
        XCTAssertEqual(root.text("a", "z"), "")
        XCTAssertEqual(root.number("a", "n"), 5)
        XCTAssertNil(root.number("a", "f"))
        XCTAssertNil(root.number("a", "b"))
        XCTAssertTrue(root.has("a", "z"))
        XCTAssertFalse(root.has("a", "b", "c"))
        XCTAssertNil(root.find("a", "x"))
        XCTAssertFalse(root.take(["a", "x"]))
        XCTAssertEqual(userMessage { try root.put(["list", "x"], JsonValue.of(1)) }, "\"list\" holds a single value in this file. Remove it first.")
        for name in ["b", "n", "f", "z"] { XCTAssertTrue(root.take(["a", name])) }
        XCTAssertFalse(root.has("a"))
    }

    func testShowsAValueOnSeveralLines() throws {
        XCTAssertEqual(try JsonNode.parse(#"{"a":[1,{}],"b":"ü"}"#).toReadableText(), "{\n  \"a\": [\n    1,\n    {}\n  ],\n  \"b\": \"ü\"\n}")
        XCTAssertEqual(try JsonNode.parse(" [ ] ").toReadableText(), "[]")
        XCTAssertEqual(try JsonNode.parse("5").toReadableText(), "5")
        XCTAssertEqual(userMessage { try JsonNode.parse("abc") }, "The text is not valid JSON. Line 1, column 1: " + JsonReader.noValue)
    }

    // What texts of Swift do in another way

    func testTellsNamesApartThatOnlyLookTheSame() throws {
        let text = "{\"\u{E9}\":1,\"e\u{301}\":2,\"\u{212B}\":\"\u{C5}\"}"
        let file = try JsonFile.parse(text)
        XCTAssertEqual(file.root.size, 3)
        XCTAssertTrue(file.toText().isExactly(text))
        XCTAssertEqual(file.root.number("\u{E9}"), 1)
        XCTAssertEqual(file.root.number("e\u{301}"), 2)
        XCTAssertTrue(file.root.remove("e\u{301}"))
        XCTAssertTrue(file.toText().isExactly("{\"\u{E9}\":1,\"\u{212B}\":\"\u{C5}\"}"))
        // One group can still not have a name twice, also when it is written in another way.
        XCTAssertEqual(JsonFile.tryParse("{\"\u{E9}\":1,\"\\u00e9\":2}").problem, JsonProblem(message: "The key \"\u{E9}\" is used twice.", line: 1, column: 8))
    }

    func testCountsPlacesInUtf16Units() {
        // The emoji takes two units, and the line end of Windows is one sign for Swift.
        XCTAssertEqual(JsonFile.tryParse("{\r\n\"\u{1F600}\": x}").problem, JsonProblem(message: JsonReader.noValue, line: 2, column: 7))
    }

    func testKeepsHowValuesAreWritten() throws {
        let text = "{\n\t\"n\" : [-0, 1.50e+3, 12345678901234567890, 0.1000],\n\t\"t\" : \"\\u00E9\\/\\ud83d\",\n\t\"o\" : { \"x\" : 1 }\n}"
        let file = try JsonFile.parse(text)
        XCTAssertEqual(file.toText(), text)
        XCTAssertEqual(file.root.text("t"), "\\u00E9\\/\\ud83d")
        XCTAssertNil(file.root.number("n"))
        try file.root.put(["o", "y"], JsonValue.of("\u{7}\u{7F}\"\\\u{1F600}"))
        XCTAssertTrue(file.toText().contains("{ \"x\" : 1, \"y\" : \"\\u0007\\u007f\\\"\\\\\u{1F600}\" }"), file.toText())
    }
}
