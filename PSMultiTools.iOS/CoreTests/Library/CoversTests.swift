import XCTest
@testable import Core

/// Covers and game data from the internet. The answers of the servers come from the tests.
final class CoversTests: XCTestCase {
    private typealias Read = (String, Operation?) throws -> [UInt8]?

    /// A folder that has no space left.
    private final class FullFolder: StorageFolder {
        private let folder: DiskFolder

        init(_ folder: DiskFolder) { self.folder = folder }

        var name: String { folder.name }
        var modified: Int { folder.modified }
        var location: String { folder.location }
        var identity: String { folder.identity }
        var free: Int? { 0 }

        func rename(_ name: String) throws -> StorageEntry { try folder.rename(name) }
        func delete() throws { try folder.delete() }
        func list() throws -> [StorageEntry] { try folder.list() }
        func folder(_ name: String) throws -> StorageFolder { try folder.folder(name) }
        func create(_ name: String) throws -> PendingFile { throw UserException("The storage is full.") }
    }

    private let png = [UInt8](Data(base64Encoded: "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==")!)
    private let day = 24 * 60 * 60 * 1000
    private let asked = Atomic<[String]>([])

    /// A bit later than the real time, so files of the test are never from the future. XCTest creates all tests at the start, so the time is set when this one begins.
    private var time = 0
    private var folder: DiskFolder!

    override func setUpWithError() throws {
        folder = try temporaryFolder()
        time = currentTime + 60_000
    }

    override func tearDown() { SampleTree.forgetTitles() }

    /// Answers with the values of the list, nil for all other addresses.
    private func answers(_ answers: [String: [UInt8]] = [:]) -> Read {
        { [asked] url, _ in
            asked.run { $0.append(url) }
            return answers[url]
        }
    }

    private func takeAsked() -> [String] {
        asked.run {
            defer { $0 = [] }
            return $0
        }
    }

    private func cache(_ read: @escaping Read) -> CoverCache { CoverCache(folder: folder, now: { [unowned self] in time }, read: read) }

    private func files() throws -> [String] { try folder.list().map(\.name) }

    func testKeepsPicturesAndAsksForMissingOnesAgainAfterTwoWeeks() throws {
        let a = "https://example.invalid/a.jpg"
        let b = "https://example.invalid/b.jpg"
        let covers = cache(answers([b: png]))
        XCTAssertEqual(png, try covers.find([a, b]))
        XCTAssertEqual([a, b], takeAsked())
        XCTAssertEqual(png, try covers.find([a, b]))
        XCTAssertNil(try covers.find([a]))
        // A new object reads the same folder, like the app after its next start.
        XCTAssertEqual(png, try cache(answers()).find([a, b]))
        XCTAssertNil(try cache(answers()).find([]))
        XCTAssertEqual([], takeAsked())
        time += 15 * day
        XCTAssertEqual(png, try cache(answers([a: png])).find([a, b]))
        XCTAssertEqual([a], takeAsked())
        XCTAssertEqual(2, try files().count)
    }

    func testAsksAgainWhenTheConnectionFailed() throws {
        let url = "https://example.invalid/a.jpg"
        for error in [IOException("lost"), HttpStatusException(500), UserException("no address")] as [Error] {
            XCTAssertNil(try cache { [asked] address, _ in
                asked.run { $0.append(address) }
                throw error
            }.find([url]))
        }
        XCTAssertEqual(3, takeAsked().count)
        XCTAssertEqual([], try files())
        // The system can delete the files of the cache at any time.
        let covers = cache(answers([url: png]))
        XCTAssertEqual(png, try covers.find([url]))
        for file in try folder.list() { try file.delete() }
        XCTAssertEqual(png, try covers.find([url]))
        XCTAssertEqual(2, takeAsked().count)
    }

