import XCTest
@testable import Core

/// The finder and the library with the real readers for packages and discs.
final class BackupFormatsTests: XCTestCase {
    private var root: DiskFolder!
    private let formats = BackupFormats.shared

    override func setUpWithError() throws { root = try temporaryFolder() }

    @discardableResult
    private func put(_ path: String, _ data: [UInt8]) throws -> DiskFile { try SampleTree.put(root, path, data) }

    private func near(_ path: String) throws -> NearbyFiles {
        let folder = root.folderAt(path)
        return NearbyFiles(folder: folder, files: try folder.list().compactMap { $0 as? StorageFile })
    }

    private func find(_ path: String = "") throws -> [FoundBackup] { try BackupFinder().find(root.folderAt(path), FindOptions(), Operation()) }

    private func scan(_ path: String = "") throws -> [LibraryEntry] {
        let found = Atomic<[LibraryEntry]>([])
        try LibraryScanner().scan(root.folderAt(path), Set(ConsoleId.allCases), Operation(), { entry in found.run { $0.append(entry) } }, { _ in })
        return found.value.sortedBy(\.path)
    }

    private func writeParts(_ folder: String, _ name: String) throws {
        let pack = try SampleTree.packageOf("ps5")
        try put("\(folder)/\(name)_0.pkg", pack.part(0, 0x50000))
        try put("\(folder)/\(name)_1.pkg", pack.part(0x50000, 0x80000))
        try put("\(folder)/\(name)_sc.pkg", pack.part(0xD0000, 0x20000))
    }

    /// The list app.json for the parts of ``writeParts(_:_:)``.
    private let list = #"{"originalFileSize":983040,"numberOfSplitFiles":3,"pieces":[{"url":"app_0.pkg","fileOffset":0,"fileSize":327680},"#
        + #"{"url":"app_1.pkg","fileOffset":327680,"fileSize":524288},{"url":"app_sc.pkg","fileOffset":851968,"fileSize":131072}]}"#

    func testReadsTheCopyOfAPs5Disc() throws {
        let file = try put("ps5.pkg", SampleTree.packageOf("ps5"))
        let single = try formats.readPackage(file, .ps5Package, nil)
        XCTAssertEqual(["PPSA54321", "Beispiel Spiel"], [single.id, single.title])
        // Only the folder with the parts, and a complete disc.
        try writeParts("Copies/parts", "app")
        try put("Copies/parts/app.json", list.utf8Bytes)
        try writeParts("Copies/disc/app/PPSA54321", "app")
        try put("Copies/disc/app/PPSA54321/app.json", list.utf8Bytes)
        try put("Copies/disc/bd/param.json", "{}".utf8Bytes)
        let found = try find("Copies")
        XCTAssertEqual(["disc", "parts"], found.map(\.path))
        for backup in found {
            XCTAssertEqual(.ps5DiscBackup, backup.kind)
            XCTAssertEqual(single, backup.info)
            XCTAssertTrue(backup.isFolder)
        }
        let entries = try scan("Copies")
        XCTAssertEqual([single.title, single.title], entries.map(\.title))
        let icon = try XCTUnwrap(LibraryScanner().readIcon(entries[0]))
        XCTAssertEqual(try formats.readIcon(file, .ps5Package, nil), icon)

        try root.diskFile("Copies/parts/app_1.pkg").delete()
        XCTAssertEqual(true, try find("Copies").first { $0.name == "parts" }?.problem?.isEmpty == false)
        try put("Copies/other/app.txt", [])
        let problem = userMessage { try formats.readPackage(root.folderAt("Copies/other"), .ps5DiscBackup, nil) }
        XCTAssertEqual("There is no app.json with the parts of a package in this folder.", problem)
    }

    func testReadsAPackageInParts() throws {
        try writeParts("PS5", "Game")
        let found = try find("PS5")
        XCTAssertEqual(1, found.count)
        XCTAssertEqual(["Game_0.pkg", "Game_1.pkg", "Game_sc.pkg"], found[0].files.map(\.name).sorted())
        XCTAssertEqual("PPSA54321", found[0].info?.id)
        XCTAssertEqual(0xF0000, found[0].size)
        XCTAssertEqual("Game", found[0].stem)
        let entries = try scan("PS5")
        XCTAssertEqual(["PKG"], entries.map(\.format))
        XCTAssertEqual("3 files", entries[0].details().first { $0.label == "Files" }?.value)
    }

