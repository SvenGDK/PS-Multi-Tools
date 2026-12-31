import XCTest
@testable import Core

/// Reads sheets of all kinds and compares them, and all files that are made of them, with the results of the desktop program.
final class CueSheetTests: XCTestCase {
    private static let expected = try! DiscSamples.expected("cue.txt.gz")
    private var temporary: DiskFolder!

    override func setUpWithError() throws { temporary = try temporaryFolder() }

    func testReadsSheetsLikeTheDesktopProgram() throws {
        try eachSheet { name, _, load in XCTAssertEqual(DiscSamples.attempt { try dump(load()) }, Self.expected["\(name).sheet"], name) }
    }

    func testMergesTheFilesOfASheet() throws {
        try eachSheet { name, folder, load in
            guard let wanted = Self.expected["\(name).merge"] else { return }
            let result = DiscSamples.attempt { try describe(BinMerger.merge(load(), folder.newFolder("merge"), "\(name)_merged.cue", Operation())) }
            XCTAssertEqual(result, wanted, name)
        }
    }

    func testSplitsAFileIntoItsTracks() throws {
        try eachSheet { name, folder, load in
            guard let wanted = Self.expected["\(name).split"] else { return }
            XCTAssertEqual(DiscSamples.attempt { try describe(BinMerger.split(load(), folder.newFolder("split"), "\(name).cue", Operation())) }, wanted, name)
        }
    }

    func testWritesTracksAsIsoWavAndCdr() throws {
        try eachSheet { name, folder, load in
            for (data, dataName) in [(DataTrackOutput.iso, "Iso"), (.raw2336, "Raw2336"), (.none, "None")] {
                for (audio, audioName) in [(AudioTrackOutput.wave, "Wave"), (.cdr, "Cdr"), (.none, "None")] {
                    guard let wanted = Self.expected["\(name).export.\(dataName).\(audioName)"] else { continue }
                    let (operation, log) = DiscSamples.logged()
                    let target = try folder.newFolder(dataName + audioName)
                    let result = DiscSamples.attempt {
                        try DiscSamples.describe(TrackExporter.export(load(), target, name, data, audio, operation)) + "\n" + log.lines.joined(separator: "\n")
                    }
                    XCTAssertEqual(result, wanted, "\(name) \(data) \(audio)")
                    if !result.hasPrefix("!") { XCTAssertEqual(try target.names(), try TrackExporter.targets(load(), name, data, audio).sorted()) }
                }
            }
        }
    }

    func testCreatesTocFiles() throws {
        try eachSheet { name, _, load in
            guard let wanted = Self.expected["\(name).toc"] else { return }
            XCTAssertEqual(DiscSamples.attempt { try CueToc.create(load()).toHex() }, wanted, name)
        }
    }

    func testConvertsSheetsToVcdFilesAndBack() throws {
        try eachSheet { name, folder, load in
            for gap in PopsGap.allCases {
                guard let wanted = Self.expected["\(name).vcd.\(gap.seconds)"] else { continue }
                let (operation, log) = DiscSamples.logged()
                let target = try folder.newFolder("vcd\(gap)")
                let result = DiscSamples.attempt {
                    let vcd = try PopsImage.create(load(), target, "\(name).VCD", PopsOptions(gapSeconds: gap.seconds), operation)
                    let back = DiscSamples.attempt { try describe(PopsImage.extract(vcd, target, "\(name).cue", Operation())) }
                    return try DiscSamples.describe([vcd]) + "\n" + log.lines.joined(separator: "\n") + "\n" + back
                }
                XCTAssertEqual(result, wanted, "\(name) \(gap)")
            }
        }
    }

    func testFormatsAndReadsPositions() {
        XCTAssertEqual([0, 1, 74, 75, 4499, 4500, 333000, 450000, 460000].map(Msf.format).joined(separator: " "), Self.expected["msf"])
        let texts = ["00:00:00", "1:2:3", "99:59:74", "100:00:00", "00:60:75", "9999:0:0", "10000:0:0", "0:0", "a:b:c", "-1:0:0", " 1:0:0", "1:0:0:0", "", "0:0:99999999999"]
        XCTAssertEqual(texts.map { Msf.parse($0).map(String.init) ?? "null" }.joined(separator: " "), Self.expected["msf.parse"])
    }

