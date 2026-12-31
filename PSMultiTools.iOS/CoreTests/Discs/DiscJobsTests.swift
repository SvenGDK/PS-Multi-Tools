import XCTest
@testable import Core

/// The tasks of the pages for disc images: names, questions, results in words and errors.
final class DiscJobsTests: XCTestCase {
    private var temporary: DiskFolder!
    private var source: DiskFolder!
    private var target: DiskFolder!

    override func setUpWithError() throws {
        temporary = try temporaryFolder()
        source = try temporary.newFolder("source")
        target = try temporary.newFolder("target")
    }

    /// A game with one data track and two sound tracks in their own files.
    private func game(_ name: String = "Game") throws -> DiskFile {
        try source.with("\(name) (Track 1).bin", DiscSamples.raw(DiscSamples.mixed(1, 300 * 2048), 2))
        try source.with("\(name) (Track 2).bin", DiscSamples.noise(2, 200 * 2352))
        try source.with("\(name) (Track 3).bin", DiscSamples.noise(3, 90 * 2352))
        let text = "FILE \"\(name) (Track 1).bin\" BINARY\n  TRACK 01 MODE2/2352\n    INDEX 01 00:00:00\n"
            + "FILE \"\(name) (Track 2).bin\" BINARY\n  TRACK 02 AUDIO\n    INDEX 00 00:00:00\n    INDEX 01 00:02:00\n"
            + "FILE \"\(name) (Track 3).bin\" BINARY\n  TRACK 03 AUDIO\n    INDEX 01 00:00:00\n"
        return try source.with("\(name).cue", text.utf8Bytes)
    }

    private func job(_ file: StorageFile) -> DiscConvertJob { DiscConvertJob(source: file, near: Neighbours(folder: source), folder: target) }

    // MARK: Disc images

    func testWritesTracksIntoFilesAndKeepsExistingOnesWhenWanted() throws {
        let converter = DiscConverter(task: .export)
        let jobs = [job(try game())]
        XCTAssertNil(try converter.existing(jobs, Operation()))
        let result = try converter.run(jobs, Operation())
        XCTAssertEqual(result.message, "The tracks were written.")
        XCTAssertEqual(result.files.map(\.name), ["Game01.iso", "Game02.wav", "Game03.wav"])
        XCTAssertEqual(try converter.existing(jobs, Operation())?.question, "3 files with these names already exist, for example Game01.iso.")
        try target.remove("Game01.iso")
        try target.remove("Game03.wav")
        XCTAssertEqual(try converter.existing(jobs, Operation())?.question, "Game02.wav is already in \(target.location).")

        _ = try converter.run(jobs, Operation(), keepBoth: true)
        XCTAssertEqual(try target.paths(), ["Game (2)01.iso", "Game (2)02.wav", "Game (2)03.wav", "Game02.wav"])
        _ = try converter.run(jobs, Operation())
        XCTAssertEqual(try target.paths().count, 6)
        let onlySound = try DiscConverter(task: .export, data: .none, audio: .cdr).run(jobs, Operation())
        XCTAssertEqual(onlySound.files.map(\.name), ["Game02.cdr", "Game03.cdr"])
        XCTAssertEqual(userMessage { try DiscConverter(task: .export, data: .none, audio: .none).run(jobs, Operation()) }, "Choose at least one kind of tracks.")
    }

    func testMergesTracksAndSplitsThemAgain() throws {
        let (operation, log) = DiscSamples.logged()
        let merged = try DiscConverter(task: .merge).run([job(try game())], operation)
        XCTAssertEqual(merged.message, "The tracks are in one BIN file now.")
        XCTAssertEqual(log.lines, ["3 files merged into Game_merged.bin"])
        XCTAssertEqual(try target.paths(), ["Game_merged.bin", "Game_merged.cue"])

        // Moved to another folder, the file gets its old name back.
        let single = try temporary.newFolder("single")
        try FileManager.default.moveItem(atPath: target.path + "/Game_merged.bin", toPath: single.path + "/Game_merged.bin")
        try FileManager.default.moveItem(atPath: target.path + "/Game_merged.cue", toPath: single.path + "/Game.cue")
        let job = DiscConvertJob(source: DiskFile(single.path + "/Game.cue"), near: Neighbours(folder: single), folder: target)
        log.lines = []
        let split = try DiscConverter(task: .split).run([job], operation)
        XCTAssertEqual(split.message, "Every track has its own BIN file now.")
        XCTAssertEqual(log.lines, ["Game (Track 1).bin", "Game (Track 2).bin", "Game (Track 3).bin"])
        XCTAssertEqual(split.files[0].name, "Game.cue")
        for name in log.lines { XCTAssertEqual(try DiskFile(target.path + "/Game_tracks/" + name).readAll(), try DiskFile(source.path + "/" + name).readAll(), name) }
        XCTAssertEqual(try DiscConverter(task: .split).existing([job], Operation())?.question, "4 files with these names already exist, for example Game.cue.")
        for name in log.lines { try target.remove("Game_tracks/" + name) }
        XCTAssertEqual(try DiscConverter(task: .split).existing([job], Operation())?.question, "Game.cue is already in \(target.location)/Game_tracks.")
        _ = try DiscConverter(task: .split).run([job], Operation(), keepBoth: true)
        XCTAssertTrue(try target.paths().contains("Game (2)_tracks/Game (2) (Track 3).bin"))

        XCTAssertEqual(userMessage { try DiscConverter(task: .merge).run([job], Operation()) }, "Game.cue already has all tracks in one BIN file.")
        let one = try source.with("One.bin", DiscSamples.raw(bytes(20 * 2048), 1))
        XCTAssertEqual(userMessage { try DiscConverter(task: .split).run([self.job(one)], Operation()) }, "One.bin has only one track.")
    }

