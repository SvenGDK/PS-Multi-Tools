import XCTest
@testable import Core

/// Compares the names of backups with those of the desktop program.
final class NamesTests: XCTestCase {
    private var expected: Json = .null

    override func setUpWithError() throws { expected = try Expected.read("files/names.json") }

    func testCleansTitlesAndKnowsRegions() throws {
        for title in try expected.at("titles").items { XCTAssertEqual(title.strings[1], BackupInfo.cleanTitle(title.strings[0])) }
        for region in try expected.at("regions").items.map(\.strings) { XCTAssertEqual(region[2], BackupInfo.regionOf(region[0], contentId: region[1]), "\(region)") }
    }

    func testChecksPatternsAndTranslatesTheWordsOfVersion16() throws {
        for check in try expected.at("checks").items {
            let pattern = try check.at("pattern").string
            XCTAssertEqual(try check.at("modern").string, NamePattern.modern(pattern))
            XCTAssertEqual(try check.at("error").asText, NamePattern.check(pattern, hasTable: true), pattern)
        }
        for check in try expected.at("checksWithout").items {
            XCTAssertEqual(try check.at("error").asText, NamePattern.check(try check.at("pattern").string, hasTable: false))
        }
        XCTAssertEqual(try expected.at("fields").items.map(\.strings), NamePattern.fields.map { [$0.name, $0.description] })
        XCTAssertEqual(try expected.at("presets").items.map(\.strings), NamePattern.presets.map { [$0.name, $0.pattern] })
        XCTAssertEqual(["{Redump}"], NamePattern.presets.filter(\.needsTable).map(\.pattern))
        XCTAssertEqual("{Title} [{Id}]", NamePattern.default.pattern)
    }

    func testFieldsComeAndGo() {
        func field(_ name: String) -> PatternField { NamePattern.fields.first { $0.name == name }! }
        func assertAdded(_ text: String, _ position: Int, _ added: (text: String, position: Int), line: UInt = #line) {
            XCTAssertEqual(text, added.text, line: line)
            XCTAssertEqual(position, added.position, line: line)
        }
        assertAdded("{Title} [{Id}] {Region}", 23, NamePattern.add("{Title} [{Id}]", field("Region")))
        assertAdded("[{Id} {Region}]", 14, NamePattern.add("[{Id}]", field("Region"), start: 5))
        assertAdded("[{Region}] {Title}", 9, NamePattern.add("[xy] {Title}", field("Region"), start: 1, end: 3))
        assertAdded("{Title}", 7, NamePattern.add("", field("Title")))
        // Positions count units of UTF-16, also behind an emoji.
        assertAdded("\u{1F3AE} {Title}", 10, NamePattern.add("\u{1F3AE}", field("Title")))
        let removals = [
            ("{Title} [{Id}]", "Id", "{Title}"),
            ("{Title} [{Id}]", "Title", "[{Id}]"),
            ("{Id}-[{Title}]", "Id", "[{Title}]"),
            ("{Id}-[{Title}]", "Title", "{Id}"),
            ("{Title} ({Region}) [{Id}]", "Region", "{Title} [{Id}]"),
            ("{Title} - {Region} - {Id}", "Region", "{Title} - {Id}"),
            ("{Title} {Region}[{Id}]", "Region", "{Title} [{Id}]"),
            ("{Title} [{Id}] [{Type}] [v{Version}]", "Version", "{Title} [{Id}] [{Type}]"),
            ("{Title} {Title}", "Title", ""),
            ("{Title}", "Id", "{Title}"),
        ]
        for (pattern, name, expected) in removals { XCTAssertEqual(expected, NamePattern.remove(pattern, field(name)), "\(pattern) without \(name)") }
    }

    func testMakesTheSameNamesAsTheDesktopProgram() throws {
        let table = RedumpTitles(table: try expected.at("table").string)
        let patterns = try expected.at("checks").items.map { try $0.at("pattern").string }
        let infos = try expected.at("infos").items.map(SampleTree.infoOf)
        let lines = try expected.at("applied").items
        XCTAssertFalse(lines.isEmpty)
        for line in lines {
            let info = infos[line.items[0].int]
            let pattern = patterns[line.items[1].int]
            let result = NamePattern.apply(pattern, info, "Present name") { info.console == .ps3 ? table.find(info.id, version: info.version) : nil }
            XCTAssertEqual(line.items[2].asText, result.name, "\(pattern) for \(info)")
            XCTAssertEqual(line.items[3].asText, result.problem, "\(pattern) for \(info)")
        }
    }

    func testLimitsNamesToTheBytesThatAFileSystemCanKeep() throws {
        let info = BackupInfo(console: .ps1, title: String(repeating: "例え", count: 100), id: "SLPS-01234")
        let long = try XCTUnwrap(NamePattern.apply("{Title} [{Id}]", info, "x") { nil }.name)
        XCTAssertTrue((200...220).contains(long.utf8.count))
        let pairs = try XCTUnwrap(NamePattern.apply("{Title}", BackupInfo(console: .ps1, title: String(repeating: "\u{1F3AE}", count: 120)), "x") { nil }.name)
        XCTAssertTrue(pairs.utf8.count <= 220 && pairs.utf16.count % 2 == 0 && !pairs.unicodeScalars.contains("\u{FFFD}"))
    }

