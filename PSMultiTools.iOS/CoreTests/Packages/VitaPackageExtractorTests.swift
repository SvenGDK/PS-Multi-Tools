import XCTest
@testable import Core

final class VitaPackageExtractorTests: XCTestCase {
    private func open(_ data: [UInt8], _ name: String = "game.pkg") throws -> VitaPackageExtractor { try VitaPackageExtractor.open(MemorySource(data), name) }

    /// Compares the extracted files with those that pkg2zip wrote.
    private func check(_ name: String, _ data: [UInt8], _ license: String, _ content: VitaContent, _ titleId: String, _ folder: String) throws {
        let expected = try XCTUnwrap(TestData.sections("vita-expected.txt")[name], name).trim().components(separatedBy: "\n")
        // pkg2zip had the same package.
        XCTAssertEqual(expected[0], PackageDump.hash(data), name)
        let operation = Operation()
        let target = try temporaryFolder()
        try use(open(data)) { package in
            XCTAssertEqual(content, package.content)
            XCTAssertEqual(titleId, package.titleId)
            XCTAssertNil(try package.existing(target))
            let result = try package.extract(target, license, operation)
            XCTAssertEqual(folder, result.folder)
            // Another extraction would replace files, except for a theme.
            XCTAssertEqual(content != .theme, try package.existing(target) != nil, name)
            XCTAssertEqual(expected.filter { !$0.hasPrefix("empty") }.count - 1, result.files, name)
            // The app cannot write to locked files.
            let files = try target.walk().compactMap { $0.entry as? DiskFile }
            XCTAssertFalse(try package.isLocked(target))
            for file in files { try FileManager.default.setAttributes([.posixPermissions: 0o444], ofItemAtPath: file.path) }
            XCTAssertEqual(content != .theme, try package.isLocked(target), name)
        }
        XCTAssertEqual(1, operation.progress.value.fraction)
        let actual = try target.walk().compactMap { path, entry in
            if let file = entry as? DiskFile { return "\(PackageDump.hash(try file.readAll())) \(path)" }
            return try (entry as? DiskFolder)?.list().isEmpty == true ? "empty \(path)" : nil
        }
        assertSameText(expected.dropFirst().sorted().joined(separator: "\n"), actual.sorted().joined(separator: "\n"), name)
    }

    func testExtractsTheSameFilesAsPkg2zip() throws {
        try check("app", VitaSamples.app(), VitaSamples.license(VitaSamples.game), .app, "PCSB00001", "app/PCSB00001")
        try check("update", VitaSamples.update(), "", .update, "PCSB00001", "patch/PCSB00001")
        try check("addon", VitaSamples.addOn(), VitaSamples.license(VitaSamples.addOnId), .addOn, "PCSB00001", "addcont/PCSB00001/ADDCONT000000001")
        try check("theme", VitaSamples.theme(), VitaSamples.license(VitaSamples.themeId), .theme, "PCSB00009", "bgdl/t/00000001")
        try check("mobile", VitaSamples.mobile(), VitaSamples.license(VitaSamples.mobileId, 1024), .mobile, "NPOA00001", "psm/NPOA00001")
        try check("psp-game", VitaSamples.pspGame(), "", .pspGame, "ULES00001", "pspemu")
        try check("psp-update", VitaSamples.pspUpdate(), "", .pspGame, "ULES00001", "pspemu")
        try check("psp-theme", VitaSamples.pspTheme(), "", .pspTheme, "ULES00001", "pspemu")
        try check("ps1-game", VitaSamples.ps1Game(), VitaSamples.license(VitaSamples.ps1), .ps1Game, "SLES00001", "pspemu")
    }

    func testTellsWhatIsInAPackage() throws {
        try use(open(VitaSamples.app())) { package in
            XCTAssertEqual("Sample: Vita / game", package.title)
            XCTAssertEqual(VitaSamples.game, package.contentId)
            XCTAssertTrue(package.isComplete)
            XCTAssertTrue(package.content.needsLicense)
        }
        try use(open(VitaSamples.pspGame())) { package in
            XCTAssertEqual("Sample: a disc?", package.title)
            XCTAssertFalse(package.content.needsLicense)
        }
    }