    func testNamesTocFilesLikeTheBinFile() throws {
        try source.with("Disc.bin", DiscSamples.raw(bytes(300 * 2048), 2))
        let sheet = try source.with("Other name.cue", "FILE \"Disc.bin\" BINARY\n  TRACK 01 MODE2/2352\n    INDEX 01 00:00:00\n".utf8Bytes)
        let converter = DiscConverter(task: .toc)
        XCTAssertEqual(try converter.run([job(sheet)], Operation()).message, "The TOC file was created. Keep it next to the BIN file.")
        XCTAssertEqual(try converter.existing([job(sheet)], Operation())?.question, "Disc.TOC is already in \(target.location).")
        _ = try converter.run([job(sheet)], Operation(), keepBoth: true)
        XCTAssertEqual(try target.paths(), ["Disc.TOC", "Other name.TOC"])
    }

    func testGoesOnAfterAnImageThatFails() throws {
        let good = job(try game())
        let bad = job(try source.with("Bad.cue", "nothing".utf8Bytes))
        let converter = DiscConverter(task: .merge)
        XCTAssertNil(try converter.existing([bad, good], Operation()))
        let (operation, log) = DiscSamples.logged()
        let result = try converter.run([bad, good], operation)
        let reason = "Could not read Bad.cue: it contains no tracks. It is not a CUE sheet."
        XCTAssertEqual(result.message, "1 of 2 files was converted. " + reason)
        XCTAssertTrue(result.isWarning && !result.isError)
        XCTAssertEqual(log.lines, ["Bad.cue:", "Error: " + reason, "Game.cue:", "3 files merged into Game_merged.bin"])
        XCTAssertEqual(try converter.run([good, job(game("Second"))], Operation()).message, "2 files were converted.")
        let none = try converter.run([bad, bad], Operation())
        XCTAssertEqual(none.message, "0 of 2 files were converted. 2 failed. The log shows the reasons.")
        XCTAssertTrue(none.isError && !none.isWarning)
        XCTAssertEqual(userMessage { try converter.run([bad], Operation()) }, reason)
    }

    /// Point 12 of the list of faults: this led to a technical error, and with several discs the run stopped there.
    func testTellsWhenTheOptionsFitNoTrack() throws {
        let sound = try source.with("Sound.cue", "FILE \"Sound.bin\" BINARY\n  TRACK 01 AUDIO\n    INDEX 01 00:00:00\n".utf8Bytes)
        try source.with("Sound.bin", DiscSamples.noise(4, 50 * 2352))
        let onlyData = DiscConverter(task: .export, data: .iso, audio: .none)
        let reason = "There is no track to write with these options."
        XCTAssertEqual(userMessage { try onlyData.run([job(sound)], Operation()) }, reason)
        XCTAssertNil(try onlyData.existing([job(sound)], Operation()))
        XCTAssertEqual(userMessage { try onlyData.run([job(sound)], Operation(), keepBoth: true) }, reason)
        XCTAssertEqual(try target.paths(), [])

        let (operation, log) = DiscSamples.logged()
        let result = try onlyData.run([job(sound), job(game())], operation)
        XCTAssertEqual(result.message, "1 of 2 files was converted. " + reason)
        XCTAssertTrue(result.isWarning && !result.isError)
        XCTAssertEqual(log.lines, ["Sound.cue:", "Error: " + reason, "Game.cue:", "Track 01: MODE2/2352, 00:04:00, Game01.iso"])
        XCTAssertEqual(try target.paths(), ["Game01.iso"])

        // The same with a game that has no sound
        try source.with("Data.bin", DiscSamples.raw(bytes(20 * 2048), 1))
        let onlySound = DiscConverter(task: .export, data: .none, audio: .wave)
        XCTAssertEqual(userMessage { try onlySound.run([job(DiskFile(source.path + "/Data.bin"))], Operation()) }, reason)
    }

