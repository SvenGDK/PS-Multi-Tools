import XCTest
@testable import Core

/// Creates, reads and changes images of PS3 games and compares them with the results of the desktop program.
final class Ps3IsoTests: XCTestCase {
    private var folder: DiskFolder!
    private var expected: [String: String] = [:]

    override func setUpWithError() throws {
        folder = try temporaryFolder()
        expected = try Ps3Samples.expected("ps3.txt")
    }

    func testCreatesReadsAndExtractsImagesLikeTheDesktopProgram() throws {
        for name in ["game", "packages", "many"] {
            let game = try temporaryFolder()
            try Ps3Samples.writeGame(name, game)
            XCTAssertEqual(try summary(game), expected["\(name).game"], name)

            let log = TestLog()
            let operation = Operation(onLog: log.add)
            let files = try Ps3IsoBuilder.create(game, folder, "\(name).iso", true, operation)
            XCTAssertEqual(files.map(\.name), ["\(name).iso"])
            XCTAssertEqual(short(name, log.lines), expected["\(name).log"], name)
            XCTAssertEqual(Ps3Samples.masked(try files[0].readAll()), expected["\(name).iso"], name)
            XCTAssertEqual(try summary(files[0]), expected["\(name).image"], name)

            log.clear()
            let target = try temporaryFolder()
            try use(Ps3Iso.open(files[0])) { iso in
                let entries = try iso.allEntries().map { "\($0.path)|\(Ps3Samples.word($0.isFolder))|\($0.size)|\($0.firstSector)" }.joined(separator: "\n")
                XCTAssertEqual(Ps3Samples.sha(entries.utf8Bytes), expected["\(name).entries"], name)
                let count = try Ps3IsoTools.extract(iso, target, true, operation)
                XCTAssertEqual("\(count)" + (name == "many" ? " " : "\n") + short(name, try listing(target)), expected["\(name).files"], name)
            }
            XCTAssertEqual(short(name, log.lines), expected["\(name).files.log"], name)
        }
    }

    func testChangesTheFirmwareLikeTheDesktopProgram() throws {
        let original = try createGame()
        var count = 0
        for (key, value) in expected {
            let parts = key.components(separatedBy: " ")
            if parts[0] == "patch" {
                XCTAssertEqual(try patch(original, parts[1]), value, key)
            } else if parts[0] == "patchbad" {
                var image = original
                for change in parts[2].components(separatedBy: ",") { image[Int(change.substringBefore(":"))!] = UInt8(truncatingIfNeeded: Int(change.substringAfter(":"))!) }
                XCTAssertEqual(try patch(image, "4.21"), value, key)
            } else {
                continue
            }
            count += 1
        }
        XCTAssertGreaterThan(count, 25)
    }

    func testChangesTheFirmwareInSplitImage() throws {
        let size = try XCTUnwrap(expected.keys.first { $0.hasPrefix("patchparts ") }).substringAfter(" ")
        let whole = try folder.testFile("whole.iso", createGame())
        let target = try temporaryFolder()
        let parts = try SplitFiles.splitIso(whole, target, Operation(), partSize: Int(size)!)
        try use(Ps3Iso.open(parts[0], near: Neighbours(folder: target), writable: true)) { _ = try Ps3IsoTools.patch($0, "4.21", Operation()) }
        let result = parts.map { "\($0.name) \($0.size)" }.joined(separator: "\n") + "\n" + Ps3Samples.masked(try parts.flatMap { try $0.readAll() })
        XCTAssertEqual(result, expected["patchparts \(size)"])
    }

    /// "Game.iso.00" is another name than "Game.iso.0", so a change must not hit the parts of the other image.
    func testChangesOnlyTheChosenFile() throws {
        let image = try createGame()
        let target = try temporaryFolder()
        let parts = try SplitFiles.splitIso(folder.testFile("Game.iso", image), target, Operation(), partSize: 200_000)
        let chosen = try target.testFile("Game.iso.00", image)
        let result = try use(Ps3Iso.open(chosen, near: Neighbours(folder: target), writable: true)) { iso in
            XCTAssertEqual(iso.parts.map(\.name), ["Game.iso.00"])
            return try Ps3IsoTools.patch(iso, "4.21", Operation())
        }
        XCTAssertTrue(result.parametersChanged)
        XCTAssertNotEqual(try chosen.readAll(), image)
        XCTAssertEqual(try parts.flatMap { try $0.readAll() }, image)
    }