    func testWritesNoLicenseWithoutAKey() throws {
        let target = try temporaryFolder()
        try use(open(VitaSamples.app())) { _ = try $0.extract(target, " ", Operation()) }
        XCTAssertNil(try target.at("app/PCSB00001/sce_sys/package/work.bin"))
        XCTAssertNotNil(try target.at("app/PCSB00001/sce_sys/package/head.bin"))
        // An update uses the license of its game.
        try use(open(VitaSamples.update())) { _ = try $0.extract(target, "something", Operation()) }
        XCTAssertNotNil(try target.at("patch/PCSB00001/sce_sys/package/head.bin"))
        XCTAssertNil(try target.at("patch/PCSB00001/sce_sys/package/work.bin"))
    }

    func testRefusesWrongKeysBeforeItWritesAnything() throws {
        let target = try temporaryFolder()
        try use(open(VitaSamples.app())) { app in
            func message(_ license: String) -> String { userMessage { try app.extract(target, license, Operation()) } }
            XCTAssertEqual("The zRIF key belongs to another game. Use the key of this package.", message(VitaSamples.license(VitaSamples.addOnId)))
            let right = VitaSamples.license(VitaSamples.game)
            let changed = String(right.prefix(40)) + "AAAA" + String(right.dropFirst(44))
            for wrong in ["KO5i", "not a key!", String(right.dropLast(8)), changed, VitaSamples.pack(bytes(100)), VitaSamples.pack(bytes(3000)), "A", "==="] {
                XCTAssertEqual("This is not a complete zRIF key. Copy the whole text and paste it again.", message(wrong), wrong)
            }
            // A key of another size is for PlayStation Mobile.
            assertThrows(UserException.self) { try app.extract(target, VitaSamples.license(VitaSamples.game, 1024), Operation()) }
        }
        XCTAssertEqual(0, try target.list().count)
    }

    func testReadsKeysWithAndWithoutTheDictionary() throws {
        let dictionary = VitaLicense.dictionary
        XCTAssertEqual(1024, dictionary.count)
        // Every zRIF with the dictionary has this number in its header.
        XCTAssertEqual(0x627D_1D5D, adler32(dictionary))
        let expected = VitaSamples.licenseData(VitaSamples.game)
        let short = VitaSamples.license(VitaSamples.game, dictionary: dictionary)
        XCTAssertEqual(expected, try VitaLicense.parse(short).data)
        XCTAssertEqual(expected, try VitaLicense.parse("  " + short.chunked(30).joined(separator: "\r\n") + "\n").data)
        XCTAssertEqual(expected, try VitaLicense.parse(VitaSamples.license(VitaSamples.game).trimEnd("=")).data)
        assertThrows(UserException.self) { try VitaLicense.parse(VitaSamples.license(VitaSamples.game, dictionary: [UInt8](repeating: 7, count: 100))) }
    }

    private func adler32(_ data: [UInt8]) -> Int {
        var a = 1
        var b = 0
        for byte in data {
            a = (a + Int(byte)) % 65521
            b = (b + a) % 65521
        }
        return b << 16 | a
    }

    func testGivesEveryThemeItsOwnDownload() throws {
        let target = try temporaryFolder()
        for i in 1...2 { try use(open(VitaSamples.theme())) { XCTAssertEqual("bgdl/t/0000000\(i)", try $0.extract(target, "", Operation()).folder) } }
    }

