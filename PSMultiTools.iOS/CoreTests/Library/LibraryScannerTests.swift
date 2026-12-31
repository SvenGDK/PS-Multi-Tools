import XCTest
@testable import Core

/// One scan finds what the desktop program shows on the library pages of all consoles.
final class LibraryScannerTests: XCTestCase {
    private var library: SampleLibrary!
    private let consoles = ConsoleId.allCases.filter { $0 != .psx }

    override func setUpWithError() throws { library = try SampleLibrary(temporaryFolder()) }

    override func tearDown() { SampleTree.forgetTitles() }

    /// The entries of a page that belong to its console. The page of the PS3 also lists the discs of other consoles, for example.
    private func itemsOf(_ console: ConsoleId) throws -> [(path: String, values: Json)] {
        let name = console == .vita ? "Vita" : console.label
        let page = try XCTUnwrap(library.expected.at("scans").items.first { $0.textAt("console") == name })
        return try page.at("items").items.map { ($0.textAt("path") ?? "", $0) }.filter { path, item in
            let group = item.textAt("group") ?? ""
            switch console {
            case .ps2: return path != "PS2/packed data.cso" // Nothing in this image belongs to a PlayStation.
            case .ps3: return ["PS3 ISO", "PS3 folders", "Installed games", "PKG"].contains(group) && !path.contains("/psp.pkg") && !path.hasPrefix("Other/.hidden")
            case .ps5: return group != "PS4"
            case .vita: return group != "PSP and PS1"
            default: return true
            }
        }
    }

    /// Titles have no trademark signs and no needless blanks here.
    private func titleOf(_ path: String, _ item: Json) throws -> String {
        path == "PS3/No Title [BLES01018]" ? "No Title" : Pattern("\\s+").replace(try item.at("title").string.replacingOccurrences(of: "\u{2122}", with: "").trim(), with: " ")
    }

    private func detailsOf(_ item: Json) throws -> [String: String] {
        Dictionary(uniqueKeysWithValues: try item.at("details").items.map { ($0.strings[0], $0.strings[1]) })
    }

    private let regions = ["US": "USA", "America": "USA", "International": "Homebrew", "Other region": ""]

    func testFindsTheSameBackupsAsThePagesOfTheDesktopProgram() throws {
        for console in consoles {
            let items = try itemsOf(console)
            let scan = try library.scan([console])
            // The other program shows these files on the page of the PS3.
            let classics: Set<String> = console == .ps2 ? ["PS2/Classic [SLUS-20062].BIN.ENC", "PS2/SLES_500.09.Other classic.bin.enc"] : []
            XCTAssertEqual(Set(items.map(\.path)).union(classics), Set(scan.found.keys))
            for (path, item) in items {
                let entry = try scan.entry(path)
                XCTAssertEqual(try titleOf(path, item), entry.title, path)
                XCTAssertEqual(try item.at("id").string, entry.id, path)
                XCTAssertEqual(console, entry.console)
                XCTAssertEqual(try path.hasSuffix(".img") ? "IMG" : item.at("format").string, entry.format + (path == "PS3/split.iso.0" ? " x2" : ""), path)
                XCTAssertEqual(path == "PS3/cut.pkg" ? "The package is incomplete. 728 B is missing." : item.textAt("note"), entry.note, path)
                XCTAssertEqual(try item.at("covers").strings, entry.covers, path)
                XCTAssertEqual(try item.at("online").string == "true" && !entry.covers.isEmpty, entry.prefersOnlineCover, path)
            }
        }
    }

    func testPutsTheBackupsIntoTheSameGroupsAndRegions() throws {
        for console in consoles {
            let scan = try library.scan([console])
            for (path, item) in try itemsOf(console) {
                let entry = try scan.entry(path)
                let group = try item.at("group").string
                switch console {
                case .ps1, .ps2: XCTAssertEqual(regions[group] ?? group, entry.region, path)
                // The other page sorts by the kind of the files.
                case .ps3: XCTAssertEqual(path == "PS3/debug.pkg" ? "Updates" : "Games", entry.group, path)
                default: XCTAssertEqual(group, entry.group, path)
                }
                if let region = try detailsOf(item)["Region"] { XCTAssertEqual(regions[region] ?? region, entry.region, path) }
            }
        }
    }

