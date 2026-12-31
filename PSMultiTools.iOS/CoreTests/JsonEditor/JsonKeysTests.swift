import XCTest
@testable import Core

final class JsonKeysTests: XCTestCase {
    func testKnowsTheSameKeysAsTheDesktopProgram() throws {
        let expected = try Expected.read("json/types.json")
        for (name, type) in [("param", JsonFileType.param), ("manifest", JsonFileType.manifest)] {
            XCTAssertEqual(type.fileName, try expected.at(name).textAt("FileName"))
            let groups = try expected.at(name).at("groups").items
            XCTAssertEqual(type.groups.map(\.name), groups.map { $0.textAt("Name") })
            for (group, own) in zip(groups, type.groups) {
                let keys = try group.at("keys").items
                XCTAssertEqual(own.keys.map(\.path), keys.map { $0.textAt("Path") })
                for (key, mine) in zip(keys, own.keys) {
                    XCTAssertEqual(mine.label, key.textAt("Label"))
                    XCTAssertEqual(mine.type.rawValue.capitalizedFirst, key.textAt("type"))
                    XCTAssertEqual(mine.help, key.textAt("Help"))
                    XCTAssertEqual(mine.choices.map { "\($0.json)=\($0.label)=\($0.text)" }, try key.at("choices").strings)
                    XCTAssertEqual(mine.entryLength, try key.at("EntryLength").int)
                    if let start = key.textAt("start") {
                        XCTAssertEqual(shown(mine.createStart()), shown(try JsonNode.parse(start)), mine.path)
                    } else {
                        XCTAssertNil(mine.problemOf(mine.createStart()))
                    }
                }
            }
            let templates = try expected.at(name).at("templates").items
            XCTAssertEqual(type.templates.count, templates.count)
            let date = Pattern("[0-9]{4}(-[0-9]{2}){2} [0-9]{2}(:[0-9]{2}){2}")
            for (template, mine) in zip(templates, type.templates) {
                XCTAssertEqual(mine.name, template.textAt("Name"))
                XCTAssertEqual(mine.description, template.textAt("Description"))
                XCTAssertTrue(date.replace(mine.createText(), with: "DATE").isExactly(template.textAt("text") ?? ""), mine.name)
            }
        }
    }

    /// .NET writes a plus as \u002B, which is the same text.
    private func shown(_ node: JsonNode) -> String { (node as? JsonValue).map { "\($0.kind) \($0.asText)" } ?? node.toReadableText() }

    func testKnowsTheSameLanguagesAndCountries() throws {
        let expected = try Expected.read("json/regions.json")
        XCTAssertEqual(JsonRegions.languages.map(\.description), try expected.at("languages").strings)
        XCTAssertEqual(JsonRegions.countries.map(\.description), try expected.at("countries").strings)
        XCTAssertEqual(["en-US", "xx-XX", ""].map(JsonRegions.languageName), try expected.at("names").strings)
        XCTAssertEqual(["default", "DE", "XX"].map(JsonRegions.countryName), try expected.at("places").strings)
    }

    func testChecksTheFormsOfValues() throws {
        let expected = try Expected.read("json/rules.json")
        for item in try expected.at("numbers").items { XCTAssertEqual(JsonRules.parseNumber(item.textAt("text")!), item["value"]?.asText.flatMap { Int($0) }, item.written) }
        for item in try expected.at("firmware").items { XCTAssertEqual(JsonRules.toFirmware(item.textAt("text")!), item.textAt("value"), item.written) }
        for item in try expected.at("versions").items { XCTAssertEqual(JsonRules.firmwareText(item.textAt("text")!), item.textAt("value"), item.written) }
        let checks: [(name: String, check: (String) -> String?)] = [
            ("titleId", JsonRules.titleId), ("contentId", JsonRules.contentId), ("serviceId", JsonRules.serviceId), ("version", JsonRules.version),
            ("masterVersion", JsonRules.masterVersion), ("digits", JsonRules.digits), ("firmware", JsonRules.firmware), ("age", JsonRules.age),
        ]
        for item in try expected.at("forms").items {
            let text = try XCTUnwrap(item.textAt("text"))
            for (name, check) in checks { XCTAssertEqual(check(text), item.textAt(name), "\(name) of \(text)") }
        }
        XCTAssertEqual(["standard", "free", "other", ""].map { JsonParamKeys.licenseName($0) }, try expected.at("licenses").strings)
        XCTAssertEqual(JsonParamKeys.licenseName(nil), "")
    }

    func testReadsTheDigitsOfOtherKeyboards() {
        XCTAssertEqual(JsonRules.parseNumber("\u{661}\u{668}"), 18)
        XCTAssertEqual(JsonRules.parseNumber(" -\u{6F5} "), -5)
        XCTAssertNil(JsonRules.age("\u{661}\u{668}"))
        // Signs that stand for a number, but are no digits
        XCTAssertNil(JsonRules.parseNumber("\u{56DB}"))
        XCTAssertNil(JsonRules.parseNumber("\u{BD}"))
    }

    func testChecksDates() throws {
        let key = try XCTUnwrap(JsonFileType.param.key("pubtools.creationDate"))
        for text in ["", "2026-01-31 12:00:00", "2024-02-29 23:59:59", "2000-02-29 00:00:00"] { XCTAssertNil(key.problemOf(text), text) }
        for text in [
            "2026-02-29 12:00:00", "1900-02-29 00:00:00", "2026-13-01 12:00:00", "2026-00-01 12:00:00", "2026-04-31 12:00:00", "2026-01-00 12:00:00",
            "2026-01-31 24:00:00", "2026-01-31 12:60:00", "2026-01-31 12:00:60", "2026-01-31", "2026-1-31 12:00:00", "2026-01-31T12:00:00", "2026-01-31 12:00:00 ",
            "0000-01-01 00:00:00",
        ] {
            XCTAssertEqual(key.problemOf(text), "Use the format 2026-01-31 12:00:00.", text)
        }
        XCTAssertNil(key.problemOf(key.createStart()))
    }

    func testFindsTheSameProblemsAndUnknownValues() throws {
        for item in try Expected.read("json/checks.json").items {
            let root = try JsonFile.parse(XCTUnwrap(item.textAt("text"))).root
            XCTAssertEqual(JsonFileType.param.check(root).map { "\($0.path)|\($0.text)" }, try item.at("param").strings)
            XCTAssertEqual(JsonFileType.param.findUnknown(root).map { $0.joined(separator: "|") }, try item.at("others").strings)
            XCTAssertEqual(JsonFileType.manifest.check(root).map { "\($0.path)|\($0.text)" }, try item.at("manifest").strings)
            XCTAssertEqual(JsonFileType.manifest.findUnknown(root).map { $0.joined(separator: "|") }, try item.at("unknown").strings)
        }
    }
}