    /// Some sheets name another mode than the sectors have. An ISO with the wrong part of the sectors would be useless.
    func testTakesTheDataOfTheSectorsWhenTheSheetIsWrong() throws {
        let iso = DiscSamples.mixed(1, 40 * 2048)
        for (mode, text) in [(1, "MODE2/2352"), (2, "MODE1/2352"), (2, "MODE2/2352")] {
            try source.with("Disc.bin", DiscSamples.raw(iso, mode))
            let sheet = try source.with("Disc.cue", "FILE \"Disc.bin\" BINARY\n  TRACK 01 \(text)\n    INDEX 01 00:00:00\n".utf8Bytes)
            _ = try DiscConverter(task: .export).run([job(sheet)], Operation())
            XCTAssertEqual(try DiskFile(target.path + "/Disc01.iso").readAll(), iso, "\(mode) \(text)")
            let sectors = try DiscImage.openSectors(sheet, near: Neighbours(folder: source))
            XCTAssertEqual(try sectors.data.readAll(), iso, "\(mode) \(text)")
            sectors.data.close()
        }
    }

    func testDoesNotReplaceTheSourceAndLeavesNothingBehindWhenItIsCancelled() throws {
        let sheet = try game()
        let before = try source.paths()
        let same = DiscConvertJob(source: sheet, near: Neighbours(folder: source), folder: source)
        // The new sheet for "Game_merged.cue" would have another name, so this one is made by hand.
        XCTAssertEqual(
            userMessage { try BinMerger.merge(CueSheet.open(same.source, near: same.near), source, "Game.cue", Operation()) },
            "The new files would have the same names as the source files. Choose another name or folder."
        )
        XCTAssertEqual(try source.paths(), before)
        for task in [DiscConvertTask.export, .merge] {
            let operation = Operation()
            operation.cancel()
            assertThrows(CancellationException.self) { try DiscConverter(task: task).run([same, same], operation) }
        }
        XCTAssertEqual(try source.paths(), before)
    }

    // MARK: POPS

    func testCreatesVcdFilesAndExtractsThem() throws {
        let (operation, log) = DiscSamples.logged()
        let sheet = try game()
        XCTAssertEqual(PopsJobs.vcdName(sheet.name) + " " + PopsJobs.cueName("Game.VCD"), "Game.VCD Game.cue")
        XCTAssertTrue(PopsJobs.isVcd("Game.VCD") && !PopsJobs.isVcd("Game.cue"))
        let result = try PopsJobs.create(sheet, Neighbours(folder: source), target, "Game.VCD", PopsOptions(), operation)
        XCTAssertEqual(result.message, "Game.VCD is ready for POPS.")
        XCTAssertEqual(log.lines[0], "3 tracks, 00:07:65")

        XCTAssertTrue(try PopsJobs.existing(target, "Game.cue").isEmpty)
        let back = try PopsJobs.extract(try XCTUnwrap(result.files[0] as? StorageFile), target, "Game.cue", Operation())
        XCTAssertEqual(back.message, "Game.bin and its CUE sheet are ready.")
        XCTAssertEqual(back.files.map(\.name), ["Game.cue", "Game.bin"])
        XCTAssertEqual(try PopsJobs.existing(target, "Game.cue").map(\.name), ["Game.cue", "Game.bin"])
        XCTAssertEqual(try PopsJobs.freeCueName(target, "Game.cue"), "Game (2).cue")
        XCTAssertEqual(try PopsJobs.freeCueName(target, "Other.cue"), "Other.cue")
        try target.remove("Game.cue")
        XCTAssertEqual(try PopsJobs.freeCueName(target, "Game.cue"), "Game (2).cue")
        let all = try [1, 2, 3].flatMap { try DiskFile(source.path + "/Game (Track \($0)).bin").readAll() }
        XCTAssertEqual(try DiskFile(target.path + "/Game.bin").readAll(), all)
        XCTAssertEqual(userMessage { try PopsJobs.extract(sheet, target, "x.cue", Operation()) }, "Game.cue is not a VCD file for POPS.")
    }

    // MARK: Compressed images