    func testShowsTheSameDetails() throws {
        for console in [ConsoleId.ps3, .ps4, .ps5, .psp, .vita] {
            let scan = try library.scan([console])
            for (path, item) in try itemsOf(console) {
                let wanted = try detailsOf(item)
                let rows = Dictionary(uniqueKeysWithValues: try scan.entry(path).details().map { ($0.label, $0.value) })
                XCTAssertEqual(wanted["Content ID"], rows["Content ID"], path)
                if console == .ps5 {
                    XCTAssertEqual(try item.at("group").string == "Homebrew" ? "Homebrew" : wanted["Type"], rows["Category"], path)
                    continue
                }
                XCTAssertEqual(wanted["Category"], rows["Category"], path)
                XCTAssertEqual(path == "Vita/vita.pkg" ? "3.60 or newer" : wanted["Firmware"].map { console == .ps3 ? $0 + " or newer" : $0 }, rows["Firmware"], path)
                // The version of the app counts, not the one of the disc it came from.
                XCTAssertEqual(wanted["App version"] ?? wanted["Game version"] ?? wanted["Version"], rows["Version"], path)
            }
        }
        let scan = try library.scan([.ps1, .ps2, .ps4, .vita])
        func row(_ path: String, _ label: String) throws -> String? { try scan.entry(path).details().first { $0.label == label }?.value }
        XCTAssertEqual("BIN/CUE with 2 files", try row("PS1/Game One (Europe).cue", "Format"))
        XCTAssertEqual("VCD for POPS", try row("PS1/Pops Game/IMAGE0.VCD", "Format"))
        XCTAssertEqual("PS2 classic for the PS3", try row("PS2/Classic [SLUS-20062].BIN.ENC", "Format"))
        XCTAssertEqual("Folder, files encrypted (PFS)", try row("Vita/protected", "Format"))
        XCTAssertEqual("2 files", try row("PS4/Split_0.pkg", "Files"))
        XCTAssertEqual(library.root.folderAt("PS1").path, try row("PS1/disc image.iso", "Folder"))
        XCTAssertEqual(library.root.folderAt("Vita/app").path, try row("Vita/app", "Folder"))
    }

    func testFindsTheSameIconsAndSizes() throws {
        let scanner = LibraryScanner()
        for console in [ConsoleId.ps3, .ps4, .psp, .vita] {
            let scan = try library.scan([console])
            for (path, item) in try itemsOf(console) {
                let entry = try scan.entry(path)
                XCTAssertEqual(item.textAt("icon"), try scanner.readIcon(entry).map { sha256($0).toHex(0, 8) }, path)
                // Here the size of a split package is the one of all parts.
                let size = try path == "PS4/Split_0.pkg" ? 6_619_136 : item.at("size").int
                XCTAssertEqual(entry.isFolder ? 0 : size, entry.size, path)
                let measured = try scanner.measure(entry, Operation())
                XCTAssertEqual(size, measured.size, path)
                XCTAssertEqual(entry.key, measured.key)
                if !entry.isFolder { XCTAssertTrue(entry === measured) }
            }
        }
        let games = try library.scan([.ps5])
        XCTAssertEqual("file", try scanner.readIcon(games.entry("PS5/PPSA01235-app0"))?.text())
        XCTAssertEqual("icon of the script", try scanner.readIcon(games.entry("PS5/script"))?.text())
        XCTAssertEqual(false, try scanner.readIcon(games.entry("PS5/ps5.pkg"))?.isEmpty)
        XCTAssertNil(try scanner.readIcon(library.scan([.ps1]).entry("PS1/disc image.iso")))
    }