    /// Point 17 of the list of faults: such a name led to an error of the system.
    func testNamesFilesWithAZeroCharacterInTheirName() throws {
        let folder = try temporary.newFolder("zero")
        // The system would cut the names at the zero, so these ones must not be found.
        try folder.with("Ga", bytes(10))
        try folder.with("cd/a.bin", bytes(10))
        let track = " BINARY\r\n  TRACK 01 MODE1/2352\r\n    INDEX 01 00:00:00\r\n"
        let near = Neighbours(folder: folder)
        let sheet = try folder.with("Bad.cue", Array(("FILE \"Ga\0me.bin\"" + track).utf8))
        let message = "Could not read Bad.cue: the file \"Game.bin\" is missing. It has to be in the folder of the CUE sheet."
        XCTAssertEqual(userMessage { try CueSheet.load(sheet, near: near) }, message)
        XCTAssertEqual(userMessage { try DiscImage.open(sheet, near: near) }, message)
        XCTAssertNil(try DiscIds.find(sheet, near: near))
        let below = try folder.with("Below.cue", Array(("FILE \"cd\0x/a.bin\"" + track).utf8))
        XCTAssertEqual(
            userMessage { try CueSheet.load(below, near: near) }, "Could not read Below.cue: the file \"a.bin\" is missing. It has to be in the folder of the CUE sheet."
        )
        // The rest of the disc images is converted.
        try folder.with("Good.bin", DiscSamples.raw(bytes(20 * 2048), 1))
        let good = try folder.with("Good.cue", Array(("FILE \"Good.bin\"" + track).utf8))
        let target = try temporary.newFolder("target")
        // A new object, because the other one knows the folder without the last files.
        let all = Neighbours(folder: folder)
        let result = try DiscConverter(task: .export).run([sheet, good].map { DiscConvertJob(source: $0, near: all, folder: target) }, Operation())
        XCTAssertEqual(result.message, "1 of 2 files was converted. " + message)
        XCTAssertEqual(try target.names(), ["Good01.iso"])
        // A sheet of zeros, as it is left behind when the drive was full
        let zeros = try folder.with("Zeros.cue", bytes(500))
        XCTAssertEqual(userMessage { try CueSheet.load(zeros, near: near) }, "Could not read Zeros.cue: it contains no tracks. It is not a CUE sheet.")
    }

    /// No file is called like that, and the message must not have this character.
    func testMissesFilesWhoseNamesHaveNulCharacters() throws {
        for (name, missing) in [("a\0b.bin", "ab.bin"), ("discs/a\0b.bin", "ab.bin"), ("di\0scs/x.bin", "x.bin")] {
            let root = try temporary.newFolder()
            let sheet = try root.with("game.cue", "FILE \"\(name)\" BINARY\nTRACK 01 MODE2/2352\nINDEX 01 00:00:00\n".utf8Bytes)
            func load() -> String { DiscSamples.attempt { try CueSheet.load(sheet, near: Neighbours(folder: root)).files.map(\.name).joined(separator: ", ") } }
            XCTAssertEqual(load(), "! Could not read game.cue: the file \"\(missing)\" is missing. It has to be in the folder of the CUE sheet.")
            // A file with the name of the sheet takes its place, as for every other wrong name.
            try root.with("game.bin", bytes(2352 * 200))
            XCTAssertEqual(load(), "game.bin")
        }
    }

