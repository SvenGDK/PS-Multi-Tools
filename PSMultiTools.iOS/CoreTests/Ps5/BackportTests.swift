import XCTest
@testable import Core

/// A program in memory, for many runs in a row.
private final class MemoryProgram: StorageFile {
    let name: String
    private(set) var data: [UInt8]
    let modified = 0

    init(_ name: String, _ data: [UInt8]) {
        self.name = name
        self.data = data
    }

    var location: String { name }

    var identity: String { name }

    var size: Int { data.count }

    func open() -> RandomSource { MemorySource(data) }

    func edit() -> RandomTarget { Target(self) }

    func replace(_ data: [UInt8]) { self.data = data }

    func rename(_ name: String) -> StorageEntry { self }

    func delete() {}

    private final class Target: RandomTarget {
        private let program: MemoryProgram

        init(_ program: MemoryProgram) { self.program = program }

        var size: Int { program.size }

        func read(_ position: Int, _ buffer: UnsafeMutableRawPointer, _ count: Int) -> Int { MemorySource(program.data).read(position, buffer, count) }

        func write(_ position: Int, _ buffer: UnsafeRawPointer, _ count: Int) {
            XCTAssertLessThanOrEqual(position + count, size)
            program.data.put(position, Array(UnsafeRawBufferPointer(start: buffer, count: count)))
        }

        func truncate(_ size: Int) { XCTFail("The size of a program does not change.") }
    }
}

/// The programs, patches and hashes were made by the desktop program.
final class BackportTests: XCTestCase {
    private var folder: DiskFolder!
    private let log = Ps5Log()
    private let hashes: [String: [String]] = {
        let lines = String(decoding: try! Expected.bytes("media/patches.txt"), as: UTF8.self).lines().filter { !$0.isEmpty }.map { $0.components(separatedBy: "|") }
        return Dictionary(uniqueKeysWithValues: lines.map { ($0[0], Array($0.dropFirst())) })
    }()

    override func setUpWithError() throws { folder = try temporaryFolder() }

    private func media(_ name: String) throws -> [UInt8] { try Expected.bytes("media/" + name) }

    /// The first half of the SHA-256.
    private func hashOf(_ data: [UInt8]) -> String { sha256(data).toHex(0, 16) }

    /// Runs a reader on changed and cut copies of a file. Only errors for the user may come out.
    private func checkDamaged(_ data: [UInt8], rounds: Int, _ read: ([UInt8]) throws -> Void) {
        var random = JavaRandom(1)
        for round in 0..<rounds {
            var copy = data
            if round % 3 == 0 {
                copy = Array(data.prefix(random.nextInt(data.count + 1)))
            } else {
                // Damage near the start hits the tables, damage elsewhere the content.
                let limit = round % 3 == 1 ? min(data.count, 512) : data.count
                for _ in 0..<1 + random.nextInt(8) { copy[random.nextInt(limit)] = random.nextInt(3) == 0 ? 255 : UInt8(truncatingIfNeeded: random.nextInt()) }
            }
            do { try read(copy) } catch { XCTAssertTrue(error is UserException || error is EOFException, "Round \(round) ends with \(error)") }
        }
    }

    // MARK: Library patches

