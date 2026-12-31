import XCTest
@testable import Core

/// The parts of a file become one file on the disc, and all other files stay as they are. Nothing gets lost without a word.
final class Ps3SplitFilesTests: XCTestCase {
    private var folder: DiskFolder!

    override func setUpWithError() throws { folder = try temporaryFolder() }

    private let sizes = [
        "a.66600": 10, "a.66601": 11, "a.66602": 12, "whole": 5, "whole.66600": 31, "whole.66602": 32, "done": 6, "done.66603": 33, "Mixed.66600": 41, "mixed.66601": 42,
        "single.66600": 51, "image.iso.0": 61, "image.iso.2": 62, "image.iso.66600": 63, "image.iso.66605": 64, "other.iso.3": 65, "normal.dat": 7, "zero.66600": 0,
        "zero.66601": 1, "place.66600": 34, "UPPER": 8, "Upper.66600": 35,
    ]

    /// The names on the disc and their sizes.
    private let wanted = [
        "a": 33, "whole": 5, "whole.66600": 31, "whole.66602": 32, "done": 6, "done.66603": 33, "Mixed": 83, "single": 51, "image.iso.0": 61, "image.iso.2": 62,
        "image.iso.66600": 63, "image.iso.66605": 64, "other.iso.3": 65, "normal.dat": 7, "zero": 1, "place.66600": 34, "UPPER": 8, "Upper.66600": 35,
    ]

    private func createGame() throws -> DiskFolder {
        let game = try folder.testFolder("game")
        try game.testFile("PS3_GAME/PARAM.SFO", Ps3Samples.resource("ps3/PARAM.SFO"))
        for (name, size) in sizes { try game.testFile("PS3_GAME/USRDIR/\(name)", noise(size, seed: UInt64(size + 1))) }
        // A folder and a file with the same name are not possible on a disc, either.
        try game.testFile("PS3_GAME/USRDIR/place/file", [1])
        return game
    }

    private func check(_ image: Ps3Iso, _ game: DiskFolder) throws {
        let files = try image.allEntries().filter { !$0.isFolder && $0.path.substringBeforeLast("/") == "PS3_GAME/USRDIR" }
        XCTAssertEqual(Dictionary(uniqueKeysWithValues: files.map { ($0.name, $0.size) }), wanted)
        // All bytes of the folder are in the image.
        XCTAssertEqual(files.reduce(0) { $0 + $1.size }, sizes.values.reduce(0, +))
        func bytesOf(_ names: String...) throws -> [UInt8] { try names.flatMap { try XCTUnwrap(game.fileAt("PS3_GAME/USRDIR/" + $0)).readAll() } }
        XCTAssertEqual(try image.readFile("PS3_GAME/USRDIR/a"), try bytesOf("a.66600", "a.66601", "a.66602"))
        XCTAssertEqual(try image.readFile("PS3_GAME/USRDIR/whole.66602"), try bytesOf("whole.66602"))
        XCTAssertEqual(try image.readFile("PS3_GAME/USRDIR/Mixed"), try bytesOf("Mixed.66600", "mixed.66601"))
        XCTAssertEqual(try image.readFile("PS3_GAME/USRDIR/whole"), try bytesOf("whole"))
    }

    func testImageHasEveryPart() throws {
        let game = try createGame()
        let file = try Ps3IsoBuilder.create(game, folder, "game.iso", false, Operation())[0]
        let target = try temporaryFolder()
        try use(Ps3Iso.open(file)) { iso in
            try check(iso, game)
            // The second time the files are there already. Those of the image stay, and parts of an earlier image go.
            let count = try Ps3IsoTools.extract(iso, target, true, Operation())
            let names = try target.testTree().map(\.path)
            XCTAssertEqual(names.filter { $0.hasPrefix("PS3_GAME/USRDIR/") }.map { String($0.dropFirst(16)) }.sorted(), (wanted.keys + ["place", "place/file"]).sorted())
            try target.testFile("PS3_GAME/USRDIR/a.66603", [1])
            try target.testFile("PS3_GAME/USRDIR/NORMAL.DAT.66600", [1])
            // Files that have nothing to do with the image stay, and so do folders with the name of an old part.
            let others = ["PS3_GAME/USRDIR/mine.dat.66600", "other/normal.dat.66600", "PS3_GAME/USRDIR/a.66604/file"]
            for other in others { try target.testFile(other, [1]) }
            XCTAssertEqual(try Ps3IsoTools.extract(iso, target, true, Operation()), count)
            XCTAssertEqual(try target.testTree().map(\.path).sorted(), (names + others + ["other", "PS3_GAME/USRDIR/a.66604"]).sorted())
        }
    }

