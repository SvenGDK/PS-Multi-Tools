import XCTest
@testable import Core

final class Ps3IsoJobsTests: XCTestCase {
    private var folder: DiskFolder!

    override func setUpWithError() throws { folder = try temporaryFolder() }

    private func gameFolder() throws -> DiskFolder {
        let game = try temporaryFolder()
        try Ps3Samples.writeGame("game", game)
        return game
    }

    private func createGame() throws -> DiskFile { try XCTUnwrap(Ps3IsoBuilder.create(gameFolder(), folder, "original.iso", false, Operation())[0] as? DiskFile) }

    func testCreatesExtractsAndPatchesGame() throws {
        let game = try gameFolder()
        let summary = try Ps3IsoJobs.readGame(game)
        let name = Ps3IsoJobs.imageName(summary)
        XCTAssertEqual(name, "Test Game_ The _Unicode_ Edition-BLES-01234.iso")
        let created = try Ps3IsoJobs.create(game, folder, name, false, Operation())
        XCTAssertEqual(created.message, "The ISO file was created.")
        let image = try XCTUnwrap(created.files.first as? DiskFile)

        let target = try folder.folder(Ps3IsoJobs.folderName(image.name))
        XCTAssertNil(try Ps3IsoJobs.questionBeforeExtracting(target))
        let extracted = try Ps3IsoJobs.extract(image, .none, target, true, Operation())
        XCTAssertEqual(extracted.message, "82 files were extracted.")
        XCTAssertFalse(extracted.isWarning)
        XCTAssertEqual(try Ps3IsoJobs.questionBeforeExtracting(target), "\(target.location) already contains files. Files with the same name are replaced.")

        let log = TestLog()
        let patched = try Ps3IsoJobs.patch(image, .none, "4.21", Operation(onLog: log.add))
        XCTAssertEqual(patched.message, "The game asks for firmware 4.21 now. 2 programs were changed.")
        XCTAssertEqual(log.lines.suffix(2), ["Changed PS3_GAME/USRDIR/EBOOT.BIN", "Changed PS3_GAME/USRDIR/lib.sprx"])
        XCTAssertEqual(patched.files.map(\.identity), [image.identity])
        XCTAssertEqual(try Ps3IsoJobs.patch(image, .none, "4.21", Operation()).message, "Nothing had to be changed. The game already starts on firmware 4.21.")
        XCTAssertEqual(try Ps3IsoJobs.readGame(image).firmware, "4.21")
    }

    func testWarnsAfterExtractingEncryptedImage() throws {
        let image = try createGame()
        let position = try use(Ps3Iso.open(image)) { try XCTUnwrap($0.find("PS3_GAME/USRDIR/EBOOT.BIN")).firstSector * 2048 }
        try use(image.edit()) { try $0.write(position, bytes(4)) }
        let result = try Ps3IsoJobs.extract(image, .none, temporaryFolder(), false, Operation())
        XCTAssertEqual(result.message, "82 files were extracted. The image is encrypted, so the game files cannot be used until the image is decrypted.")
        XCTAssertTrue(result.isWarning)
        XCTAssertEqual(userMessage { try Ps3IsoJobs.patch(image, .none, "4.21", Operation()) }, "The image is encrypted. Decrypt it first, then change the firmware version.")
        XCTAssertEqual(
            try Ps3IsoJobs.findKey(image, Neighbours(folder: folder)).text, "No key was found for BLES01234. Enter it, or choose the .dkey file that belongs to this disc.")
        let file = try folder.testFile("original.dkey", "00112233445566778899AABBCCDDEEFF".utf8Bytes)
        let (key, text) = try Ps3IsoJobs.findKey(image, Neighbours(folder: folder))
        XCTAssertEqual(key?.key, "00112233445566778899AABBCCDDEEFF")
        XCTAssertEqual(text, "Found in \(file.path).")
    }