    /// Damaged sheets lead to a message in any case, never to a crash.
    func testSurvivesDamagedSheets() throws {
        var random = JavaRandom(3)
        let near = Neighbours(files: [FakeFile("a.bin", bytes(30 * 2352)), FakeFile("song.wav", wave(1).part(0, 50_000)), FakeFile("empty.bin", [])])
        let files = ["FILE \"a.bin\" BINARY", "FILE song.wav WAVE", "FILE \"a.bin\" MOTOROLA", "FILE a.bin MP3", "FILE \"empty.bin\" BINARY"]
        let modes = ["MODE2/2352", "AUDIO", "MODE1/2352", "MODE1/2048", "MODE2/2336", "CDG"]
        let strange = [
            "FILE", "FILE \"", "TRACK", "TRACK 01", "INDEX 1", "INDEX 01 9999:9999:9999", "INDEX 01 00:00:00", "PREGAP x", "POSTGAP 9999:00:00", "TITLE", "REM", "", "\0",
        ]
        var read = 0
        for _ in 0..<3000 {
            var lines: [String] = []
            for _ in 0...random.nextInt(2) {
                lines.append(files[random.nextInt(files.count)])
                for _ in 0...random.nextInt(3) {
                    lines.append("TRACK \(random.nextInt(100)) " + modes[random.nextInt(modes.count)])
                    if random.nextInt(4) == 0 { lines.append("PREGAP 00:02:00") }
                    if random.nextInt(3) == 0 { lines.append("INDEX 00 00:00:\(random.nextInt(10))") }
                    lines.append("INDEX 01 00:00:\(random.nextInt(20))")
                }
            }
            for _ in 0..<random.nextInt(3) { lines[random.nextInt(lines.count)] = strange[random.nextInt(strange.count)] }
            let folder = FakeFolder("x")
            guard let sheet = try? CueSheet.load(FakeFile("x.cue", lines.joined(separator: "\n").utf8Bytes), near: near) else { continue }
            read += 1
            XCTAssertGreaterThanOrEqual(sheet.sectorCount, 0)
            var results = [
                DiscSamples.attempt { try CueToc.create(sheet).toHex() },
                DiscSamples.attempt { try BinMerger.merge(sheet, folder, "y.cue", Operation()).cue.name },
                DiscSamples.attempt { try BinMerger.split(sheet, folder, "y.cue", Operation()).cue.name },
                DiscSamples.attempt { try TrackExporter.export(sheet, folder, "y", .iso, .wave, Operation()).count.description },
                DiscSamples.attempt { try TrackExporter.export(sheet, folder, "y", .raw2336, .cdr, Operation()).count.description },
            ]
            if sheet.sectorCount < 2000 { results.append(DiscSamples.attempt { try PopsImage.create(sheet, folder, "y.VCD", PopsOptions(), Operation()).name }) }
            XCTAssertFalse(results.contains { $0.hasPrefix("unexpected") }, "\(lines) \(results)")
        }
        XCTAssertGreaterThan(read, 200)
    }

    private func describe(_ files: BinCue) throws -> String { try DiscSamples.describe(files.bins) + "\n" + DiscSamples.text(files.cue) }

    /// Creates the files of every sheet and calls the action with the name, the folder and a function that reads the sheet.
    private func eachSheet(_ action: (String, DiskFolder, () throws -> CueSheet) throws -> Void) throws {
        for line in try DiscSamples.lines("cue/files.txt") {
            let name = line.substringBefore("\t")
            let folder = try temporary.newFolder(name)
            let cue = try folder.with("\(name).cue", DiscSamples.resource("cue/\(name).cue"))
            for (i, file) in line.substringAfter("\t").split(separator: "|").enumerated() {
                let parts = file.split { $0 == "*" || $0 == "#" }.map(String.init)
                switch parts[1] {
                case "wave": try folder.with(parts[0], wave(i + 1))
                case "odd": try folder.with(parts[0], DiscSamples.noise(i + 1, 20 * 2352 + 100))
                default: try folder.with(parts[0], DiscSamples.noise(i + 1, Int(parts[1])! * Int(parts[2])!))
                }
            }
            try action(name, folder) { try CueSheet.load(cue, near: Neighbours(folder: folder)) }
        }
    }

    /// A WAV file with another block in front of the sound and one behind it.
    private func wave(_ seed: Int) -> [UInt8] {
        var size = bytes(4)
        size.putI32le(0, 80 * 2352)
        let head = Array("RIFF\0\0\0\0WAVEfmt \u{10}\0\0\0".utf8) + bytes(16) + Array("LIST\u{3}\0\0\0abc\0data".utf8)
        return head + size + DiscSamples.noise(seed, 80 * 2352) + Array("tail".utf8)
    }

    private func dump(_ sheet: CueSheet) -> String {
        func texts(_ texts: [String: String]) -> String { texts.sorted { $0.key < $1.key }.map { $0.key + "=" + $0.value }.joined(separator: ",") }
        let files = sheet.files.map(\.name).joined(separator: "|")
        var text = "\(sheet.name) \(sheet.sectorCount) [\(files)] \(texts(sheet.texts)) data \(sheet.dataTrack.map { String($0.number) } ?? "")\n"
        for track in sheet.tracks {
            let mode = String(describing: track.mode).capitalizedFirst
            let type = String(describing: track.fileType).capitalizedFirst
            text += "\(track.number) \(mode) \(track.modeText) \(track.sectorSize) \(track.file.name) \(type) \(track.pregap)/\(track.postgap) "
            text += "\(track.startSector)+\(track.sectorCount) @\(track.offset) data \(track.dataOffset)"
            for index in track.indexes { text += " (\(index.number) \(index.file.name) \(index.sector) \(index.discSector))" }
            text += " \(texts(track.texts))\n"
        }
        return text
    }
}