    func testShowsWhatItHasLoadedWhenNothingCanBeSaved() throws {
        let url = "https://example.invalid/a.jpg"
        XCTAssertEqual(png, try CoverCache(folder: FullFolder(folder), now: { [unowned self] in time }, read: answers([url: png])).find([url]))
        let page = "<table id=table4><tr><td>Official Title</td><td>A Game</td></tr></table>".utf8Bytes
        let center = PsxDataCenter(folder: FullFolder(folder), now: { [unowned self] in time }, read: answers(["https://psxdatacenter.com/games/U/A/SLUS-00594.html": page]))
        XCTAssertEqual("A Game", try center.find(.ps1, "SLUS-00594", "A Game")?.title)
        XCTAssertEqual([], try files())
    }

    func testLoadsAPictureOnceForManyEntries() throws {
        let covers = cache { [asked, png] url, _ in
            asked.run { $0.append(url) }
            Thread.sleep(forTimeInterval: 0.02)
            return png
        }
        let results = try Array(0..<60).mapParallel(Operation(), threads: 12) { try covers.find(["https://example.invalid/\($0 % 10).jpg"]) }
        XCTAssertEqual(60, results.filter { $0 == png }.count)
        XCTAssertEqual(10, takeAsked().count)
    }

    func testStopsWaitingForAPicture() throws {
        let operation = Operation()
        let covers = cache { [png] _, job in
            operation.cancel()
            try job?.throwIfCancelled()
            return png
        }
        assertThrows(CancellationException.self) { try covers.find(["https://example.invalid/a.jpg"], operation: operation) }
        let failing = cache { _, _ in throw IOException("The connection was closed.") }
        assertThrows(CancellationException.self) { try failing.find(["https://example.invalid/a.jpg"], operation: operation) }
        XCTAssertEqual([], try files())
        // Somebody else loads the same picture, and the job that waits for it is cancelled.
        let started = CountDown()
        let isAllowed = CountDown()
        let slow = cache { [png] _, _ in
            started.countDown()
            isAllowed.wait()
            return png
        }
        let done = CountDown()
        startThread("Cover") {
            _ = try? slow.find(["https://example.invalid/a.jpg"])
            done.countDown()
        }
        started.wait()
        let waiting = Operation()
        DispatchQueue.global().asyncAfter(deadline: .now() + 0.1) { waiting.cancel() }
        assertThrows(CancellationException.self) { try slow.find(["https://example.invalid/a.jpg"], operation: waiting) }
        isAllowed.countDown()
        done.wait()
    }

    func testFindsTheIconAddressOfAPs5TitleOnce() throws {
        let covers = Ps5Covers { [asked] url, _ in
            asked.run { $0.append(url) }
            if url.hasSuffix("PPSA00001") { throw IOException("lost") }
            return url.hasSuffix("PPSA01234") ? #"<meta name="twitter:image" content="https://example.invalid/icon0.png">"# : nil
        }
        for _ in 0..<3 { XCTAssertEqual("https://example.invalid/icon0.png", try covers.find("PPSA01234")) }
        for _ in 0..<2 { XCTAssertNil(try covers.find("PPSA09999")) }
        for _ in 0..<2 { XCTAssertNil(try covers.find("PPSA00001")) }
        for other in ["", "CUSA01234", "PPSA1", "PPSA01234/../x", "ppsa01234"] { XCTAssertNil(try covers.find(other)) }
        XCTAssertEqual(["PPSA01234", "PPSA09999", "PPSA00001", "PPSA00001"].map { "https://prosperopatches.com/" + $0 }, takeAsked())
    }