    func testReadsAndRenamesAPackageWithTwoFiles() throws {
        let pack = try SampleTree.packageOf("ps5")
        func write(_ folder: String) throws {
            try put(folder + "/Tube.pkg", pack.part(0, 0xD0000))
            try put(folder + "/Tube_sc.pkg", pack.part(0xD0000, 0x20000))
        }
        try write("PS5")
        let found = try find("PS5")
        XCTAssertEqual(1, found.count)
        let backup = found[0]
        XCTAssertEqual(["Tube.pkg", "Tube_sc.pkg"], backup.files.map(\.name))
        XCTAssertEqual("Tube", backup.stem)
        XCTAssertEqual("PPSA54321", backup.info?.id)
        XCTAssertEqual(0xF0000, backup.size)
        XCTAssertEqual("2 files", try scan("PS5").first?.details().first { $0.label == "Files" }?.value)
        let run = RenameRun(found: found, titles: nil)
        run.prepare("{Id}")
        XCTAssertEqual(1, run.run(RenameHistory(folder: try temporaryFolder()), "PS5", Operation()).renamed)
        XCTAssertEqual(["PPSA54321.pkg", "PPSA54321_sc.pkg"], try root.folderAt("PS5").list().map(\.name).sorted())

        // A complete package has nothing to do with the last part next to it, and with numbered parts it is another package.
        try write("other")
        try put("other/Tube.pkg", pack)
        XCTAssertEqual(["Tube.pkg", "Tube_sc.pkg"], try find("other").map(\.path).sorted())
        try write("usual")
        try put("usual/Tube_0.pkg", pack.part(0, 0xD0000))
        XCTAssertEqual(["Tube.pkg", "Tube_sc.pkg"], try find("usual").map(\.path).sorted())
    }

    func testReadsTheFilesAndTracksOfASheet() throws {
        for name in ["a.bin", "b.bin"] { try put("CD/" + name, bytes(2352 * 200)) }
        let lines = [
            "FILE a.bin BINARY", "TRACK 01 MODE1/2352", "INDEX 01 00:00:00", "TRACK 02 AUDIO", "INDEX 01 00:01:00",
            "FILE b.bin BINARY", "TRACK 03 AUDIO", "INDEX 01 00:00:00",
        ]
        let sheet = try put("CD/a.cue", lines.joined(separator: "\r\n").utf8Bytes)
        let content = try formats.readSheet(sheet, near("CD"))
        XCTAssertEqual(["a.bin 1", "b.bin 3"], content.files.map { "\($0.file.name) \($0.track)" })
        XCTAssertEqual(3, content.trackCount)
        XCTAssertTrue(content.hasData)
        let audio = try put("CD/audio.cue", "FILE b.bin BINARY\r\nTRACK 01 AUDIO\r\nINDEX 01 00:00:00\r\n".utf8Bytes)
        XCTAssertFalse(try formats.readSheet(audio, near("CD")).hasData)
        // Without the folder nobody can say where the tracks are.
        XCTAssertFalse(userMessage { try formats.openDisc(sheet, nil) }.isEmpty)
    }

    func testFindsTheFilesOfDiscsAndSplitImages() throws {
        try SampleTree.extract("library/tree.zip", root)
        try use(formats.openDisc(root.diskFile("PS3/split.iso.0"), near("PS3"))) { disc in
            XCTAssertTrue(try disc.hasFile("PS3_GAME/PARAM.SFO"))
            XCTAssertFalse(try disc.hasFile("PS3_GAME/NOTHING"))
            XCTAssertEqual("icon of the disc", try disc.readFile("PS3_GAME/ICON0.PNG", 100)?.text())
            XCTAssertNil(try disc.readFile("PS3_GAME/ICON0.PNG", 5))
            XCTAssertNil(try disc.readFile("PS3_GAME", 100))
            XCTAssertEqual(0, try disc.missingBytes)
            XCTAssertNil(try disc.titleId)
        }
        XCTAssertEqual(3 * 2048, try use(formats.openDisc(root.diskFile("PS3/cut.iso"), nil)) { try $0.missingBytes })
        XCTAssertEqual(.ps3Iso, formats.kindOf(root.diskFile("PS3/split.iso.0"), try near("PS3")))
        // The first part alone does not have the folders of the disc.
        XCTAssertEqual(.otherIso, formats.kindOf(root.diskFile("PS3/split.iso.0"), nil))
        XCTAssertEqual(.unknown, formats.kindOf(root.diskFile("PS3/gone.iso.1"), try near("PS3")))
        XCTAssertEqual(.unknown, formats.kindOf(root.diskFile("PS3/gone.iso"), try near("PS3")))
        try use(formats.openDisc(root.diskFile("PS2/packed.cso"), nil)) {
            XCTAssertEqual("SLES-50003", try $0.titleId)
            XCTAssertTrue(try $0.isPs2)
        }
        XCTAssertEqual("SLES-99997", try formats.findDiscId(root.diskFile("PS1/boot line.bin"), nil, false, nil))
        // The message names the reason, not the missing folder.
        XCTAssertTrue(userMessage { try formats.openDisc(root.diskFile("PS3/split.iso.7"), near("PS1")) }.contains("split.iso.7"))
    }

