import XCTest
@testable import Core

/// The programs, patches and hashes were made by the desktop version.
final class BpsPatchTests: XCTestCase {
    private var original: [UInt8] = []
    private var changed: [UInt8] = []
    private var patch: [UInt8] = []

    override func setUpWithError() throws {
        original = try FormatSamples.resource("original.prx")
        changed = try FormatSamples.resource("changed.prx")
        patch = try FormatSamples.resource("changed.bps")
    }

    func testCreatesAndAppliesTheSamePatchesAsTheDesktopVersion() throws {
        XCTAssertEqual(try BpsPatch.create(original, changed, metadata: "made by the desktop version"), patch)
        let file = try BpsPatch.parse(patch)
        XCTAssertEqual(file.metadata, "made by the desktop version")
        XCTAssertEqual(file.sourceSize, 5000)
        XCTAssertEqual(try file.apply(original), changed)
        for (source, target) in [([], original), (original, []), (original, original), (bytes(3), bytes(100_000)), ([], [])] {
            XCTAssertEqual(try BpsPatch.parse(BpsPatch.create(source, target)).apply(source), target)
        }
    }

    func testAppliesPatchesOfOtherToolsToFiles() throws {
        let folder = try temporaryFolder()
        let source = try folder.write("a.prx", original)
        let file = try BpsPatch.open(folder.write("a.bps", FormatSamples.resource("random.bps")))
        XCTAssertEqual(file.metadata, "<note>ä</note>")
        let result = try use(folder.create("b.prx")) { output in
            try use(source.open()) { try file.apply($0, output.target, Operation()) }
            return try output.commit()
        }
        XCTAssertEqual(result.size, 120_000)
        let hash = try XCTUnwrap(FormatSamples.table("patches.txt").first { $0[0] == "random.bps" })[1]
        XCTAssertEqual(FormatSamples.shortHash(try result.readAll()), hash)
    }

    func testTellsWhichFileAPatchNeeds() throws {
        let file = try BpsPatch.parse(patch)
        let needed = "Needed: 5,000 bytes with CRC-32 \(BpsPatch.crcText(file.sourceCrc))."
        let used = "Chosen: \(Texts.number(changed.count)) bytes with CRC-32 \(BpsPatch.crcText(file.targetCrc))."
        XCTAssertEqual(userMessage { try file.apply(self.changed) }, "The patch is made for another file. It is already patched. \(needed) \(used)")
        XCTAssertEqual(userMessage { try file.apply(bytes(1)) }, "The patch is made for another file. \(needed) Chosen: 1 byte with CRC-32 D202EF8D.")
        XCTAssertTrue(try file.fits(MemorySource(original)))
        XCTAssertFalse(try file.fits(MemorySource(changed)))
    }

    /// Gives a changed patch its right checksum again, so the damage gets to the parts behind the check.
    private func withChecksum(_ data: [UInt8]) -> [UInt8] {
        if data.count < 4 { return data }
        var data = data
        data.putI32le(data.count - 4, crc32(data, offset: 0, count: data.count - 4))
        return data
    }

    func testAnswersDamagedPatchesWithAnError() throws {
        XCTAssertEqual(userMessage { try BpsPatch.parse(bytes(50)) }, "This is not a BPS patch.")
        var damaged = patch
        damaged[30] = 0
        XCTAssertEqual(userMessage { try BpsPatch.parse(damaged) }, "The patch file is damaged. Its checksum is wrong.")
        for name in ["changed.bps", "random.bps"] {
            FormatSamples.checkDamaged(try FormatSamples.resource(name), 1500) { _ = try BpsPatch.parse(self.withChecksum($0)).apply(self.original) }
        }
    }

    func testStopsWhenTheJobIsCancelled() throws {
        let operation = Operation()
        operation.cancel()
        assertThrows(CancellationException.self) { try BpsPatch.parse(self.patch).apply(self.original, operation: operation) }
        assertThrows(CancellationException.self) { try BpsPatch.create(MemorySource(self.original), MemorySource(self.changed), ByteArrayOutput(), operation) }
    }

    /// Large files with moved, repeated and new parts, also over the ends of the pages in memory.
    func testCreatesPatchesForLargeFiles() throws {
        let source = noise(3_000_000)
        var target = Array(source[1_000_000...]) + noise(70_000, seed: 7)
        target += Array(source[0..<1_000_000])
        target += [UInt8](repeating: 5, count: 100_001)
        for _ in 0..<20_000 { target += [1, 2, 3] }
        target.replaceSubrange(16_380..<16_390, with: noise(23, seed: 9))
        let patch = try BpsPatch.create(source, target)
        XCTAssertLessThan(patch.count, 200_000)
        XCTAssertEqual(try BpsPatch.parse(patch).apply(source), target)
        // Files that pass on little at once
        let output = ByteArrayOutput()
        try BpsPatch.create(FormatSamples.SlowSource(source, 777), FormatSamples.SlowSource(target, 12_345), output, Operation())
        XCTAssertEqual(output.data, patch)
    }

    func testReportsItsProgress() throws {
        let source = noise(1_000_000)
        let operation = Operation()
        XCTAssertEqual(try BpsPatch.parse(BpsPatch.create(source, source)).apply(source, operation: operation), source)
        XCTAssertEqual(operation.progress.value.fraction, 1)
        XCTAssertEqual(operation.progress.value.done, 1_000_000)
    }

    func testRefusesFilesOverOneGigabyte() {
        final class LargeFile: RandomSource {
            let size = 1 << 30 + 1

            func read(_ position: Int, _ buffer: UnsafeMutableRawPointer, _ count: Int) -> Int { -1 }
        }
        XCTAssertEqual(userMessage { try BpsPatch.create(LargeFile(), MemorySource([]), ByteArrayOutput(), Operation()) }, "The file is too large.")
        XCTAssertEqual(userMessage { try BpsPatch.create(MemorySource([]), LargeFile(), ByteArrayOutput(), Operation()) }, "The file is too large.")
    }

    // libc.prx

    func testChangesTheImportOfLibc() throws {
        let missing = "4h6F1LLbTiw#A#B".utf8Bytes
        let replacement = "IWIBBdTHit4#A#B".utf8Bytes
        // The last place goes over the end of a block that is read at once.
        let places = [100, 115, 1 << 18 - 7]
        var library = bytes(300_000)
        for place in places { library.put(place, missing) }
        let folder = try temporaryFolder()
        XCTAssertFalse(try LibcPatch.isApplied(MemorySource(library)))
        let result = try use(folder.create("libc.prx")) { output in
            XCTAssertEqual(try LibcPatch.apply(MemorySource(library), output.target, Operation()), 3)
            return try output.commit()
        }
        for place in places { library.put(place, replacement) }
        XCTAssertEqual(try result.readAll(), library)
        XCTAssertTrue(try use(result.open()) { try LibcPatch.isApplied($0) })
        XCTAssertFalse(try LibcPatch.isApplied(MemorySource(bytes(20))))
        XCTAssertFalse(try LibcPatch.isApplied(MemorySource([])))
    }
}