    func testSplitsAndJoinsImagesLikeTheDesktopProgram() throws {
        let iso = try folder.testFile("Game.ISO", Ps3Samples.noise(40, 10_000))
        for size in [2048, 3000, 5000, 9999, 10_000, 20_000] {
            let target = try temporaryFolder()
            // A part of an earlier image with the same name must not stay.
            for old in [1, 2, 3, 4, 5, 6, 8] { try target.testFile("Game.ISO.\(old)", [1, 2, 3]) }
            let result = try Ps3Samples.attempt { try Ps3Samples.describe(SplitFiles.splitIso(iso, target, Operation(), partSize: size)) }
            XCTAssertEqual(result + "\n" + target.testNames.joined(separator: " "), expected["split \(size)"])
            for start in ["Game.ISO.0", "Game.ISO.1"] where target.testNames.contains(start) {
                let part = DiskFile(target.path + "/" + start)
                let joined = try Ps3Samples.attempt { try Ps3Samples.describe([SplitFiles.join(part, Neighbours(folder: target), target, "joined.iso", Operation())]) }
                XCTAssertEqual(joined, expected["join \(size) \(start)"], "\(size) \(start)")
            }
        }
        XCTAssertEqual(
            userMessage { try SplitFiles.join(iso, Neighbours(folder: folder), folder, "joined.iso", Operation()) },
            "Game.ISO has no second part. All parts have to be in the same folder.")
    }

    /// An image without a part of a file would only fail in the game, so it is not created at all. A console that reads the folder over the network does not get it, either.
    func testNamesTheMissingPartsOfFile() throws {
        let first = "! The first part of extra.dat.66601 is missing. All parts have to be in the same folder."
        let cases = [
            (["66601"], first), (["66601", "66602"], first), (["66600", "66602"], "! Part extra.dat.66601 is missing."),
            (["66600", "66601", "66699"], "! Part extra.dat.66602 is missing."),
        ]
        for (numbers, message) in cases {
            let game = try temporaryFolder()
            try Ps3Samples.writeGame("game", game)
            func put(_ place: String) throws { for number in numbers { try game.testFile("\(place)/extra.dat.\(number)", [1, 2, 3]) } }
            func create(_ name: String) throws -> String { try Ps3Samples.attempt { try Ps3IsoBuilder.create(game, folder, name, false, Operation())[0].name } }
            func share() throws -> String { try Ps3Samples.attempt { try use(FolderDisc.create([game], "Game", true)) { _ in "shared" } } }
            // The files of the update are left out anyway, and "file.iso.1" is a normal file in a game.
            try put("PS3_UPDATE")
            try game.testFile("PS3_GAME/USRDIR/video.iso.1", [1])
            XCTAssertEqual([try create("good.iso"), try share()], ["good.iso", "shared"])
            try put("PS3_GAME/USRDIR")
            XCTAssertEqual([try create("bad.iso"), try share()], [message, message])
            XCTAssertNil(try folder.find("bad.iso"))
        }
    }

    func testNamesTheMissingPartsOfImage() throws {
        let target = try temporaryFolder()
        let parts = try SplitFiles.splitIso(folder.testFile("Game.iso", createGame()), target, Operation(), partSize: 20 * 2048)
        func near() -> Neighbours { Neighbours(folder: target) }
        func join(_ part: StorageFile) throws -> String { try Ps3Samples.attempt { try SplitFiles.join(part, near(), folder, "joined.iso", Operation()).name } }
        let second = try parts[1].readAll()
        try parts[1].delete()
        for part in [parts[0], parts[2]] {
            XCTAssertEqual(try join(part), "! Part Game.iso.1 is missing.")
            XCTAssertFalse(try use(Ps3Iso.open(part, near: near())) { $0.isComplete })
        }
        XCTAssertNil(try folder.find("joined.iso"))
        // A part of an older image behind a gap does not make a complete image useless.
        try target.testFile("Game.iso.1", second)
        try target.testFile("Game.iso.99", "old".utf8Bytes)
        XCTAssertTrue(try use(Ps3Iso.open(parts[0], near: near())) { $0.isComplete })
        XCTAssertEqual(try join(parts[0]), "joined.iso")
    }