    func testSaysWhatIsWrongWithAPackage() throws {
        let target = try temporaryFolder()
        func message(_ data: [UInt8]) -> String { userMessage { try use(open(data)) { try $0.extract(target, "", Operation()) } } }
        XCTAssertEqual("The package is incomplete: 97.7 KB of 117 KB.", message(try VitaSamples.app().part(0, 100_000)))
        XCTAssertEqual("This package is for the PS3. Use the tool \"PS3 and PSP package extractor\".", message(try TestData.read("ps3.pkg")))
        XCTAssertEqual("game.pkg is not a PS3, PSP or PS Vita package.", message(bytes(1000)))
        // Another key makes the file table unreadable, a wrong number of files makes it too long.
        for (place, value) in [(0xE4, 3), (0x14, 5_000_000)] {
            var damaged = try VitaSamples.app()
            damaged.putI32be(place, value)
            XCTAssertEqual("The file table of the package is damaged.", message(damaged))
        }
        var disc = PspFileBuilder.discImage(VitaSamples.disc, 16, VitaSamples.psp)
        disc.put(disc.count - 9000, [UInt8](repeating: 0x55, count: 8000))
        let game = VitaPackageBuilder(0x07, 1, VitaSamples.psp)
        game.file("USRDIR/CONTENT/EBOOT.PBP", try VitaSamples.program(disc, "ULES00001"), isPspData: true)
        XCTAssertEqual("The disc image in the package is damaged.", message(game.build(nil)))
        XCTAssertEqual([], try target.walk().filter { $0.entry is StorageFile }.map(\.path))
        let empty = VitaPackageBuilder(0x07, 1, VitaSamples.psp)
        empty.file("PARAM.SFO", try VitaSamples.sfo(("TITLE", "Nothing")))
        XCTAssertEqual("The package has no files for the PS Vita.", message(empty.build(nil)))
    }

    /// The folder of an add-on comes from the end of the content ID, which a damaged package can lack.
    func testRefusesAnAddOnWithAShortContentId() throws {
        var damaged = try VitaSamples.addOn()
        // The end of the ID in the header and the readable parameters, which have it, too.
        damaged.put(0x30 + 18, bytes(18))
        damaged.put(0x400, bytes(4))
        XCTAssertEqual("The file table of the package is damaged.", userMessage { try open(damaged) })
    }

    func testLeavesNothingHalfDoneWhenTheUserCancels() throws {
        /// Cancels in the middle of the largest file.
        final class CancellingSource: RandomSource {
            private let source: MemorySource
            private let operation: Core.Operation

            init(_ data: [UInt8], _ operation: Core.Operation) {
                source = MemorySource(data)
                self.operation = operation
            }

            var size: Int { source.size }

            func read(_ position: Int, _ buffer: UnsafeMutableRawPointer, _ count: Int) -> Int {
                if count == 70_001 { operation.cancel() }
                return source.read(position, buffer, count)
            }
        }
        let operation = Operation()
        let target = try temporaryFolder()
        try use(VitaPackageExtractor.open(CancellingSource(VitaSamples.app(), operation), "game.pkg")) { app in
            assertThrows(CancellationException.self) { try app.extract(target, "", operation) }
        }
        let names = try target.walk().map(\.entry.name)
        XCTAssertTrue(names.contains("icon0.png"))
        XCTAssertFalse(names.contains { $0.hasSuffix(".part") || $0.hasPrefix("\u{6E2C}") })
    }

    func testClosesItsPackage() throws {
        let folder = try TestData.save(temporaryFolder(), [("game.pkg", VitaSamples.app())])
        let opened = Atomic<CountedSource?>(nil)
        let file = MemoryFile("game.pkg", try VitaSamples.app()) { source in
            opened.value = CountedSource(source)
            return opened.value!
        }
        try VitaPackageExtractor.open(file).close()
        XCTAssertEqual(true, opened.value?.isClosed)
        try VitaPackageExtractor.open(DiskFile(folder.path + "/game.pkg")).close()
        let source = CountedSource(bytes(0x200))
        assertThrows(UserException.self) { try VitaPackageExtractor.open(source, "x.pkg") }
        XCTAssertTrue(source.isClosed)
    }

