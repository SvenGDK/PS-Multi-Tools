import XCTest
@testable import Core

final class DownloadCatalogTests: XCTestCase {
    private var catalog: DownloadCatalog!
    private var guides: GuideCatalog!
    private var languages: [Json] = []

    override func setUpWithError() throws {
        catalog = try DownloadCatalog(downloads: Expected.text("downloads/downloads.json"))
        guides = try GuideCatalog(guides: Expected.text("downloads/guides.json"))
        languages = try Expected.read("downloads/catalog.json").items
    }

    override func tearDown() { Texts.use(.english, [:]) }

    private func use(_ expected: Json) throws {
        let texts = try XCTUnwrap(expected.at("texts").object)
        Texts.use(try XCTUnwrap(Language.find(expected.at("language").string)), Dictionary(uniqueKeysWithValues: texts.map { ($0.name, $0.value.strings) }))
    }

    private func consoleOf(_ entry: Json) throws -> ConsoleId {
        let name = try entry.at("console").string
        return try XCTUnwrap(ConsoleId.allCases.first { "\($0)".equalsIgnoreCase(name) })
    }

    func testFindsTheSameEntriesAsTheDesktopProgram() throws {
        let places = Dictionary(uniqueKeysWithValues: catalog.entries.enumerated().map { ($0.element, String($0.offset)) })
        func placesOf(_ entries: [DownloadEntry]) -> [String] { entries.map { places[$0]! } }
        var different: [String] = []
        for expected in languages {
            try use(expected)
            for console in try expected.at("consoles").items {
                let id = try consoleOf(console)
                XCTAssertEqual(["\(t("All")) (\(catalog.of(id).count))"] + catalog.categoriesOf(id).map(\.label), try console.at("filters").strings)
                for step in try console.at("found").items {
                    let text = try step.at("search").string
                    let all = placesOf(catalog.find(id, text: text))
                    if try all != step.at("all").strings { different.append("\(Texts.current) \(id) \"\(text)\": \(try step.at("all").strings) is \(all)") }
                    let filter = try step.at("filter").string
                    let filtered = placesOf(catalog.find(id, category: filter == "All" ? nil : filter, text: text))
                    if try filtered != step.at("filtered").strings { different.append("\(Texts.current) \(id) \(filter) \"\(text)\": \(try step.at("filtered").strings) is \(filtered)") }
                }
            }
            for step in try expected.at("everywhere").items {
                let found = placesOf(SearchWords.find(try step.at("search").string, catalog.search))
                if try found != step.at("found").strings { different.append("\(Texts.current) \"\(try step.at("search").string)\": \(try step.at("found").strings) is \(found)") }
            }
        }
        XCTAssertEqual(different.joined(separator: "\n"), "")
    }

    func testShowsTheSameGuidesAndSources() throws {
        for expected in languages where expected["sources"]?.isNull == false {
            try use(expected)
            XCTAssertEqual(catalog.entries.map(\.source), try expected.at("sources").strings)
            for console in try expected.at("consoles").items {
                let id = try consoleOf(console)
                XCTAssertEqual(guides.of(id, nil), try sectionsOf(console.at("guides")))
                XCTAssertEqual(guides.of(id, "https://example.invalid/files/"), try sectionsOf(console.at("guidesWithServer")))
            }
        }
    }

    private func sectionsOf(_ expected: Json) throws -> [GuideSection] {
        try expected.items.map { section in
            GuideSection(name: try section.at("Name").string, items: try section.at("items").items.map { item in
                let values = item.items.map(\.asText)
                return GuideItem(title: try XCTUnwrap(values[0]), text: try XCTUnwrap(values[1]), url: values[2], value: values[3])
            })
        }
    }

    func testReadsTheAddressOfTheOwnServer() throws {
        XCTAssertNil(catalog.mirrorAddress)
        XCTAssertEqual(try DownloadCatalog(downloads: "[]", mirror: " https://example.invalid/files//\r\n").mirrorAddress, "https://example.invalid/files")
        XCTAssertNil(try DownloadCatalog(downloads: "[]", mirror: "\n").mirrorAddress)
        XCTAssertNil(try DownloadCatalog(downloads: "[]", mirror: "no address").mirrorAddress)
        XCTAssertEqual(try DownloadCatalog(downloads: "[]", mirror: "https://example.invalid/files").mirrorOr(" "), "https://example.invalid/files")
        XCTAssertEqual(catalog.mirrorOr("http://192.168.1.2:8000"), "http://192.168.1.2:8000")
        XCTAssertEqual(DownloadCatalog.expandMirror("mirror:/a/b", "https://example.invalid/"), "https://example.invalid/a/b")
        XCTAssertNil(DownloadCatalog.expandMirror("mirror:/a/b", nil))
        XCTAssertEqual(DownloadCatalog.expandMirror("1.1.1.1", nil), "1.1.1.1")
        XCTAssertNil(DownloadCatalog.expandMirror(nil, "https://example.invalid/"))
    }

    func testRefusesADamagedList() throws {
        for text in [
            "", "{", "{}", "[1]", #"[{"console":"PS5"}]"#, #"[{"console":"PS6","category":"a","title":"b","url":"c"}]"#, #"[{"console":"PS5","category":"a","title":null,"url":"c"}]"#,
        ] { assertThrows(IOException.self) { try DownloadCatalog(downloads: text) } }
        assertThrows(IOException.self) { try GuideCatalog(guides: #"[{"console":"PS5","title":"a"}]"#) }
        let entries = try DownloadCatalog(downloads: #"[{"console":"vita","category":"Tools","title":"a","url":"b c"}]"#).entries
        XCTAssertEqual(entries.count, 1)
        XCTAssertEqual(entries[0].console, .vita)
        XCTAssertEqual(entries[0].source, "")
        XCTAssertEqual(entries[0].size, 0)
        XCTAssertNil(entries[0].note)
        XCTAssertTrue(DownloadCatalog.current.entries.isEmpty && GuideCatalog.current.entries.isEmpty)
    }
}
