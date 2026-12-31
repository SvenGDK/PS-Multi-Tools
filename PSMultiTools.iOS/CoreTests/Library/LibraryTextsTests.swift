import XCTest
@testable import Core

/// Names, categories and the pages of the cover sites give the same texts as in the desktop program.
final class LibraryTextsTests: XCTestCase {
    private var expected: Json = .null

    override func setUpWithError() throws { expected = try Expected.read("library/texts.json") }

    func testReadsTitlesAndIdsOutOfFileNames() throws {
        for line in try expected.at("names").items.map(\.strings) {
            // More endings are known here, for example the one of images for POPS.
            XCTAssertEqual(line[0] == "Game.vcd" ? NameParts(title: "Game", id: "") : NameParts(title: line[1], id: line[2]), BackupNames.parse(line[0]), line[0])
        }
        for line in try expected.at("discs").items.map(\.strings) {
            XCTAssertEqual(line[1], BackupNames.discTitle(line[0], folderName: "Some Folder"), line[0])
            XCTAssertEqual(line[2] == "true", BackupNames.isLaterTrack(line[0]), line[0])
        }
        XCTAssertEqual("IMAGE0", BackupNames.discTitle("IMAGE0.VCD"))
        XCTAssertEqual("Demo (Disc 0)", BackupNames.discTitle("Demo (USA) (Disc 0).cue"))
        XCTAssertEqual("SLES-01234", BackupNames.discId("Game (sles_012.34).bin"))
        XCTAssertNil(BackupNames.discId("BLES01234.iso"))
        XCTAssertNil(BackupNames.discId("Game.bin"))
    }

    func testMakesVersionsRegionsAndCategoriesReadable() throws {
        for line in try expected.at("versions").items.map(\.strings) { XCTAssertEqual(line[1], TitleTexts.version(line[0])) }
        for line in try expected.at("regions").items.map(\.strings) { XCTAssertEqual(line[1], TitleTexts.contentIdRegion(line[0]), line[0]) }
        for line in try expected.at("ps4").items.map(\.strings) { XCTAssertEqual(line[1], TitleTexts.ps4Category(line[0])) }
        for line in try expected.at("psp").items.map(\.strings) { XCTAssertEqual(line[1], TitleTexts.pspCategory(line[0])) }
        for line in try expected.at("vita").items.map(\.strings) { XCTAssertEqual(line[1], TitleTexts.vitaCategory(line[0])) }
        // Digits of other scripts are no version numbers.
        XCTAssertEqual("\u{0661}.\u{0660}\u{0661}", TitleTexts.version("\u{0661}.\u{0660}\u{0661}"))
    }

    func testGuessesTheAddressesOfPagesAndCovers() throws {
        for line in try expected.at("guesses").items {
            let id = line.items[0].string
            let title = line.items[1].string
            // The addresses are ready to use here, letters such as É are encoded.
            let addresses = line.items.dropFirst(2).map { $0.asText.map(WebAddress.encode) }
            let found = [
                PsxDataCenter.guessPage(.ps1, id, title), PsxDataCenter.guessPage(.ps2, id, title),
                PsxDataCenter.guessCover(.ps1, id, title), PsxDataCenter.guessCover(.ps2, id, title),
            ]
            XCTAssertEqual(addresses, found, "\(id) \(title)")
        }
    }

    func testReadsThePagesAndListsOfTheDataSite() throws {
        for page in try expected.at("pages").items {
            let data = try page.at("data")
            let wanted = GameData(
                title: try data.at("Title").string, region: try data.at("Region").string, genre: try data.at("Genre").string,
                developer: try data.at("Developer").string, publisher: try data.at("Publisher").string, releaseDate: try data.at("ReleaseDate").string,
                description: try data.at("Description").string, coverUrl: try data.at("CoverUrl").string, page: try data.at("Page").string
            )
            XCTAssertEqual(wanted, PsxDataCenter.parse(try page.at("html").string, wanted.page))
        }
        let list = try expected.at("list")
        let pages = PsxDataCenter.parseList(try list.at("html").string, "https://example.invalid/ulist.html")
        XCTAssertEqual(try list.at("pages").object?.entries.map { "\($0.name) \($0.value.string)" }, pages.map { "\($0.id) \($0.page)" })
        for line in try expected.at("decoded").items { XCTAssertEqual(line.items[1].string, PsxDataCenter.decode(try SampleTree.bytesOf(line.items[0]))) }
    }

    func testFindsTheIconAddressInThePageOfAPs5Title() throws {
        for line in try expected.at("icons").items {
            // The desktop program leaves the names of characters in the address.
            XCTAssertEqual(line.items[1].asText?.replacingOccurrences(of: "&amp;", with: "&"), Ps5Covers.iconAddress(line.items[0].string), line.items[0].string)
        }
    }

    func testReadsTheValuesOfTheTest() throws {
        // A damaged file with expected values would let the loops above do nothing.
        let names = ["names", "discs", "versions", "regions", "ps4", "psp", "vita", "guesses", "pages", "decoded", "icons"]
        XCTAssertEqual([28, 16, 17, 16, 32, 32, 32, 49, 4, 6, 12], try names.map { try expected.at($0).items.count })
        XCTAssertNil(expected.textAt("nothing"))
    }
}
