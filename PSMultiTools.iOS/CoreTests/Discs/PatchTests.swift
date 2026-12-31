import XCTest
@testable import Core

/// The patches for ESR and POPS change the same bytes as the desktop program.
final class PatchTests: XCTestCase {
    private let expected = try! DiscSamples.expected("packed.txt")
    private var folder: DiskFolder!

    override func setUpWithError() throws {
        folder = try temporaryFolder()
        DiscSamples.useAppFiles()
    }

    func testAddsAndRemovesTheEsrPatch() throws {
        let mark = "NSR03".utf8Bytes
        let changes: [(String, (inout [UInt8]) -> Void)] = [
            ("normal", { _ in }),
            ("used14", { $0[14 * 2048] = 1 }),
            ("used139", { $0[140 * 2048 - 1] = 1 }),
            ("free140", { $0[140 * 2048] = 1 }),
            ("noudf", { $0[20 * 2048 + 2] = 0 }),
            ("lateudf", {
                $0[20 * 2048 + 2] = 0
                $0.put(79 * 2048 + 1, mark)
            }),
            ("toolateudf", {
                $0[20 * 2048 + 2] = 0
                $0.put(80 * 2048 + 1, mark)
            }),
            ("other", { $0[50 * 2048] = 6 }),
            ("other34", { $0[34 * 2048 + 25] = 0 }),
            ("length", { $0[34 * 2048 + 11] = 0xFF }),
        ]
        for (name, change) in changes {
            var data = try DiscSamples.resource("esr.iso.gz")
            change(&data)
            let file = try folder.with("\(name).iso", data)
            func state() throws -> String {
                let state = DiscSamples.attempt {
                    let state = try EsrPatch.check(file)
                    return DiscSamples.name(state.isPatched) + " " + DiscSamples.name(state.isAreaFree)
                }
                return try state + " " + DiscSamples.sha1(file.open())
            }
            func apply() -> String {
                DiscSamples.attempt {
                    try EsrPatch.apply(file)
                    return "applied"
                }
            }
            func remove() -> String {
                DiscSamples.attempt {
                    try EsrPatch.remove(file)
                    return "removed"
                }
            }
            XCTAssertEqual(try [state(), remove(), apply(), state(), apply(), remove(), state()].joined(separator: "\n"), expected["esr.\(name)"], name)
        }
        let small = try folder.with("esrsmall.iso", DiscSamples.resource("esr.iso.gz").part(0, 140 * 2048 - 1))
        XCTAssertEqual(DiscSamples.attempt { "\(try EsrPatch.check(small))" }, expected["esr.small"])
    }

    func testWritesAPatchedCopyAndKeepsTheOriginal() throws {
        let original = try folder.with("Game.iso", DiscSamples.resource("esr.iso.gz"))
        let before = try DiscSamples.sha1(original.open())
        let states = try XCTUnwrap(expected["esr.normal"]).components(separatedBy: "\n")
        let patched = try EsrJobs.copy(original, true, folder, EsrJobs.copyName(original.name, true), Operation())
        XCTAssertEqual(patched.message, "Game (ESR).iso was patched. Burn it to a DVD and start it with ESR.")
        let copy = try XCTUnwrap(patched.files.first as? DiskFile)
        XCTAssertEqual(copy.name, "Game (ESR).iso")
        XCTAssertEqual(try "True True " + DiscSamples.sha1(copy.open()), states[3])
        XCTAssertEqual(try DiscSamples.sha1(original.open()), before)
        XCTAssertEqual(userMessage { try EsrJobs.copy(copy, true, folder, "x.iso", Operation()) }, "Game (ESR).iso is already patched.")
        XCTAssertEqual(userMessage { try EsrJobs.copy(copy, false, folder, "game (esr).iso", Operation()) }, "The copy needs a different name or folder than the original.")
        let restored = try XCTUnwrap(try EsrJobs.copy(copy, false, folder, EsrJobs.copyName(copy.name, false), Operation()).files.first as? DiskFile)
        XCTAssertEqual(restored.name, "Game (ESR) (original).iso")
        XCTAssertEqual(try DiscSamples.sha1(restored.open()), before)
    }

    func testAsksBeforeDataIsLost() throws {
        let file = try folder.with("a.iso", DiscSamples.resource("esr.iso.gz"))
        XCTAssertNil(try EsrJobs.warning(file, true))
        XCTAssertEqual(userMessage { try EsrJobs.warning(file, false) }, "This image is not patched.")
        XCTAssertEqual(try EsrJobs.change(file, true, Operation()).message, "a.iso was patched. Burn it to a DVD and start it with ESR.")
        XCTAssertEqual(EsrJobs.label(try EsrPatch.check(file)), "Patched for ESR")
        XCTAssertEqual(userMessage { try EsrJobs.warning(file, true) }, "This image is already patched.")
        XCTAssertEqual(try EsrJobs.change(file, false, Operation()).message, "The patch was removed from a.iso.")
        var data = try DiscSamples.resource("esr.iso.gz")
        data[130 * 2048] = 1
        XCTAssertEqual(
            try EsrJobs.warning(folder.with("b.iso", data), true),
            "The patch replaces data in the sectors 14, 15 and 128 to 139 of this image. It can be removed later, but this data stays lost. Keep a copy of the original."
        )
    }