    func testPatchesALibraryAndKeepsTheOriginal() throws {
        let original = try media("original.prx")
        let changed = try media("changed.prx")
        let library = try folder.subfolder("game").put("lib.prx", original)
        let patch = try folder.put("a.bps", media("changed.bps"))
        XCTAssertEqual(try LibraryPatcher.describe(patch), "a file with 5,000 bytes and CRC-32 \(BpsPatch.crcText(try BpsPatch.open(patch).sourceCrc))")
        let output = try folder.subfolder("output")
        let result = try LibraryPatcher.applyPatch(library, patch, output, true, log.operation())
        XCTAssertEqual(result.message, "lib.prx was patched.")
        XCTAssertEqual(try output.fileAt("lib.prx")?.readAll(), changed)
        XCTAssertEqual(try output.fileAt("lib.prx_unpatched.bak")?.readAll(), original)
        XCTAssertTrue(log.lines[0].hasPrefix("Patch for CRC-32 "))
        // The library itself is replaced in its own folder. The first original stays.
        try output.put("lib.prx_unpatched.bak", "x")
        let own = try output.put("lib.prx", original)
        _ = try LibraryPatcher.applyPatch(own, patch, output, true, log.operation())
        XCTAssertEqual(try own.readAll(), changed)
        XCTAssertEqual(try output.text("lib.prx_unpatched.bak"), "x")
        XCTAssertEqual(log.lines.last, "lib.prx_unpatched.bak already exists and is kept.")

        let signed = try folder.put("a.sprx", [0x54, 0x14, 0xF5, 0xEE, 1])
        XCTAssertEqual(userMessage { try LibraryPatcher.applyPatch(signed, patch, output, true, Operation()) }, "a.sprx is signed. Only decrypted libraries can be patched.")
        let created = try LibraryPatcher.createPatch(library, folder.put("new.prx", changed), output, "new.bps", Operation())
        XCTAssertTrue(created.message.hasPrefix("The patch was saved ("), created.message)
        XCTAssertEqual(try BpsPatch.open(XCTUnwrap(created.files.first as? StorageFile)).apply(original), changed)
        // Nothing is left of a patch that does not fit.
        XCTAssertFalse(userMessage { try LibraryPatcher.applyPatch(folder.put("other.prx", "other"), patch, output, true, Operation()) }.isEmpty)
        XCTAssertEqual(output.entryNames, ["lib.prx", "lib.prx_unpatched.bak", "new.bps"])
    }

    func testNamesNewPatches() {
        for (name, wanted) in [("", "libc.bps"), ("  ", "libc.bps"), (".bps", "libc.bps"), ("fix", "fix.bps"), (" fix.bps ", "fix.bps"), ("a/b", "a-b.bps")] {
            XCTAssertEqual(LibraryPatcher.patchName(name, "libc.prx"), wanted)
        }
    }

    func testChangesTheImportOfLibc() throws {
        let missing = Array("4h6F1LLbTiw#A#B".utf8)
        let replacement = Array("IWIBBdTHit4#A#B".utf8)
        // The third place goes over the end of a block that is read at once.
        let places = [100, 115, (1 << 18) - 7]
        var library = bytes(300_000)
        for place in places { library.put(place, missing) }
        let output = try folder.subfolder("output")
        XCTAssertEqual(try LibraryPatcher.applyLibcPatch(folder.put("libc.prx", library), output, false, log.operation()).message, "libc was patched.")
        XCTAssertEqual(log.lines, ["3 places changed."])
        for place in places { library.put(place, replacement) }
        let patched = try XCTUnwrap(output.fileAt("libc.prx"))
        XCTAssertEqual(try patched.readAll(), library)
        XCTAssertEqual(userMessage { try LibraryPatcher.applyLibcPatch(patched, output, true, Operation()) }, "This library is already patched.")
        XCTAssertEqual(
            userMessage { try LibraryPatcher.applyLibcPatch(folder.put("libc.prx", bytes(20)), output, true, Operation()) },
            "This library does not contain the function that the patch changes. Choose the libc.prx of the game."
        )
        XCTAssertEqual(output.entryNames, ["libc.prx"])
    }

    // MARK: Programs

    func testChangesSdkVersionsLikeTheDesktopProgram() throws {
        for name in ["program.elf", "library.prx"] {
            let file = try MemoryProgram(name, media(name))
            XCTAssertEqual(try Ps5SdkPatch.apply(file, .default).change, .changed)
            XCTAssertEqual(hashOf(file.data), hashes[name]?[1])
            XCTAssertEqual(try Ps5SdkPatch.apply(file, .default).change, .same)
        }
        XCTAssertEqual(try Ps5SdkPatch.apply(MemoryProgram("a", media("program.elf")), .default).oldPs5, 0x0900_0040)
        XCTAssertEqual(try Ps5SdkPatch.apply(MemoryProgram("a", bytes(5)), .default).change, .noVersion)
        XCTAssertEqual(Ps5Sdk.default.detail, "PS5 SDK 07000038, PS4 SDK 10590001")
        try checkDamaged(media("program.elf"), rounds: 600) { _ = try Ps5SdkPatch.apply(MemoryProgram("a", $0), .default) }
        try checkDamaged(media("library.prx"), rounds: 600) { _ = try Ps5SdkPatch.apply(MemoryProgram("a", $0), .default) }
    }