    func testTellsWhichFilesItCannotRead() throws {
        let unknown = [
            "PS2/data.iso": "This is not a disc for a PlayStation console.", "PS2/packed data.cso": "This is not a disc for a PlayStation console.",
            "PS4/broken.pkg": "The file is damaged or is not a package.", "PSP/broken.pbp": "The file is damaged or is not a package.",
            "PS1/broken.cue": "Could not read broken.cue: the file \"gone.bin\" is missing. It has to be in the folder of the CUE sheet.",
        ]
        let own: [ConsoleId: [String: String]] = [
            .ps3: ["PS3/damaged": "This is not a PARAM.SFO file."], .vita: ["Vita/empty.vpk": "This VPK file has no sce_sys/param.sfo."],
            .ps5: [
                "PS5/broken": "param.json cannot be read. Line 1, column 14: The file ends too early. It is damaged or incomplete.",
                "PS5/no param": "The file sce_sys/param.json is missing.",
            ],
        ]
        for console in ConsoleId.allCases { XCTAssertEqual(unknown.merging(own[console] ?? [:]) { $1 }, try library.scan([console]).skipped) }
        let all = try library.scan(SampleLibrary.all)
        XCTAssertEqual(own.values.reduce(unknown) { $0.merging($1) { $1 } }, all.skipped)
        // Files that nobody misses: small images, payloads, audio CDs and tracks of a disc.
        let others = [
            "PS1/small.bin", "PS1/payload.bin", "PS1/audio.cue", "PS1/audio.wav.bin", "PS1/Loose (Track 2).bin", "PS1/Game One (Europe) (Track 1).bin", "Other/readme.txt",
        ]
        for path in others {
            XCTAssertNil(all.found[path])
        }
    }

    func testFindsEverythingInOneScan() throws {
        let single = Set(try ConsoleId.allCases.flatMap { try library.scan([$0]).found.keys })
        let operation = Operation()
        let all = try library.scan(SampleLibrary.all, operation: operation)
        XCTAssertEqual(single, Set(all.found.keys))
        // Images that do not tell their console count as PS1 discs.
        XCTAssertEqual(.ps1, try all.entry("PS1/no files at all.img").console)
        XCTAssertEqual(1, operation.progress.value.fraction ?? 0, accuracy: 0.0001)
        XCTAssertTrue(all.found.values.contains { "\($0)" == "App: Four" })
        XCTAssertEqual([], Set(try library.scan([]).found.keys))
        // A single backup as chosen folder.
        let game = try library.scan(SampleLibrary.all, below: "PS4/app").found.values.map { [$0.path, $0.title] }
        XCTAssertEqual([["app", "App: Four"]], game)
    }

    func testLeavesOutTheTrashOfOtherSystems() throws {
        let before = Set(try library.scan([.ps2]).found.keys)
        let game = try library.root.diskFile("PS2/Racer (USA).iso").readAll()
        for path in ["$RECYCLE.BIN/S-1-5-21/$R1.iso", "System Volume Information/x.iso", ".Trashes/501/Racer.iso", "PS2/._Racer (USA).iso"] {
            try SampleTree.put(library.root, path, game)
        }
        XCTAssertEqual(before, Set(try library.scan([.ps2]).found.keys))
        try SampleTree.put(library.root, "$Games/x.iso", game)
        XCTAssertEqual(before.union(["$Games/x.iso"]), Set(try library.scan([.ps2]).found.keys))
    }

    func testSearchesTheWholeImageForTheIdAndRemembersIt() throws {
        // The boot line stands behind the part that is searched at once.
        let image = library.root.diskFile("PS2/late.bin")
        try use(image.edit()) { file in
            try file.truncate(9 << 20)
            try file.write(0, [0] + [UInt8](repeating: 0xFF, count: 10) + [0, 0, 2, 0, 2])
            try file.write(8 << 20, "BOOT2 = cdrom0:\\SLUS_200.62;1".utf8Bytes)
        }
        let folder = try temporaryFolder()
        let scanner = LibraryScanner(foundIds: FoundIds(folder: folder))
        let before = try library.scan([.ps1, .ps2], scanner: scanner).entry("PS2/late.bin")
        XCTAssertEqual(["", "late", "PS1"], [before.id, before.title, before.console.label])
        XCTAssertEqual(true, before.note?.hasPrefix("The files on this disc cannot be read. "))
        let after = try scanner.searchId(before, Operation())
        XCTAssertEqual(["SLUS-20062", "Caf\u{e9} Racer: Special/Edition?", "PS2", before.key], [after.id, after.title, after.console.label, after.key])
        XCTAssertEqual("SLUS-20062", try library.scan([.ps2], scanner: LibraryScanner(foundIds: FoundIds(folder: folder))).entry("PS2/late.bin").id)
        // A changed file is searched again.
        image.setModified(image.modified - 100_000)
        XCTAssertEqual("", try library.scan([.ps2], scanner: LibraryScanner(foundIds: FoundIds(folder: folder))).entry("PS2/late.bin").id)

        let empty = try library.scan([.ps1], scanner: scanner).entry("PS1/no files at all.img")
        XCTAssertEqual("The image contains no title ID.", userMessage { try scanner.searchId(empty, Operation()) })
        let cancelled = Operation()
        cancelled.cancel()
        assertThrows(CancellationException.self) { try scanner.searchId(empty, cancelled) }
    }