    func testFindsDiscsInTheRedumpTable() throws {
        let text = try expected.at("table").string
        let table = RedumpTitles(table: text)
        for line in try expected.at("redump").items {
            let values = line.items
            XCTAssertEqual(values[3].asText, table.find(values[0].string, size: values[1].int, version: values[2].string), "\(line)")
        }
        let folder = try temporaryFolder()
        XCTAssertEqual(table.size, try RedumpTitles.read(folder.write("dkeydb.html", text.utf8Bytes)).size)
        let other = try folder.write("other.html", "<html><a href=\"x\">nothing</a></html>".utf8Bytes)
        XCTAssertEqual("other.html is not a table with Redump names.", userMessage { try RedumpTitles.read(other) })
    }

    /// The reader of the table goes through the bytes itself. It has to find the same rows as this pattern.
    func testReadsTheTableLikeAPattern() throws {
        let row = Pattern(
            "<a href=\"[^\"]*\"(?: title=\"([^\"]*)\")?>[\(blanks)]*([A-Za-z0-9]*)[\(blanks)]*</a>[\(blanks)]*(?:</td>[\(blanks)]*)?"
                + "<td>[\(blanks)]*([^<]*?)[\(blanks)]*(?:</td>[\(blanks)]*)?<td>[\(blanks)]*([0-9,]*)"
        )
        let pieces = [
            "<a href=\"", "1", "\"", " title=\"", "v01.00", ">", " ", "\n", "\u{A0}", "\u{3000}", "BLES01234", "</a>", "</td>", "<td>", "Game &amp; é", "1,234", "<", "x",
        ]
        var random = JavaRandom(5)
        let whole = "<a href=\"1\" title=\"v01.00\"> BLES01234\u{A0}</a>\u{85}</td> <td> Game é \u{2003}</td>\t<td>\u{3000}1,234"
        for round in 0..<3000 {
            var text = ""
            if round % 2 == 0 {
                for _ in 0..<40 { text += pieces[random.nextInt(pieces.count)] }
            } else {
                // A row with some changes.
                var signs = Array((whole + whole + "<td>").unicodeScalars)
                for _ in 0..<random.nextInt(4) { signs[random.nextInt(signs.count)] = Array(pieces[random.nextInt(pieces.count)].unicodeScalars)[0] }
                text = String(String.UnicodeScalarView(signs))
            }
            var wanted: [String: [String]] = [:]
            for match in row.findAll(text) {
                let title = ConsoleText.decodeHtml(match[3]).trim()
                if !match[2].isEmpty && !title.isEmpty { wanted[match[2], default: []].append(title) }
            }
            let table = RedumpTitles(table: text)
            XCTAssertEqual(wanted.count, table.size, text)
            // IDs are looked up in capital letters, as they stand in the real table.
            for id in wanted.keys { XCTAssertEqual(wanted[id.uppercased()]?[0], table.find(id), text) }
        }
    }

    func testReadsTheTitleListsInBothEncodings() throws {
        let ps1 = GameTitles(text: try expected.at("ps1").string)
        let ps2 = try GameTitles.read(temporaryFolder().write("ps2ids.txt", SampleTree.bytesOf(expected.at("ps2"))))
        for line in try expected.at("lists").items {
            XCTAssertEqual(line.items[1].asText, ps1.find(line.items[0].string))
            XCTAssertEqual(line.items[2].asText, ps2.find(line.items[0].string))
        }
        XCTAssertEqual("SLUS-20062", TitleIds.normalize("cdrom0:\\SLUS_200.62;1"))
        XCTAssertNil(TitleIds.normalize("XSLUS_200.62"))
    }

    func testReadsUnusualTitleLists() {
        let titles = GameTitles(text: "\u{FEFF}SLUS-00001; A \r\nSLUS-00002;\u{3000}B;C\u{A0}\rSLUS-00003;\n;D\n-;E\nSLUS-00001;F\nslus_000.04;G")
        XCTAssertEqual(["A", "B;C", nil, "G"], ["SLUS00001", "SLUS_000.02", "SLUS-00003", "SLUS-00004"].map { titles.find($0) })
        // Discs without an ID do not get the title of a line without one.
        XCTAssertNil(titles.find(""))
        XCTAssertEqual(3, titles.size)
        XCTAssertEqual("Game (Disc 1 of 2)", GameTitles.tidy("Game\u{2122}  [Disc1of2] [The Best]"))
        XCTAssertEqual("Title", GameTitles.decode([0xEF, 0xBB, 0xBF] + "Title".utf8Bytes))
    }

