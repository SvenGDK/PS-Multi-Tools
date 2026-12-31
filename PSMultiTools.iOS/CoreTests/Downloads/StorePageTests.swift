import XCTest
@testable import Core

/// Reads product pages of the PlayStation Store like the desktop program. The pages in this test are made up.
final class StorePageTests: XCTestCase {
    private var expected: Json!
    private var pages: [Json] = []
    private let address = "https://example.invalid/product"

    override func setUpWithError() throws {
        expected = try Expected.read("library/texts.json")
        pages = try expected.at("store").items
    }

    override func tearDown() { Texts.use(.english, [:]) }

    func testReadsTheSameDataOutOfProductPages() throws {
        XCTAssertEqual(pages.count, 13)
        for page in pages {
            let html = try page.at("html").string
            let error = try page.at("error").string
            if !error.isEmpty {
                do {
                    _ = try StorePage.parse(html, address)
                    XCTFail("An error was expected.")
                } catch let problem as FormatException {
                    XCTAssertEqual(problem.message, error)
                }
                continue
            }
            guard let entry = try page.at("entry").object else {
                XCTAssertNil(try StorePage.parse(html, address))
                continue
            }
            // The list in the description stays here, the desktop program loses it.
            let description = entry.text("Name").hasPrefix("Sample") ? "First line\n\nSecond <b> line\nOne\nTwo" : entry.text("Description")
            let wanted = StoreEntry(
                name: entry.text("Name"), address: entry.text("Address"), description: description, category: entry.text("Category"), sku: entry.text("Sku"), price: entry.text("Price"),
                pictureUrl: entry["PictureUrl"]?.asText, platforms: entry.text("Platforms"), released: entry.text("Released"), publisher: entry.text("Publisher"), genres: entry.text("Genres"),
                languages: entry.text("Languages")
            )
            XCTAssertEqual(try StorePage.parse(html, address), wanted)
        }
    }

    func testKnowsContentIdsAndTheirStores() throws {
        for line in try expected.at("contentIds").items.map(\.strings) {
            let id = line[0]
            // A line break at the end does not belong to a content ID.
            XCTAssertEqual(StorePage.isContentId(id), line[1] == "true" && !id.hasSuffix("\n"), id)
            XCTAssertEqual(StorePage.storeFor(id).locale, line[2], id)
            XCTAssertEqual(StorePage.addressOf(id, StorePage.storeFor(id)), line[3])
        }
        XCTAssertEqual(StorePage.stores.map { [$0.name, $0.locale] }, try expected.at("stores").items.map(\.strings))
        XCTAssertTrue(StorePage.storeFor(" ep9000-CUSA00900_00-SAMPLE0000000001") === StorePage.stores[1])
        XCTAssertEqual(StorePage.missingContentId("Game"), "Game has no content ID, so it cannot be looked up in the store.")
    }

    func testWritesPricesLikeTheChosenLanguage() throws {
        let html = try pages[0].at("html").string
        Texts.use(try XCTUnwrap(Language.find("de")), [:])
        XCTAssertEqual(try StorePage.parse(html, address)?.price, "19,99 EUR")
        // Digits are the same in all languages of the desktop program.
        Texts.use(try XCTUnwrap(Language.find("ar")), [:])
        XCTAssertEqual(try StorePage.parse(html, address)?.price, "19.99 EUR")
    }

    func testLoadsThePageAndThePictureOfAProduct() throws {
        let id = "EP9000-CUSA00900_00-SAMPLE0000000001"
        var asked: [String] = []
        let picture: [UInt8] = [1, 2, 3]
        let store = StorePage(
            readPage: { [pages] url, _ in
                asked.append(url)
                return url.contains("en-gb") ? pages[0]["html"]?.asText : url.contains("de-de") ? pages[5]["html"]?.asText : nil
            },
            readFile: { url, _ in
                asked.append(url)
                return picture
            }
        )
        var entry = try store.find(id, StorePage.storeFor(id), operation: Operation())
        XCTAssertEqual(entry.name, "Sample's Game\u{2122}")
        XCTAssertEqual(try store.findPicture(entry), picture)
        entry.pictureUrl = "https://image.example.invalid/a.png?h=1"
        XCTAssertEqual(try store.findPicture(entry), picture)
        XCTAssertEqual(asked, ["https://store.playstation.com/en-gb/product/\(id)", "https://image.example.invalid/a.png?w=512", "https://image.example.invalid/a.png?h=1"])
        entry.pictureUrl = nil
        XCTAssertNil(try store.findPicture(entry))
        // A page without a product, and no page at all.
        for (index, name) in [(2, "Germany"), (6, "Japan")] {
            XCTAssertEqual(userMessage { try store.find(id, StorePage.stores[index]) }, "The store for \(name) does not sell this product. Try the store of its region.")
        }
        XCTAssertTrue(StorePage.isContentId(id))
        XCTAssertFalse(try pages[0].at("entry").isNull)
    }
}