    func testSignsProgramsLikeTheDesktopProgram() throws {
        for name in ["program.elf", "library.prx"] {
            let signed = try FakeSigner.sign(MemoryProgram(name, media(name)), folder, "signed.bin", Operation())
            XCTAssertEqual(hashOf(try signed.readAll()), hashes[name]?[0])
            XCTAssertEqual(try Ps5Executables.identify(signed), .signed)
            XCTAssertTrue(try Ps5Executables.canStart(signed))
        }
        XCTAssertEqual(userMessage { try FakeSigner.sign(MemorySource(bytes(99)), ByteArrayOutput(), Operation()) }, "This is not an ELF file.")
        try checkDamaged(media("program.elf"), rounds: 600) { try FakeSigner.sign(MemorySource($0), ByteArrayOutput(), Operation()) }
    }

    // MARK: Backport

    /// A game with a decrypted program, a library that has a patch, a signed one and a damaged one.
    private func game() throws -> (folder: DiskFolder, patches: [String: BpsPatch]) {
        let game = try folder.subfolder("game \(UUID().uuidString)")
        let library = try media("library.prx")
        var broken = library
        broken[0x39] = 0x7F
        try game.put("eboot.bin", media("program.elf"))
        try game.put("data.bin", bytes(100))
        try game.put("sce_module/libSceAgc.prx", library)
        try game.put("sce_module/signed.sprx", [0x4F, 0x15, 0x3D, 0x1D])
        try game.put("sce_module/broken.prx", broken)
        return (game, ["libSceAgc": try BpsPatch.parse(BpsPatch.create(library, patched(library)))])
    }

    private func patched(_ library: [UInt8]) -> [UInt8] {
        var patched = library
        patched[0x1000] = 77
        return patched
    }

    func testLowersTheSdkVersionOfAGameAndPatchesItsLibraries() throws {
        let (game, patches) = try game()
        let library = try media("library.prx")
        let result = try Backport.run(game, .default, true, patches, log.operation())
        XCTAssertEqual(result.message, "2 programs were changed for 7.xx. 1 library was saved in fakelib. 1 program could not be changed. See the log.")
        XCTAssertEqual(result.state, .warning)
        XCTAssertEqual(log.lines, [
            "fakelib/libSceAgc.prx was patched and signed.",
            "eboot.bin: PS5 SDK 0x09000040 to 0x07000038, PS4 SDK 0x11590001 to 0x10590001",
            "sce_module/broken.prx: broken.prx is damaged. Its list of segments is outside of the file.",
            "sce_module/libSceAgc.prx: PS5 SDK 0x08000041 to 0x07000038, PS4 SDK 0x11090001 to 0x10590001",
            "sce_module/signed.sprx is signed and was left out.",
        ])
        XCTAssertEqual(hashOf(try XCTUnwrap(game.fileAt("eboot.bin")).readAll()), hashes["program.elf"]?[1])
        XCTAssertEqual(try game.fileAt("eboot.bin.bak")?.readAll(), try media("program.elf"))
        XCTAssertEqual(try game.fileAt("sce_module/libSceAgc.prx.bak")?.readAll(), library)
        let expected = ByteArrayOutput()
        try FakeSigner.sign(MemorySource(patched(library)), expected, Operation())
        XCTAssertEqual(try game.fileAt("fakelib/libSceAgc.prx")?.readAll(), expected.data)

        // The second run takes the unchanged library from the backup and does not touch "fakelib" as program.
        log.clear()
        XCTAssertEqual(
            try Backport.run(game, .default, true, patches, log.operation()).message,
            "0 programs were changed for 7.xx. 1 library was saved in fakelib. 1 program could not be changed. See the log."
        )
        XCTAssertEqual(log.lines[1], "eboot.bin already has this SDK version.")
        XCTAssertEqual(log.lines.count, 5)
    }