    func testCompressesImagesAndTellsTheSizes() throws {
        let iso = try source.with("Game.iso", DiscSamples.numbers(1, 1_000_000))
        XCTAssertFalse(CompressionJobs.isCompressed(iso.name))
        for name in ["a.cso", "a.ZSO", "a.dax", "a.ciso", "a.ziso"] { XCTAssertTrue(CompressionJobs.isCompressed(name), name) }
        let name = CompressionJobs.outputName(iso.name, .zso)
        XCTAssertEqual(name + " " + CompressionJobs.outputName(name, nil), "Game.zso Game.iso")
        let packed = try CompressionJobs.compress(iso, target, name, .zso, CompressionJobs.defaultLevel, 16384, Operation())
        let file = try XCTUnwrap(packed.files[0] as? StorageFile)
        XCTAssertEqual(packed.message, "Game.zso was saved (\(ByteSize.format(file.size)), \(Int((Double(file.size) / 10_000).rounded()))% of the original).")
        let back = try CompressionJobs.decompress(file, target, "Game.iso", Operation())
        XCTAssertEqual(back.message, "Game.iso was saved (977 KB).")
        XCTAssertEqual(try (back.files[0] as? StorageFile)?.readAll(), try iso.readAll())
    }

    func testNamesAllChoices() {
        XCTAssertEqual(CompressionJobs.writableFormats.map(CompressionJobs.formatLabel), ["CSO (works everywhere)", "ZSO (unpacks faster)"])
        XCTAssertEqual(CompressionJobs.levels.map(CompressionJobs.levelLabel).joined(separator: ", "), "1 (fast), 2, 3, 4, 5, 6, 7, 8, 9 (small)")
        XCTAssertEqual(CompressionJobs.blockSizes.map(CompressionJobs.blockSizeLabel).joined(separator: ", "), "2 KB (standard), 16 KB, 32 KB, 64 KB")
        for task in DiscConvertTask.allCases { XCTAssertTrue(!task.label.isEmpty && task.help.hasSuffix(".") && !task.action.isEmpty) }
        XCTAssertEqual(DiscConvertTask.toc.action, "Create TOC")
        XCTAssertEqual(DataTrackOutput.iso.label + " / " + AudioTrackOutput.wave.label, "ISO, 2048 bytes per sector / WAV")
        XCTAssertEqual(PopsGap.allCases.map(\.seconds), [0, 2, -2])
    }

    // MARK: Files that belong together

    func testFindsTheFilesOfASheetInAListOrAFolder() throws {
        let sheet = try game()
        let parts: [StorageFile] = [1, 2, 3].map { DiskFile(source.path + "/Game (Track \($0)).bin") }
        func missing(_ near: Neighbours) throws -> MissingFilesException {
            do {
                _ = try CueSheet.load(sheet, near: near)
            } catch let error as MissingFilesException {
                return error
            }
            throw IOException("An error was expected.")
        }
        // Files that were chosen together in the system picker
        XCTAssertEqual(try CueSheet.load(sheet, near: Neighbours(files: parts)).files.count, 3)
        XCTAssertEqual(try CueSheet.open(parts[1], near: Neighbours(files: parts + [sheet])).files.count, 3)
        let alone = try missing(.none)
        XCTAssertEqual(alone.message, "The app cannot see the files next to Game.cue. Choose its folder, or choose all files that belong together.")
        XCTAssertEqual(alone.names, parts.map(\.name))
        XCTAssertEqual(
            try missing(Neighbours(files: Array(parts.prefix(2)))).message,
            "Could not read Game.cue: the file \"Game (Track 3).bin\" is missing. It has to be in the folder of the CUE sheet."
        )
        XCTAssertEqual(
            try missing(Neighbours(files: Array(parts.prefix(1)))).message,
            "Could not read Game.cue: 2 files are missing, for example \"Game (Track 2).bin\". They have to be in the folder of the CUE sheet."
        )
        // A list and the folder together
        XCTAssertEqual(try CueSheet.load(sheet, near: Neighbours(folder: source, files: Array(parts.prefix(1)))).files.count, 3)
        XCTAssertEqual(try CueSheet.load(sheet, near: Neighbours(files: Array(parts.prefix(2))).with(parts[2])).files.count, 3)
    }

    func testFindsFilesAtPathsButNotOutsideOfTheFolder() throws {
        try source.with("cd/Track 01.BIN", bytes(5))
        try source.with("a.bin", bytes(1))
        try source.with("A.bin.txt", bytes(2))
        let near = Neighbours(folder: source)
        XCTAssertEqual(try near.findAt("CD\\track 01.bin")?.name, "Track 01.BIN")
        XCTAssertEqual(try near.findAt("./A.BIN")?.name, "a.bin")
        for path in ["../source/a.bin", "C:\\a.bin", "", "/", "cd", "cd/none.bin", "none/a.bin"] { XCTAssertNil(try near.findAt(path), path) }
        XCTAssertEqual(try near.files().map(\.name), ["a.bin", "A.bin.txt"])
        XCTAssertTrue(Neighbours.none.isUnknown && !near.isUnknown)
    }
}