    func testReadsDiscsInTheOldDaxFormat() throws {
        try SampleTree.extract("library/tree.zip", root)
        let disc = try root.diskFile("PSP/umd.iso").readAll()
        let blocks = disc.chunked(0x2000).map { Zlib.pack($0) }
        var head = "DAX\0".utf8Bytes + bytes(0x1C + blocks.count * 6)
        head.putI32le(4, disc.count)
        var place = head.count
        for (i, block) in blocks.enumerated() {
            head.putI32le(0x20 + i * 4, place)
            head.putU16le(0x20 + blocks.count * 4 + i * 2, block.count)
            place += block.count
        }
        try put("DAX/umd.dax", head + blocks.flatMap { $0 })
        try put("DAX/damaged.dax", "nothing".utf8Bytes)
        let found = Dictionary(uniqueKeysWithValues: try find("DAX").map { ($0.name, $0) })
        XCTAssertEqual(["ULES00123", "GAME: One Two"], found["umd.dax"]?.info.map { [$0.id, $0.title] })
        XCTAssertEqual(true, found["damaged.dax"]?.problem?.hasPrefix("damaged.dax is not a readable disc image."))
        let entries = try scan("DAX")
        XCTAssertEqual([["GAME: One Two", "DAX", "Games"]], entries.map { [$0.title, $0.format, $0.group] })
        XCTAssertEqual("icon of the UMD", try LibraryScanner().readIcon(entries[0])?.text())
    }

    func testDamagedFilesNeverEndInAWrongKindOfError() throws {
        try SampleTree.extract("library/tree.zip", root)
        var samples: [(name: String, data: [UInt8])] = try ["ps3", "ps4", "ps5", "psp", "vita", "debug"].map { ($0 + ".pkg", try SampleTree.packageOf($0)) }
        for path in ["PSP/GAME/My Tool/EBOOT.PBP", "PSP/umd.iso", "PSP/umd.cso", "Vita/tool.vpk", "PS3/install.iso"] {
            samples.append((path.substringAfterLast("/"), try root.diskFile(path).readAll()))
        }
        var random = JavaRandom(17)
        var results: [Bool] = []
        for (name, data) in samples {
            let kind: FileKind = name.hasSuffix(".vpk") ? .archive : formats.kindOf(try put("Damaged/" + name, data), nil)
            // Most numbers stand at the start of the files.
            let head = min(data.count, 0x3000)
            for round in 0..<60 {
                var changed = data
                switch round {
                case 0..<6: changed = data.count > round * 41 + 3 ? data.part(0, round * 41 + 3) : data + bytes(round * 41 + 3 - data.count)
                case 6..<12: changed = data.part(0, data.count / 13 * (round - 5))
                default: for _ in 0..<(1 + round % 5) { changed[random.nextInt(round % 3 == 0 ? data.count : head)] = UInt8(truncatingIfNeeded: random.nextInt()) }
                }
                let file = try put("Damaged/" + name, changed)
                let near = try near("Damaged")
                _ = formats.kindOf(file, near)
                results.append(isReadable(name, round) { _ = try formats.readPackage(file, kind, near) })
                results.append(isReadable(name, round) { _ = try formats.readIcon(file, kind, nil) })
                results.append(isReadable(name, round) {
                    try use(formats.openDisc(file, nil)) {
                        _ = try $0.missingBytes
                        _ = try BackupInfo.ofDisc($0) { _, _ in nil }
                    }
                })
            }
            try put("Damaged/" + name, data.part(0, data.count / 2))
        }
        // Some changes hit places that nobody reads.
        XCTAssertTrue(results.filter { $0 }.count > 100 && results.filter { !$0 }.count > 100)
        XCTAssertFalse(try find("Damaged").isEmpty)
        XCTAssertLessThan(try scan("Damaged").count, samples.count)
    }

    /// True when the file can still be read. Damaged files only have two kinds of errors.
    private func isReadable(_ name: String, _ round: Int, _ read: () throws -> Void) -> Bool {
        do {
            try read()
            return true
        } catch {
            XCTAssertTrue(error is UserException || error is IOException, "\(name) in round \(round): \(error)")
            return false
        }
    }

    func testGivesFoldersOfGamesToNobodyElse() throws {
        let folder = try root.folder("empty")
        userMessage { try formats.readPackage(folder, .otherFolder, nil) }
        XCTAssertNil(try formats.readIcon(folder, .otherFolder, nil))
        XCTAssertEqual(.otherFolder, formats.kindOf(folder, nil))
        XCTAssertTrue(try find("empty").isEmpty)
    }

    func testReadsTheTitleOfAScript() {
        XCTAssertEqual("My Tool", GameFolder.titleOfScript("return { mainText : \"My Tool\", x: 1 }"))
        XCTAssertEqual("It's", GameFolder.titleOfScript("mainText:`It's`"))
        XCTAssertEqual("", GameFolder.titleOfScript("mainText: title"))
    }
}