    func testChangesNothingWithoutTheVideoStructure() throws {
        let file = try folder.with("a.iso", DiscSamples.resource("esr.iso.gz"))
        let before = try DiscSamples.sha1(file.open())
        DiscFiles.load.value = { _ in throw FileNotFoundException() }
        assertThrows(FileNotFoundException.self) { try EsrPatch.apply(file) }
        DiscFiles.load.value = { _ in bytes(100) }
        assertThrows(EOFException.self) { try EsrPatch.apply(file) }
        XCTAssertEqual(try DiscSamples.sha1(file.open()), before)
    }

    func testPatchesGamesForPopsLikeTheDesktopProgram() throws {
        let samples = expected.filter { $0.key.hasPrefix("pops ") }
        XCTAssertGreaterThan(samples.count, 5)
        for (key, value) in samples {
            let parts = key.components(separatedBy: " ")
            XCTAssertEqual(try convert("game", popsImage(parts[3]), "00:11:00", parts[2], 0), value, key)
        }
    }

    func testInsertsTheGapThatCdrwinLeavesOut() throws {
        let samples = expected.filter { $0.key.hasPrefix("popswin ") }
        XCTAssertGreaterThan(samples.count, 1)
        for (key, value) in samples {
            var data = DiscSamples.noise(78, 900 * 2352)
            let video = try XCTUnwrap(parseHex("000024AC0800E003000000000000023C0000428C0800E00300000000"))
            data.put(1000, video)
            data.put(1_600_000, video)
            let start = Msf.format(try XCTUnwrap(Int(key.substringAfter(" "))))
            XCTAssertEqual(try convert("win", data, start, "v", -2, pregap: "    PREGAP 00:02:00\r\n", more: "  TRACK 03 AUDIO\r\n    INDEX 01 00:10:00\r\n"), value, key)
        }
    }

    func testTellsWhatIsWrongWithDamagedVcdFiles() throws {
        let places = try XCTUnwrap(expected.keys.first { $0.hasPrefix("pops stack ") }).components(separatedBy: " ")[3]
        _ = try convert("game", popsImage(places), "00:11:00", "v", 0)
        let good = try DiskFile(folder.path + "/game.VCD").readAll()
        let samples = expected.filter { $0.key.hasPrefix("vcd ") }
        XCTAssertGreaterThan(samples.count, 5)
        for (key, value) in samples {
            let damage = key.substringAfter(" ")
            var bytes = good
            if damage.hasPrefix("cut") {
                bytes = good.part(0, try XCTUnwrap(Int(damage.substringAfter(" "))))
            } else {
                for change in damage.components(separatedBy: ",") {
                    bytes[try XCTUnwrap(Int(change.substringBefore(":")))] = UInt8(truncatingIfNeeded: try XCTUnwrap(Int(change.substringAfter(":"))))
                }
            }
            let file = try folder.with("damaged.VCD", bytes)
            XCTAssertEqual(DiscSamples.attempt { try extract(file) }, value, key)
        }
    }

    private func popsImage(_ places: String) throws -> [UInt8] {
        var image = DiscSamples.noise(77, 700 * 2352) + bytes(200 * 2352)
        for place in places.components(separatedBy: ",") where !place.isEmpty {
            image.put(try XCTUnwrap(Int(place.substringBefore(":"))), try XCTUnwrap(parseHex(place.substringAfter(":"))))
        }
        return image
    }

    /// Converts an image to VCD and back. The result is a text with the files and the log.
    private func convert(_ name: String, _ data: [UInt8], _ start: String, _ options: String, _ gap: Int, pregap: String = "", more: String = "") throws -> String {
        try folder.with("\(name).bin", data)
        let cue = "FILE \"\(name).bin\" BINARY\r\n  TRACK 01 MODE2/2352\r\n    INDEX 01 00:00:00\r\n  TRACK 02 AUDIO\r\n\(pregap)    INDEX 01 \(start)\r\n\(more)"
        let sheet = try CueSheet.load(folder.with("\(name).cue", cue.utf8Bytes), near: Neighbours(folder: folder))
        let (operation, log) = DiscSamples.logged()
        let wanted = PopsOptions(gapSeconds: gap, patchVideoMode: options.contains("v"), enableCheats: options.contains("c"))
        let vcd = try PopsImage.create(sheet, folder, "\(name).VCD", wanted, operation)
        return try DiscSamples.describe([vcd]) + "\n" + log.lines.joined(separator: "\n") + "\n" + DiscSamples.attempt { try extract(vcd) }
    }

    private func extract(_ vcd: StorageFile) throws -> String {
        let files = try PopsImage.extract(vcd, folder, "back.cue", Operation())
        return try DiscSamples.describe(files.bins) + "\n" + DiscSamples.text(files.cue)
    }
}