    func testExplainsWhyLibrariesWereNotPatched() throws {
        let (game, _) = try game()
        let other = try BpsPatch.parse(media("changed.bps"))
        _ = try Backport.run(game, Ps5Sdk.all[5], false, ["LIBSCEAGC": other], log.operation())
        XCTAssertEqual(log.lines[0], "libSceAgc.prx is not the version the patch is made for (CRC-32 \(BpsPatch.crcText(other.sourceCrc))). It was left out.")
        XCTAssertEqual(game.entryNames, ["eboot.bin", "data.bin", "sce_module"])
        log.clear()
        _ = try Backport.run(game, Ps5Sdk.all[5], false, ["b": other, "a": other], log.operation())
        XCTAssertEqual(log.lines[0], "The folder has none of the libraries that need a patch: a, b")

        let signed = try folder.subfolder("signed")
        try signed.put("a.sprx", [0x4F, 0x15, 0x3D, 0x1D])
        XCTAssertEqual(try Backport.run(signed, .default, true, [:], Operation()).message, "All programs are signed. Decrypt them on the console first.")
        XCTAssertEqual(userMessage { try Backport.run(folder.subfolder("empty"), .default, true, [:], Operation()) }, "There are no programs or libraries in this folder.")
    }

    /// The patches of the app, which are in the folder of the Android app. When the tests run elsewhere, a copy of the repository can be next to their files.
    private func patchFolder() throws -> String {
        let path = "PSMultiTools.Android/core/src/main/resources/com/psmultitools/core/ps5/patches"
        let here = URL(fileURLWithPath: #filePath).deletingLastPathComponent().path
        let places = [here + "/../../../" + path, Expected.folder + "/../repo/" + path]
        return try XCTUnwrap(places.first { FileManager.default.fileExists(atPath: $0) }, "The patches do not exist.")
    }

    func testHasPatchesForTwoFirmwares() throws {
        let place = try patchFolder()
        let before = PatchFiles.load.value
        defer { PatchFiles.load.value = before }
        PatchFiles.load.value = { path in FileManager.default.contents(atPath: place + "/" + path).map(Array.init) }
        for (firmware, names) in [6: 7, 7: 5] {
            let sdk = try XCTUnwrap(Ps5Sdk.all.first { $0.firmware == firmware })
            let patches = try Backport.patches(sdk)
            XCTAssertEqual(patches.count, names)
            // Every file of the folder is used.
            XCTAssertEqual(DiskFolder("\(place)/\(sdk.firmware)xx").entryNames, Set(patches.keys.map { $0 + ".bps" }))
        }
        XCTAssertEqual(Ps5Sdk.all.filter(Backport.hasPatches).map(\.label), ["6.xx", "7.xx"])
        XCTAssertTrue(try Backport.patches(Ps5Sdk.all[4]).isEmpty)
        PatchFiles.load.value = { _ in nil }
        assertThrows(FileNotFoundException.self) { try Backport.patches(.default) }
    }

    func testStopsWhenTheJobIsCancelled() throws {
        let operation = Operation()
        operation.cancel()
        let output = try folder.subfolder("output")
        let original = try folder.put("a", media("original.prx"))
        let patch = try folder.put("b", media("changed.bps"))
        let game = try game().folder
        assertThrows(CancellationException.self) { try LibraryPatcher.applyPatch(original, patch, output, true, operation) }
        assertThrows(CancellationException.self) { try LibraryPatcher.createPatch(original, folder.put("c", media("changed.prx")), output, "c", operation) }
        assertThrows(CancellationException.self) { try FakeSigner.sign(folder.put("d", media("program.elf")), output, "d", operation) }
        assertThrows(CancellationException.self) { try Backport.run(game, .default, true, [:], operation) }
        XCTAssertEqual(output.entryNames, [])
        XCTAssertEqual(try game.fileAt("eboot.bin")?.readAll(), try media("program.elf"))
    }
}
