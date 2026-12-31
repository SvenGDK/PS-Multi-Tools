import XCTest
@testable import Core

/// The filters, the search and the order of the library.
final class LibraryListTests: XCTestCase {
    private func entry(
        _ console: ConsoleId, _ title: String, _ id: String, _ group: String = "Games", name: String? = nil, size: Int = 0, contentId: String = ""
    ) -> LibraryEntry {
        let candidate = BackupCandidate(place: nil, entry: DiskFile(name ?? title + ".iso"), stem: title, files: [])
        let info = BackupInfo(console: console, id: id, contentId: contentId, region: BackupInfo.regionOf(id, contentId: contentId), group: group)
        return LibraryEntry(candidate: candidate, kind: .unknown, info: info, title: title, size: size)
    }

    private lazy var games = [
        entry(.ps4, "Beta", "CUSA00002", name: "b.pkg", size: 5), entry(.ps4, "alpha", "CUSA00003", name: "a.pkg", size: 50),
        entry(.ps4, "Alpha update", "CUSA00003", "Updates", name: "u.pkg", size: 7),
        entry(.ps3, "\u{c9}clair", "BLES00001", size: 9), entry(.ps4, "Alpha update 2", "CUSA00003", "Updates", name: "v.pkg", size: 8),
        entry(.psp, "Old game", "SLES01234", "PS1 classics", name: "EBOOT.PBP", size: 2),
    ]
    private lazy var discs = [
        entry(.ps1, "One", "SLES-00001"), entry(.ps1, "Two", "SLUS-00002"), entry(.ps2, "Three", "SLUS-20002"), entry(.ps2, "Four", ""),
        entry(.ps1, "Five", "SLPS-00001"), entry(.ps1, "Six", "SLUS-00003"),
    ]

    func testFiltersByGroupWithGamesFirst() {
        let list = LibraryList(entries: games)
        XCTAssertEqual(["All 6", "Games 3", "Updates 2", "PS1 classics 1"], list.filters.map { "\($0.label) \($0.count)" })
        XCTAssertEqual(["Alpha update", "Alpha update 2"], list.find(filter: "Updates").map(\.title))
        XCTAssertEqual(6, list.find(filter: "Themes").count)
        XCTAssertEqual([], LibraryList(entries: []).filters)
        XCTAssertEqual([], LibraryList(entries: []).find(filter: "Games", search: "x"))
    }

    func testFiltersDiscsByRegion() {
        let list = LibraryList(entries: discs)
        XCTAssertEqual([LibraryFilter(name: "All", count: 6), LibraryFilter(name: "USA", count: 3)], Array(list.filters.prefix(2)))
        XCTAssertEqual(["Europe", "Japan", "Other region"], list.filters.dropFirst(2).map(\.name))
        XCTAssertEqual(["Six", "Three", "Two"], list.find(filter: "USA").map(\.title))
        XCTAssertEqual(["Four"], list.find(filter: "Other region").map(\.title))
        // With a game of another console the groups count.
        XCTAssertEqual(["All", "Games", "Updates", "PS1 classics"], LibraryList(entries: discs + games).filters.map(\.name))
    }

    func testSortsAndSearches() {
        let list = LibraryList(entries: games)
        XCTAssertEqual(["alpha", "Alpha update", "Alpha update 2", "Beta", "\u{c9}clair", "Old game"], list.find().map(\.title))
        XCTAssertEqual(["alpha", "\u{c9}clair", "Alpha update 2", "Alpha update", "Beta", "Old game"], list.find(order: .size).map(\.title))
        XCTAssertEqual(["BLES00001", "CUSA00002", "CUSA00003", "CUSA00003", "CUSA00003", "SLES01234"], list.find(order: .id).map(\.id))
        XCTAssertEqual(["\u{c9}clair", "Beta", "alpha", "Alpha update", "Alpha update 2", "Old game"], list.find(order: .id).map(\.title))
        XCTAssertEqual(["ISO", "PBP", "PKG", "PKG", "PKG", "PKG"], list.find(order: .format).map(\.format))
        XCTAssertEqual(["Title", "ID", "Size, largest first", "Format"], LibraryOrder.allCases.map(\.label))
        // Every word has to fit, in any order and without accents.
        XCTAssertEqual(["\u{c9}clair"], list.find(search: " eclair ").map(\.title))
        XCTAssertEqual(["Alpha update", "Alpha update 2"], list.find(search: "UPDATE cusa00003").map(\.title))
        XCTAssertEqual(["Alpha update 2"], list.find(filter: "Updates", search: "2").map(\.title))
        XCTAssertEqual(["\u{c9}clair"], list.find(search: "ps3").map(\.title))
        XCTAssertEqual([], list.find(search: "gamma").map(\.title))
    }