    func testFolderDiscHasEveryPart() throws {
        let game = try createGame()
        try use(Ps3Iso.open("game", FolderDisc.create([game], "game", true))) { try check($0, game) }
        // A plain data disc has the same files.
        try use(Ps3Iso.open("game", FolderDisc.create([game], "game", false))) { try check($0, game) }
    }

    func testJoinsTheFilesOfFolder() throws {
        func files(_ names: [String]) throws -> [StorageFile] { try names.map { try folder.testFile($0, []) } }
        let joined = try SplitFiles.joinParts(files(sizes.keys.sorted()) + [folder.testFolder("place")])
        XCTAssertEqual(joined.first { $0.name == "a" }?.parts.map(\.name), ["a.66600", "a.66601", "a.66602"])
        XCTAssertEqual(joined.map(\.name).sorted(), wanted.keys.sorted())
        XCTAssertEqual(joined.flatMap { $0.parts.map(\.name) }.sorted(), sizes.keys.sorted())
        XCTAssertEqual(try SplitFiles.joinParts([]).count, 0)

        let broken = try files(["b.66600", "b.66602", "c.66601", "normal.dat"])
        XCTAssertEqual(userMessage { try SplitFiles.joinParts(broken) }, "Part b.66601 is missing.")
        XCTAssertEqual(userMessage { try SplitFiles.joinParts(Array(broken[2...])) }, "The first part of c.66601 is missing. All parts have to be in the same folder.")
        // The disc only has space for the names of the update, so its files do not have to be complete.
        XCTAssertEqual(try SplitFiles.joinParts(broken, isLeftOut: true).map(\.name), ["b", "normal.dat"])
    }

    func testNamesThePartThatIsMissing() throws {
        for name in ["game.iso.0", "game.iso.1", "game.iso.3", "data.66600", "data.66601", "data.66603", "late.66602"] { try folder.testFile(name, bytes(100)) }
        let near = Neighbours(folder: folder)
        func missing(_ name: String, _ action: (StorageFile) throws -> Void) -> String {
            do {
                try action(DiskFile(folder.path + "/" + name))
                return "nothing"
            } catch {
                guard let error = error as? MissingFilesException else { return "\(error)" }
                return error.names.joined(separator: ",") + ": " + error.message
            }
        }
        let gaps = ["game.iso.1": "game.iso.2", "game.iso.3": "game.iso.2", "data.66600": "data.66602", "data.66603": "data.66602"]
        for (name, gap) in gaps {
            let text = "\(gap): Part \(gap) is missing."
            XCTAssertEqual(missing(name) { _ = try SplitFiles.partsOf($0, near: near, withoutGap: true) }, text)
            XCTAssertEqual(missing(name) { _ = try SplitFiles.join($0, near, self.folder, "joined", Operation()) }, text)
            // An image tells itself that it is incomplete.
            XCTAssertEqual(try SplitFiles.partsOf(DiskFile(folder.path + "/" + name), near: near).count, 2)
        }
        for withoutGap in [true, false] {
            XCTAssertEqual(
                missing("late.66602") { _ = try SplitFiles.partsOf($0, near: near, withoutGap: withoutGap) },
                "late.66600: The first part of late.66602 is missing. All parts have to be in the same folder.")
        }
        XCTAssertFalse(folder.testNames.contains("joined"))
    }