    func testStopsWhenItIsToldTo() throws {
        let cancelled = Operation()
        cancelled.cancel()
        assertThrows(CancellationException.self) { try library.scan(SampleLibrary.all, operation: cancelled) }
        let operation = Operation()
        assertThrows(CancellationException.self) {
            try LibraryScanner().scan(library.root, SampleLibrary.all, operation, { _ in operation.cancel() }, { _ in operation.cancel() })
        }
        let folder = try library.scan([.ps4]).entry("PS4/complete")
        assertThrows(CancellationException.self) { try LibraryScanner().measure(folder, cancelled) }
        // Somebody can remove the drive in between.
        try library.root.folderAt("PS4/complete").delete()
        XCTAssertEqual(0, try LibraryScanner().measure(folder, Operation()).size)
    }

    /// Folders on USB drives and in networks can have ten thousands of files.
    func testReadsLargeFoldersQuickly() throws {
        let sheet = "TRACK 01 MODE2/2352\r\nINDEX 01 00:00:00\r\n"
        let discs = (0..<10_000).flatMap { i -> [StorageEntry] in
            let name = "Game \(i) (Europe)"
            let track = ListedFile(name + ".bin", String(repeating: "x", count: 2352))
            return [ListedFile(name + ".cue", "FILE \"\(name).bin\" BINARY\r\n" + sheet), track, ListedFile(name + ".jpg", "")]
        }
        let packages = (0..<10_000).flatMap { [ListedFile("Game \($0)_0.pkg", ""), ListedFile("Game \($0)_1.pkg", "")] }
        let others = (0..<10_000).map { ListedFile("Picture \($0).png", "") }
        let root = ListedFolder("Drive", [ListedFolder("Discs", discs), ListedFolder("Packages", packages), ListedFolder("Others", others)])
        let start = processorTime
        let found = try BackupSearch(reader: BackupFormats.shared, options: FindOptions()).find(root, Operation())
        XCTAssertLessThan(processorTime - start, 15_000)
        XCTAssertEqual(20_000, found.count)
        XCTAssertEqual(["Game 7 (Europe).jpg"], found.first { $0.entry.name == "Game 7 (Europe).cue" }?.companions)
        XCTAssertEqual(["Game 7_0.pkg", "Game 7_1.pkg"], found.first { $0.entry.name == "Game 7_0.pkg" }?.files.map(\.name))
        // Every folder is only listed once.
        XCTAssertEqual([1, 1, 1, 1], [root.listings.value] + root.entries.compactMap { ($0 as? ListedFolder)?.listings.value })
    }
}

/// Files and folders that only exist in memory, because making thousands of them on a drive takes longer than the test.
private final class ListedFile: StorageFile {
    let name: String
    private let data: [UInt8]

    init(_ name: String, _ text: String) {
        self.name = name
        data = text.utf8Bytes
    }

    var modified: Int { 0 }
    var location: String { name }
    var identity: String { name }
    var size: Int { data.count }

    func open() throws -> RandomSource { MemorySource(data) }
    func edit() throws -> RandomTarget { throw AccessException() }
    func replace(_ data: [UInt8]) throws { throw AccessException() }
    func rename(_ name: String) throws -> StorageEntry { throw AccessException() }
    func delete() throws { throw AccessException() }
}

private final class ListedFolder: StorageFolder {
    let name: String
    let entries: [StorageEntry]
    let listings = Atomic(0)

    init(_ name: String, _ entries: [StorageEntry]) {
        self.name = name
        self.entries = entries
    }

    var modified: Int { 0 }
    var location: String { name }
    var identity: String { name }
    var free: Int? { nil }

    func list() -> [StorageEntry] {
        listings.add(1)
        return entries
    }

    func folder(_ name: String) throws -> StorageFolder { throw AccessException() }
    func create(_ name: String) throws -> PendingFile { throw AccessException() }
    func rename(_ name: String) throws -> StorageEntry { throw AccessException() }
    func delete() throws { throw AccessException() }
}