    /// A scan with several threads finds the same backups in another order each time.
    func testKeepsTheOrderOfEveryScan() {
        let found = [
            entry(.ps4, "Same", "CUSA00005", name: "game.pkg"), entry(.ps4, "Same", "CUSA00005", "Updates", name: "update.pkg"),
            entry(.ps4, "Same", "CUSA00004", "Themes", name: "z.pkg"), entry(.ps4, "Same", "CUSA00005", "Add-ons", name: "a.pkg"),
        ]
        for order in LibraryOrder.allCases {
            for list in [LibraryList(entries: found), LibraryList(entries: found.reversed()), LibraryList(entries: [found[2], found[0], found[3], found[1]])] {
                XCTAssertEqual(["z.pkg", "a.pkg", "game.pkg", "update.pkg"], list.find(order: order).map(\.path), "\(order)")
                XCTAssertEqual(["All", "Games", "Add-ons", "Themes", "Updates"], list.filters.map(\.name))
            }
        }
    }

    func testDescribesAnEntryInShort() {
        XCTAssertEqual("CUSA00003  50\u{A0}B", games[1].subtitle)
        XCTAssertEqual("", discs[3].subtitle)
        XCTAssertEqual(["A", "AU", "\u{c9}"], [games[1], games[4], games[3]].map(\.initials))
        XCTAssertEqual("", entry(.ps1, "!!! ...", "").initials)
        XCTAssertEqual("Homebrew", entry(.ps4, "x", "CUSA00001", contentId: "IV0000-CUSA00001_00-0000000000000000").region)
        XCTAssertTrue(games.allSatisfy { !$0.isFolder })
    }

    func testKnowsWhereTheCoversAre() {
        XCTAssertEqual(
            ["https://raw.githubusercontent.com/SvenGDK/PSMT-Covers/main/PS1/SLES-00001.jpg", "https://psxdatacenter.com/images/covers/P/O/SLES-00001.jpg"],
            discs[0].covers
        )
        XCTAssertEqual([], discs[3].covers)
        XCTAssertEqual(1, CoverAddresses.of(.ps1, "SLES-00001", "...").count)
        XCTAssertEqual(["https://raw.githubusercontent.com/SvenGDK/PSMT-Covers/main/PSVita/PCSB00001.png"], CoverAddresses.of(.vita, "PCSB00001", "x"))
        XCTAssertEqual([], CoverAddresses.of(.vita, "TOOL00001", "x") + CoverAddresses.of(.ps3, "BLES00001", "x"))
    }

    /// The page calculates the list again after each letter of a search.
    func testSortsLargeLibrariesQuickly() {
        let titles = ["Gran Turismo", "God of War", "Éclair", "Final Fantasy", "Ōkami", "例え"]
        let many = (0..<10_000).map { entry($0 % 2 == 0 ? .ps1 : .ps4, "\(titles[$0 % titles.count]) \($0 * 7919 % 10_000)", "SLES-\($0)", size: $0) }
        let start = processorTime
        let list = LibraryList(entries: many)
        XCTAssertEqual(10_000, list.find().count)
        XCTAssertEqual(1666, list.find(search: "okami", order: .id).count)
        XCTAssertLessThan(processorTime - start, 4000)
    }
}