    func testKnowsTheNamesOfParts() {
        let names = [
            "a.iso", "a.iso.0", "a.ISO.1", "a.iso.12", "a.iso.123", "a.iso.", ".iso.0", "a.0", "b.66600", "b.66601", "b.666", "b.6660", "b.x.66699", "b.iso.66600",
            "b.666001", "a.iso.0.0", "66600", ".66600", "a.iso.00", "a.iso.01", "",
        ]
        let result = names.map { "\($0):\(Ps3Samples.word(SplitFiles.isPart($0))),\(Ps3Samples.word(SplitFiles.isLaterPart($0))),\(SplitFiles.joinedName($0))" }
        XCTAssertEqual(result.joined(separator: "|"), expected["parts"])
    }

    func testSuggestsNamesForImages() {
        let titles = [
            "Test Game: The \"Best\" / Of <All>", "", "   ", "日本", "Ünïcodé ÄÖ", "a\\b|c*d?e", "A very long title with more than thirty two letters",
            "tab\tand  spaces ", "™ Trade",
        ]
        let ids = ["", "ABC", "BLES-01234", "BLES0"]
        XCTAssertEqual((titles.map { Ps3GameFolder.isoName($0, "BLES01234") } + ids.map { Ps3GameFolder.isoName("x", $0) }).joined(separator: "|"), expected["isonames"])
    }

    func testTellsWhenAnImageIsIncomplete() throws {
        let original = try createGame()
        let cuts = expected.filter { $0.key.hasPrefix("cut ") }
        XCTAssertFalse(cuts.isEmpty)
        for (key, value) in cuts {
            let file = try folder.testFile("damaged.iso", Array(original.prefix(Int(key.substringAfter(" "))!)))
            let result = try Ps3Samples.attempt {
                try use(Ps3Iso.open(file)) { iso in
                    let state = "\(Ps3Samples.word(iso.isPs3)) \(Ps3Samples.word(iso.isComplete)) \(iso.expectedSize) \(Ps3Samples.word(iso.isEncrypted))"
                    return "\(state) \(try iso.readTitle()) \(try iso.allEntries().count)"
                }
            }
            XCTAssertEqual(result, value, key)
        }
    }

    /// The image that the desktop program has changed for its results. Its random bytes are different.
    private func createGame() throws -> [UInt8] {
        let game = try temporaryFolder()
        try Ps3Samples.writeGame("game", game)
        return try Ps3IsoBuilder.create(game, folder, "original.iso", false, Operation())[0].readAll()
    }

    private func patch(_ image: [UInt8], _ version: String) throws -> String {
        let file = try folder.testFile("patched.iso", image)
        let log = TestLog()
        let result = try Ps3Samples.attempt {
            try use(Ps3Iso.open(file, writable: true)) { iso in
                let result = try Ps3IsoTools.patch(iso, version, Operation(onLog: log.add))
                return "\(Ps3Samples.word(result.parametersChanged)) \(result.programs.joined(separator: ","))"
            }
        }
        return result + "\n" + Ps3Samples.masked(try file.readAll()) + "\n" + log.lines.joined(separator: "\n")
    }

    private func summary(_ entry: StorageEntry) throws -> String {
        try Ps3Samples.attempt {
            guard let game = try Ps3GameSummary.read(entry) else { return "null" }
            let cover = game.cover.map { String(Ps3Samples.sha($0).prefix(12)) } ?? "null"
            return [
                game.title, game.titleId, game.firmware, String(game.size), Ps3Samples.word(game.isEncrypted), cover, game.description,
                Ps3GameFolder.isoName(game.title, game.titleId),
            ].joined(separator: "|")
        }
    }

    private func listing(_ root: DiskFolder) throws -> [String] {
        try root.testTree().map { path, file in try path + (file.map { "|\($0.size)|\(Ps3Samples.sha(try $0.readAll()).prefix(12))" } ?? "|folder") }
    }

    /// Long lists are compared by their checksum.
    private func short(_ name: String, _ lines: [String]) -> String {
        let text = lines.joined(separator: "\n")
        return name == "many" ? Ps3Samples.sha(text.utf8Bytes) : text
    }
}