    func testChoosesBetweenTheIconInTheBackupAndTheInternet() throws {
        let library = try SampleLibrary(temporaryFolder())
        let scan = try library.scan(SampleLibrary.all)
        for path in ["Vita/app/sce_sys/icon0.png", "PS4/complete/sce_sys/icon0.png"] { try library.root.diskFile(path).replace(png) }
        let online = png + [1]
        var isAllowed = true
        let ps5 = Ps5Covers { _, _ in #"<meta property="og:image" content="https://example.invalid/icon0.png">"# }
        func covers(_ pictures: [String: [UInt8]] = [:]) -> LibraryCovers {
            LibraryCovers(scanner: LibraryScanner(), cache: cache(answers(pictures)), ps5: ps5) { isAllowed }
        }

        let vita = try scan.entry("Vita/app")
        // The picture from the internet is larger than the one of a PS Vita game.
        XCTAssertEqual(online, try covers([vita.covers[0]: online]).find(vita))
        let empty = CoverCache(folder: try temporaryFolder(), now: { [unowned self] in time }, read: answers())
        XCTAssertEqual(png, try LibraryCovers(scanner: LibraryScanner(), cache: empty) { true }.find(vita))
        isAllowed = false
        XCTAssertEqual(png, try covers().find(vita))
        let disc = try scan.entry("PS1/disc image.iso")
        XCTAssertNil(try covers().find(disc))
        isAllowed = true
        _ = takeAsked()
        XCTAssertEqual(png, try covers([disc.covers[disc.covers.count - 1]: png]).find(disc))
        XCTAssertEqual(disc.covers, takeAsked())
        XCTAssertEqual(png, try covers().find(scan.entry("PS4/complete")))
        XCTAssertEqual([], takeAsked())
        // A folder without icon, and an icon that is no picture.
        XCTAssertNil(try covers(["https://example.invalid/icon0.png": png]).find(scan.entry("PS5/home")))
        XCTAssertEqual(png, try covers(["https://example.invalid/icon0.png": png]).find(scan.entry("PS5/PPSA01235-app0")))
        // The package has a texture, which becomes a PNG picture.
        XCTAssertEqual(Array(png.prefix(8)), try covers().find(scan.entry("PS5/ps5.pkg")).map { Array($0.prefix(8)) })
        // Some servers send a page instead of an error.
        let other = try scan.entry("PS1/no files [SLES-01234].bin")
        XCTAssertNil(try covers([other.covers[0]: "<html>".utf8Bytes]).find(other))
        try library.root.folderAt("PS4/complete").delete()
        XCTAssertNil(try covers().find(scan.entry("PS4/complete")))
    }

    private let list = #"<tr><td><a href="games/P/M/SLES-01234.html">INFO</a></td><td>SLES-01234 SLES-11234</td></tr>"#.utf8Bytes
    private let listUrl = "https://psxdatacenter.com/plist.html"
    private let pageUrl = "https://psxdatacenter.com/games/P/M/SLES-01234.html"

    private func page() throws -> [UInt8] { try Expected.read("library/texts.json").at("pages").items[0].at("html").string.utf8Bytes }

    private func center(_ read: @escaping Read) -> PsxDataCenter { PsxDataCenter(folder: folder, now: { [unowned self] in time }, read: read) }

    func testKeepsTheDataOfAGame() throws {
        let page = try page()
        let data = try center(answers([listUrl: list, pageUrl: page])).find(.ps1, "sles_112.34", "Other")
        XCTAssertEqual(["Metal & Example: The\u{2122} Game", pageUrl], data.map { [$0.title, $0.page] })
        XCTAssertEqual([listUrl, pageUrl], takeAsked())
        XCTAssertEqual(data, try center(answers()).find(.ps1, "SLES-11234", "Other"))
        XCTAssertEqual([], takeAsked())
        // The other disc of the game needs the list, which is kept for 60 days.
        XCTAssertEqual(data, try center(answers([pageUrl: page])).find(.ps1, "SLES-01234", ""))
        XCTAssertEqual([pageUrl], takeAsked())
        time += 61 * day
        XCTAssertEqual(pageUrl, try center(answers([listUrl: list])).findPage(.ps1, "SLES-01234", ""))
        XCTAssertEqual([listUrl], takeAsked())
        XCTAssertNil(try center(answers()).find(.ps1, "no ID", ""))
        XCTAssertNil(try center(answers()).findPage(.ps2, "", ""))
    }

    func testRemembersGamesThatTheSiteDoesNotKnow() throws {
        XCTAssertNil(try center(answers([listUrl: list])).find(.ps1, "SLES-09999", ""))
        XCTAssertEqual([listUrl], takeAsked())
        XCTAssertNil(try center(answers()).find(.ps1, "SLES-09999", ""))
        XCTAssertEqual([], takeAsked())
        time += 15 * day
        XCTAssertNil(try center(answers()).find(.ps1, "SLES-09999", ""))
        // The page that the list names does not exist.
        XCTAssertNil(try center(answers()).find(.ps1, "SLES-01234", ""))
        XCTAssertEqual([pageUrl], takeAsked())
        // A damaged file is loaded again.
        try folder.write("SLES-01234.json", "{ damaged".utf8Bytes)
        XCTAssertNotNil(try center(answers([pageUrl: page()])).find(.ps1, "SLES-01234", ""))
        XCTAssertEqual([pageUrl], takeAsked())
    }

    func testGuessesThePageWhenThereIsNoList() throws {
        for answer in [[:], [listUrl: "<html>new form</html>".utf8Bytes]] { XCTAssertEqual(pageUrl, try center(answers(answer)).findPage(.ps1, "SLES-01234", "metal")) }
        XCTAssertEqual("https://psxdatacenter.com/psx2/games2/SLUS-20062.html", try center { _, _ in throw HttpStatusException(503) }.findPage(.ps2, "SLUS-20062", ""))
        XCTAssertNil(try center(answers()).findPage(.ps1, "SLES-01234", "!!"))
        // Without a connection nothing is remembered.
        assertThrows(IOException.self) { try center { _, _ in throw IOException("lost") }.find(.ps1, "SLES-01234", "metal") }
        XCTAssertEqual([], try files())
        let cancelled = Operation()
        cancelled.cancel()
        assertThrows(CancellationException.self) { try center { _, _ in throw IOException("closed") }.findPage(.ps1, "SLES-01234", "metal", operation: cancelled) }
    }

    func testAddsTheDataToTheEntryOfAGame() throws {
        let library = try SampleLibrary(temporaryFolder())
        let scan = try library.scan([.ps1, .psp])
        let center = center(answers([listUrl: list, pageUrl: try page()]))
        let named = try scan.entry("PS1/no files [SLES-01234].bin")
        let described = try center.describe(named)
        XCTAssertEqual(["no files", "Metal & Example: The\u{2122} Game"], [named.title, described.title])
        XCTAssertEqual(named.key, described.key)
        XCTAssertEqual("https://psxdatacenter.com/images/covers/P/M/SLES-01234.jpg", described.covers.last)
        let labels = Set(named.details().map(\.label))
        XCTAssertEqual(["Genre", "Developer", "Publisher", "Release date"], described.details().map(\.label).filter { !labels.contains($0) })
        // A title of the list is better than the one of the site.
        let listed = LibraryEntry(candidate: named.candidate, kind: named.kind, info: named.info, title: "Listed", note: named.note)
        XCTAssertEqual("Listed", try center.describe(listed).title)
        let psp = try scan.entry("PSP/umd.iso")
        XCTAssertTrue(try center.describe(psp) === psp)
        let unknown = try scan.entry("PS1/no files at all.img")
        XCTAssertTrue(try center.describe(unknown) === unknown)
    }

    func testRemembersIdsOfFiles() throws {
        let a = try folder.write("a.bin", "a".utf8Bytes)
        let b = try folder.write("b.bin", "b".utf8Bytes)
        let ids = FoundIds(folder: folder)
        XCTAssertNil(ids.find(a))
        try ids.add(a, "SLES-01234")
        try ids.add(b, "SLES-01235")
        try ids.add(a, "SLES-01236")
        for known in [ids, FoundIds(folder: folder)] { XCTAssertEqual(["SLES-01236", "SLES-01235"], [a, b].map(known.find)) }
        XCTAssertEqual(2, try folder.fileAt("found-ids.txt")?.readAll().filter { $0 == 10 }.count)
        try a.replace("longer".utf8Bytes)
        XCTAssertNil(ids.find(a))
        try folder.write("found-ids.txt", [1, 2, 3])
        XCTAssertNil(FoundIds(folder: folder).find(b))
    }
}