    func testJoinsPartsAndNeedsToKnowTheirFolder() throws {
        let image = try createGame().readAll()
        let parts = try temporaryFolder()
        let first = try parts.testFile("Game.iso.0", image.part(0, 100_000))
        let second = try parts.testFile("Game.iso.1", image.part(100_000, image.count - 100_000))
        let near = Neighbours(folder: parts)
        XCTAssertEqual(try Ps3IsoJobs.readGame(first, near: near).titleId, "BLES01234")
        let result = try Ps3IsoJobs.join(first, near, folder, SplitFiles.joinedName(first.name), Operation())
        XCTAssertEqual(result.message, "The parts were joined.")
        XCTAssertEqual(try XCTUnwrap(result.files.first as? DiskFile).readAll(), image)
        // The two files can also be chosen together.
        XCTAssertEqual(try Ps3IsoJobs.readGame(second, near: Neighbours(files: [second, first])).titleId, "BLES01234")

        XCTAssertThrowsError(try Ps3IsoJobs.readGame(first)) { error in
            let missing = error as? MissingFilesException
            XCTAssertEqual(missing?.message, "The app cannot see the files next to Game.iso.0. Choose its folder, or choose all files that belong together.")
            XCTAssertEqual(missing?.names, ["Game.iso.1"])
        }
        XCTAssertThrowsError(try Ps3IsoJobs.readGame(second)) { XCTAssertEqual(($0 as? MissingFilesException)?.names, ["Game.iso.0"]) }
        XCTAssertEqual(
            userMessage { try SplitFiles.join(first, near, parts, "game.iso.1", Operation()) },
            "The new files would have the same names as the source files. Choose another name or folder.")
        XCTAssertEqual(try Ps3IsoJobs.questionBeforeSplitting(parts, "Game.iso"), "Game.iso.0 is already in \(parts.path). The parts will be written again.")
        XCTAssertNil(try Ps3IsoJobs.questionBeforeSplitting(folder, "Game.iso"))
    }

    func testChoosesTheTaskForFile() throws {
        let part = try folder.testFile("Game.iso.0", [])
        let iso = try folder.testFile("Game.iso", [])
        XCTAssertEqual(Ps3IsoJobs.taskFor(folder, .patch), .create)
        XCTAssertEqual(Ps3IsoJobs.taskFor(part, .patch), .join)
        XCTAssertEqual(Ps3IsoJobs.taskFor(iso, .create), .extract)
        XCTAssertEqual(Ps3IsoJobs.taskFor(iso, .join), .extract)
        XCTAssertEqual(Ps3IsoJobs.taskFor(iso, .decrypt), .decrypt)
        XCTAssertEqual(userMessage { try Ps3IsoJobs.readGame(folder) }, "This folder is not a disc game. Choose the folder that contains PS3_GAME.")
        XCTAssertEqual(userMessage { try Ps3IsoJobs.readGame(iso) }, "Game.iso is not a readable disc image. It has no ISO 9660 file system.")
        XCTAssertEqual(userMessage { try Ps3IsoJobs.readGame(folder.testFile("ps1.iso", Ps3Samples.resource("ps1.iso.gz"))) }, "This is not a PS3 disc image.")
        XCTAssertEqual(Ps3IsoTask.allCases.map(\.label), ["Create", "Extract", "Patch", "Split", "Join", "Decrypt"])
        XCTAssertEqual(Ps3IsoTask.join.action, "Join parts")
    }

    func testLeavesNothingBehindWhenItIsCancelled() throws {
        let game = try gameFolder()
        let target = try temporaryFolder()
        // Stops in the middle, when the third file is logged.
        let log = TestLog()
        let current = Atomic<Operation?>(nil)
        let operation = Operation {
            log.add($0)
            if log.lines.count == 3 { current.value?.cancel() }
        }
        current.value = operation
        assertThrows(CancellationException.self) { try Ps3IsoJobs.create(game, target, "Game.iso", false, operation) }
        XCTAssertEqual(target.testNames, [])
        let cancelled = Operation()
        cancelled.cancel()
        assertThrows(CancellationException.self) { try Ps3IsoJobs.patch(createGame(), .none, "4.21", cancelled) }
    }

    func testRefusesFoldersWithoutTitleIdAndNamesThatAreTooLong() throws {
        let game = try temporaryFolder()
        func message() -> String { userMessage { try Ps3IsoJobs.create(game, folder, "x.iso", false, Operation()) } }
        XCTAssertEqual(message(), "\(game.path) is not a disc game. Choose the folder that contains PS3_GAME with the file PARAM.SFO.")
        try game.testFile("PS3_GAME/PARAM.SFO", Ps3Samples.resource("ps3/PARAM.SFO"))
        let name = String(repeating: "n", count: 110)
        try game.testFile("PS3_GAME/\(name)", [1])
        XCTAssertEqual(message(), "The name \(name) is too long for a disc image. At most about 100 characters are possible.")
        XCTAssertEqual(folder.testNames, [])
    }
}