    func testReadsProtectedFilesAtAnyPosition() throws {
        let expected = TestData.noise(71, 5003)
        let file = try XCTUnwrap(PspProtection.openEdat(MemorySource(PspFileBuilder.edat(expected))))
        XCTAssertEqual(expected, try file.readAll())
        for start in [0, 1, 15, 16, 17, 4000, 5002] {
            let count = min(100, 5003 - start)
            XCTAssertEqual(expected.part(start, count), try file.readAt(start, count))
        }
        XCTAssertNil(try PspProtection.openEdat(MemorySource(TestData.noise(72, 5000))))
        XCTAssertNil(try PspProtection.openEdat(MemorySource(bytes(3))))
        XCTAssertNil(try PspProtection.keysOf(MemorySource(TestData.noise(73, 5000))))
    }

    func testDecompressesEveryFormOfBlock() throws {
        let decoder = Lzrc()
        var output = bytes(0x8000)
        func check(_ data: [UInt8], _ packed: [UInt8], _ name: String) throws {
            let size = try decoder.decode(packed, packed.count, &output)
            XCTAssertEqual(data, output.part(0, size), name)
        }
        for seed in 1...60 {
            let noise = TestData.noise(seed, 0x8000)
            // The values of the bytes and the length of repeats change from block to block.
            var block = bytes(0x8000)
            var i = 0
            while i < block.count {
                let length = 1 + noise.u8(i) * (seed % 5) / 2
                let from = noise.u8((i + 1) % noise.count) * (1 + seed * 2)
                for k in i..<min(i + length, block.count) { block[k] = from >= 1 && from <= i ? block[k - from] : noise[k % noise.count] & (255 >> (seed % 8)) }
                i += length
            }
            try check(block, LzrcEncoder(shift: seed % 8).encode(block), "\(seed)")
        }
        try check(bytes(0x8000), LzrcEncoder().encode(bytes(0x8000)), "zeros")
        try check([], LzrcEncoder().encode([]), "nothing")
        try check(TestData.noise(5, 700), LzrcEncoder().store(TestData.noise(5, 700)), "stored")
    }

    func testNoticesDamagedBlocks() throws {
        let decoder = Lzrc()
        var output = bytes(0x8000)
        let packed = LzrcEncoder().encode(VitaSamples.disc.part(0x8000, 0x8000))
        var problems = 0
        for seed in 1...4000 {
            let noise = TestData.noise(seed, 8)
            var damaged = seed % 3 == 0 ? packed.part(0, packed.count / 2) : packed
            for k in stride(from: 0, to: 8, by: 2) { damaged[(noise.u8(k) * 256 + noise.u8(k + 1)) % damaged.count] = noise[k] }
            do {
                _ = try decoder.decode(damaged, damaged.count, &output)
            } catch is Lzrc.DamagedDataException {
                problems += 1
            }
        }
        XCTAssertGreaterThan(problems, 2000)
        for size in 0...4 { assertThrows(Lzrc.DamagedDataException.self) { try decoder.decode(bytes(10), size, &output) } }
        assertThrows(Lzrc.DamagedDataException.self) { try decoder.decode(LzrcEncoder().store(bytes(0x9000)), 0x9005, &output) }
    }

    /// Games have up to 1.8 GB, so every core has to do its part.
    func testDecompressesDiscImagesQuickly() throws {
        let disc = [[UInt8]](repeating: VitaSamples.disc, count: 40).flatMap { $0 }
        let source = MemorySource(PspFileBuilder.discImage(disc, 16, VitaSamples.psp))
        let image = try XCTUnwrap(PspDiscImage.open(source))
        let hash = HashOutput()
        let speed = try TestData.speed("PSP disc image", disc.count) { try image.write(hash, Operation()) }
        XCTAssertEqual(sha256(disc + bytes(image.size - disc.count)), hash.digest.digest())
        XCTAssertGreaterThan(speed, 20)
    }

    private final class HashOutput: ByteOutput {
        let digest = Digests.sha256()

        override func write(_ buffer: UnsafeRawPointer, _ count: Int) { digest.update(UnsafeRawBufferPointer(start: buffer, count: count)) }
    }
}