    func testJoinsAnImageThatIsCompleteWithoutTheRest() throws {
        // A new image has replaced a larger one, which left a part behind.
        let image = Ps3DiscSamples.discWithProgram(sectors: 60, program: 45)
        func join(_ sectors: Int) throws -> StorageFile {
            var data = image
            data.putI32le(16 * 2048 + 80, sectors)
            let first = try folder.testFile("game.iso.0", data.part(0, 70_000))
            try folder.testFile("game.iso.1", data.part(70_000, data.count - 70_000))
            return try SplitFiles.join(first, Neighbours(folder: folder), folder, "game.iso", Operation())
        }
        try folder.testFile("game.iso.4", bytes(10))
        XCTAssertEqual(try join(60).size, image.count)
        // The file system says that something is missing, or nothing at all.
        for sectors in [61, 90, 0] { XCTAssertEqual(userMessage { try join(sectors) }, "Part game.iso.2 is missing.", "\(sectors)") }
        // Without a file system nothing tells whether the parts are complete.
        try folder.testFile("other.iso.0", bytes(70_000))
        try folder.testFile("other.iso.2", bytes(10))
        let other = DiskFile(folder.path + "/other.iso.0")
        XCTAssertEqual(userMessage { try SplitFiles.join(other, Neighbours(folder: self.folder), self.folder, "other.iso", Operation()) }, "Part other.iso.1 is missing.")
        // Without a part behind the gap nobody can tell what is missing, so the parts are joined.
        try FileManager.default.removeItem(atPath: folder.path + "/game.iso.4")
        XCTAssertEqual(try join(90).size, image.count)
    }

    /// "game.iso.00" is another name than "game.iso.0", so it has nothing to do with these parts.
    func testNameWithAnotherNumberOfDigitsIsFileOfItsOwn() throws {
        for (name, size) in [("game.iso.0", 3), ("game.iso.1", 2), ("game.iso.00", 4), ("game.iso.01", 5)] { try folder.testFile(name, bytes(size)) }
        func parts(_ name: String) throws -> [String] { try SplitFiles.partsOf(DiskFile(folder.path + "/" + name), near: Neighbours(folder: folder)).map(\.name) }
        XCTAssertEqual(try parts("game.iso.00"), ["game.iso.00"])
        XCTAssertEqual(try parts("game.iso.01"), ["game.iso.01"])
        XCTAssertEqual(try parts("game.iso.1"), ["game.iso.0", "game.iso.1"])
        // Such a file needs no others, also when nothing is known about its folder.
        XCTAssertEqual(try SplitFiles.partsOf(DiskFile(folder.path + "/game.iso.00")).count, 1)
    }

    /// Several scripts have digits of their own.
    func testOnlyUsualDigitsCountParts() {
        for name in ["game.iso.\u{663}", "game.iso.1\u{663}", "game.iso.\u{663}1", "game.iso.\u{FF11}", "data.666\u{660}\u{661}", "data.666\u{660}1", "data.\u{666}6600"] {
            XCTAssertFalse(SplitFiles.isPart(name), name)
            XCTAssertEqual(SplitFiles.joinedName(name), name)
        }
    }

    func testSplittingNeverDeletesFolder() throws {
        let iso = try folder.testFile("game.iso", bytes(5000))
        let target = try folder.testFolder("target")
        try target.testFile("game.iso.2/precious.txt", [1])
        let parts = try SplitFiles.splitIso(iso, target, Operation(), partSize: 3000)
        XCTAssertEqual(parts.map(\.name), ["game.iso.0", "game.iso.1"])
        XCTAssertEqual(try target.fileAt("game.iso.2/precious.txt")?.size, 1)
    }

    func testWritesTheTimesOfDisc() {
        func time(_ milliseconds: Int) -> String {
            let time = DiscTime(milliseconds: milliseconds)
            return time.record.map { String($0) }.joined(separator: " ") + " " + time.digits
        }
        XCTAssertEqual(time(0), "70 1 1 0 0 0 0 1970010100000000")
        XCTAssertEqual(time(1_580_702_706_999), "120 2 3 4 5 6 0 2020020304050600")
        XCTAssertEqual(time(951_782_400_000), "100 2 29 0 0 0 0 2000022900000000")
        XCTAssertEqual(time(951_868_799_000), "100 2 29 23 59 59 0 2000022923595900")
        XCTAssertEqual(time(4_107_542_400_000), "200 3 1 0 0 0 0 2100030100000000")
        XCTAssertEqual(time(-1), "69 12 31 23 59 59 0 1969123123595900")
        XCTAssertEqual(time(253_402_300_799_000), "255 12 31 23 59 59 0 9999123123595900")
    }
}