    func testKnowsWhichFilesBelongTogether() throws {
        let files = try expected.at("files").strings
        for line in try expected.at("stems").items { XCTAssertEqual(line.items[1].asText, RenameFiles.stemOfPart(line.items[0].string)) }
        for line in try expected.at("parts").items { XCTAssertEqual(try line.at("parts").strings, RenameFiles.partsOf(try line.at("name").string, files), "\(line)") }
        for line in try expected.at("companions").items {
            let name = try line.at("name").string
            // A file with only an extension has no name for the desktop program. Here the extension is its name.
            if name != ".jpg" { XCTAssertEqual(try line.at("files").strings, RenameFiles.companionsOf(name, FileNames.stem(name), files), name) }
        }
        for line in try expected.at("newNames").items.map(\.strings) { XCTAssertEqual(line[3], RenameFiles.newNameFor(line[0], line[1], line[2])) }
    }

    /// The search for the parts of split files does not use a pattern. It has to give the same results as this one.
    func testFindsPartsLikeAPattern() {
        let part = Pattern("(_([0-9]{1,3}|sc)\\.pkg|\\.iso\\.[0-9]{1,3})$", ignoreCase: true)
        let pieces = ["Game", "_", "0", "12", "999", "sc", "SC", ".pkg", ".PKG", ".iso", ".ISO", ".", "é", "\u{1F3AE}", " "]
        var random = JavaRandom(3)
        for _ in 0..<20_000 {
            let name = (0..<random.nextInt(7)).map { _ in pieces[random.nextInt(pieces.count)] }.joined()
            XCTAssertEqual(part.find(name).map { (name as NSString).substring(to: $0.range.location) }, RenameFiles.stemOfPart(name), name)
        }
    }

    func testReplacesTheNamesInSheetsAndKeepsEverythingElse() throws {
        for line in try expected.at("sheets").items {
            let names = try line.at("names").strings
            let sheet = Sheet(files: names.map { SheetEntry(name: $0, track: 1, isInFolder: true) }, trackCount: names.count)
            let result = RenameFiles.replaceNames(try SampleTree.bytesOf(line.at("data")), sheet, names)
            XCTAssertEqual(try SampleTree.bytesOf(line.at("result")).text(), result.text())
            XCTAssertEqual(try SampleTree.bytesOf(line.at("result")), result)
        }
    }

    func testReplacesNamesInUnusualSheets() {
        let sheet = Sheet(files: [SheetEntry(name: "a.bin", track: 1, isInFolder: true), SheetEntry(name: "b.wav", track: 3, isInFolder: false)], trackCount: 3)
        let names = RenameFiles.trackNames(sheet, "New")
        XCTAssertEqual(["New (Track 1).bin", nil], names)
        // The same file stands in two lines, and the other one is in another folder.
        let text = "\u{FEFF}FILE \"A.bin\" BINARY\r\nTRACK 01 MODE1/2352\r\nFILE \"A.BIN\" BINARY\r\nFILE \"..\\audio\\b.wav\" WAVE\r\n"
        let wanted = "\u{FEFF}FILE \"New (Track 1).bin\" BINARY\r\nTRACK 01 MODE1/2352\r\nFILE \"New (Track 1).bin\" BINARY\r\nFILE \"..\\audio\\b.wav\" WAVE\r\n"
        func little(_ text: String) -> [UInt8] { text.utf16.flatMap { [UInt8($0 & 255), UInt8($0 >> 8)] } }
        func big(_ text: String) -> [UInt8] { text.utf16.flatMap { [UInt8($0 >> 8), UInt8($0 & 255)] } }
        let forms: [(String) -> [UInt8]] = [{ $0.utf8Bytes }, little, big]
        for form in forms { XCTAssertEqual(form(wanted), RenameFiles.replaceNames(form(text), sheet, names)) }
        // Bytes that do not belong to the text stay, also half a character at the end.
        XCTAssertEqual(little(wanted) + [7], RenameFiles.replaceNames(little(text) + [7], sheet, names))
        let old = "FILE \"A.bin\" BINARY\nREM ".utf8Bytes + [0xE9, 0x80]
        XCTAssertEqual("FILE \"New (Track 1).bin\" BINARY\nREM ".utf8Bytes + [0xE9, 0x80], RenameFiles.replaceNames(old, sheet, names))
        XCTAssertEqual("FILE \"例.bin\" BINARY\nREM é\u{80}".utf8Bytes, RenameFiles.replaceNames(old, sheet, ["例.bin", nil]))
        let twelve = Sheet(files: [SheetEntry(name: "x.bin", track: 1, isInFolder: true), SheetEntry(name: "y.bin", track: 2, isInFolder: true)], trackCount: 12)
        XCTAssertEqual("New (Track 01).bin", RenameFiles.trackNames(twelve, "New")[0])
        XCTAssertEqual(["New.img"], RenameFiles.trackNames(Sheet(files: [SheetEntry(name: "x.img", track: 1, isInFolder: true)], trackCount: 12), "New"))
    }
}
