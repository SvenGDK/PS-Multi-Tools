import XCTest
@testable import Core

/// Images with files over 4 GB and with very many files. Nothing of them is on a drive.
final class LargeImageTests: XCTestCase {
    private func head(_ game: StorageFolder) throws -> [UInt8] {
        var head: [UInt8] = []
        try Ps3IsoBuilder.read(game, Operation()).writeHead { head += $0 }
        return head
    }

    /// An image whose files only have zeros.
    private func image(_ head: [UInt8], _ size: Int) throws -> Ps3Iso { try Ps3Iso.open("image.iso", JoinedSource([MemorySource(head), Zeros.source(size - head.count)])) }

    private func gameWithParameters() throws -> FakeGameFolder {
        let game = FakeGameFolder("game")
        game.child("PS3_GAME").add(FakeGameFile("PARAM.SFO", try Ps3Samples.resource("ps3/PARAM.SFO")))
        return game
    }

    func testWritesTheSameTablesForLargeFilesAsTheDesktopProgram() throws {
        let expected = try XCTUnwrap(Ps3Samples.expected("ps3.txt")["large.head"]).components(separatedBy: " ")
        let head = try head(Ps3Samples.fakeGame("large"))
        XCTAssertEqual(Ps3Samples.masked(head), "\(expected[0]) \(expected[1])")

        // The entries of a file with several parts belong together again.
        let image = try image(head, Int(expected[2])! * 2048)
        XCTAssertTrue(image.isComplete)
        let files = Dictionary(uniqueKeysWithValues: try image.allEntries().filter { !$0.isFolder }.map { ($0.path, $0.size) })
        XCTAssertEqual(files["PS3_GAME/USRDIR/data/two parts and more.psarc"], 8_589_935_496)
        XCTAssertEqual(files["PS3_GAME/USRDIR/split.dat"], 4 * 0x4000_0000 + 77)
        XCTAssertEqual(["less", "exact", "one more"].map { files["PS3_GAME/USRDIR/data/\($0).bin"] }, [4_294_965_247, 4_294_965_248, 4_294_965_249])
        XCTAssertEqual(files.count, 8)
    }

    func testWritesLargeImagesAndLargeFilesInParts() throws {
        let game = try gameWithParameters()
        game.child("PS3_GAME").child("USRDIR").add(FakeGameFile("big.dat", size: SplitFiles.gameFileLimit))
        let target = FakeGameFolder("target")
        let parts = try Ps3IsoBuilder.create(game, target, "Game.iso", true, Operation())
        XCTAssertEqual(parts.map(\.name), ["Game.iso.0", "Game.iso.1"])
        XCTAssertEqual(parts[0].size, SplitFiles.isoPartSize)

        // What an earlier extraction has left of the same files would be read together with the new ones.
        let usrdir = target.child("PS3_GAME").child("USRDIR")
        for old in ["big.dat", "BIG.dat.66601", "big.dat.66603", "big.dat.66604", "big.dat.66650", "other.dat.66600", "big.dat.iso.7"] {
            usrdir.add(FakeGameFile(old, size: 5))
        }
        target.child("PS3_GAME").add(FakeGameFile("PARAM.SFO.66600", size: 5))

        let image = try image(head(game), parts.reduce(0) { $0 + $1.size })
        XCTAssertEqual(try Ps3IsoTools.extract(image, target, true, Operation()), 2)
        XCTAssertEqual(usrdir.list().map { "\($0.name) \(($0 as? StorageFile)?.size ?? -1)" }.sorted(), [
            "BIG.dat.66601 5", "big.dat.66600 \(0x4000_0000)", "big.dat.66601 \(0x4000_0000)", "big.dat.66602 \(0x4000_0000)", "big.dat.66603 \(0x3FFF_0001)", "big.dat.iso.7 5",
            "other.dat.66600 5",
        ])
        XCTAssertEqual(target.child("PS3_GAME").list().map(\.name), ["USRDIR", "PARAM.SFO"])

        // Without parts the complete file takes their place.
        XCTAssertEqual(try Ps3IsoTools.extract(image, target, false, Operation()), 2)
        XCTAssertEqual(usrdir.list().map(\.name).sorted(), ["big.dat", "big.dat.iso.7", "other.dat.66600"])
    }

    /// A drive cannot store all names of a disc. Old parts are found by the names that the files have there.
    func testFindsOldPartsOfFilesThatHaveAnotherNameOnTheDrive() throws {
        let game = try gameWithParameters()
        for name in ["a:b.dat", "c:d", "c:d.66601"] { game.child("PS3_GAME").child("USR:DIR").add(FakeGameFile(name, size: 9)) }
        let target = FakeGameFolder("target")
        let place = target.child("PS3_GAME").child("USR-DIR")
        for old in ["a-b.dat.66600", "a-b.dat.66607", "c-d.66602", "other.dat.66600"] { place.add(FakeGameFile(old, size: 5)) }
        let image = try image(head(game), 1 << 20)
        for _ in 1...2 {
            XCTAssertEqual(try Ps3IsoTools.extract(image, target, true, Operation()), 4)
            // "c:d.66601" is a file of the image itself.
            XCTAssertEqual(place.list().map(\.name).sorted(), ["a-b.dat", "c-d", "c-d.66601", "other.dat.66600"])
        }
    }

    /// A disc image has at most 0xFFFFFFFF sectors.
    func testRefusesFolderThatIsTooLarge() throws {
        let game = try gameWithParameters()
        game.child("PS3_GAME").child("USRDIR").add(FakeGameFile("big.dat", size: 0x1_0000_0000 * 2048))
        let message = "The folder is too large for a disc image."
        XCTAssertEqual(userMessage { try Ps3IsoBuilder.create(game, FakeGameFolder("target"), "Game.iso", true, Operation()) }, message)
        XCTAssertEqual(userMessage { try FolderDisc.create([game], "Game", true) }, message)
    }

    func testCreatesImagesWithMoreThanHundredThousandFiles() throws {
        let game = try gameWithParameters()
        var names = ["PS3_GAME/PARAM.SFO"]
        for i in 0..<300 {
            let folder = game.child("PS3_GAME").child("USRDIR").child("part \(i % 7)").child("folder number \(i)")
            for n in 0..<400 {
                let name = "a file with a normal name \(n).dat"
                folder.add(FakeGameFile(name, size: i * n % 5000))
                names.append("PS3_GAME/USRDIR/part \(i % 7)/folder number \(i)/\(name)")
            }
        }
        let head = try head(game)
        let image = try image(head, 4 << 30)
        let files = try image.allEntries().filter { !$0.isFolder }
        XCTAssertEqual(files.map(\.path).sorted(), names.sorted())
        // All files stand one after the other, without a hole.
        var next = head.count / 2048
        for file in files.filter({ $0.size > 0 }).sortedBy(\.firstSector) {
            if file.firstSector != next { return XCTFail("\(file.path) is at \(file.firstSector) instead of \(next)") }
            next += (file.size + 2047) / 2048
        }
        XCTAssertEqual(next * 2048, image.expectedSize)
    }
}
