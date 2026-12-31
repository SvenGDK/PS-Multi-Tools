import XCTest
@testable import Core

/// Changes random bytes of all test files. Whatever a damaged file does, it has to end with a result or with an error for the user, never with a failure of the
/// program, an endless loop or a full memory.
final class DamagedFilesTests: XCTestCase {
    private static let usualRounds = 400

    /// A copy with changed bytes and maybe another end. The original is not copied, because the packages are large.
    private final class DamagedSource: RandomSource {
        private let data: [UInt8]
        private var changes: [(place: Int, value: UInt8)] = []
        private(set) var note = ""
        let size: Int

        init(_ data: [UInt8], _ random: inout JavaRandom, _ places: [Range<Int>]) {
            self.data = data
            size = random.nextInt(6) == 0 ? random.nextInt(data.count + 1) : data.count
            if size < data.count { note += "cut:\(String(size, radix: 16)) " }
            for _ in 0..<random.nextInt(5) + (size < data.count ? 0 : 1) {
                let place = places[random.nextInt(places.count)]
                let start = place.lowerBound + random.nextInt(place.count)
                let value = Self.value(&random)
                for (i, byte) in value.enumerated() where start + i < data.count { changes.append((start + i, byte)) }
                note += "\(String(start, radix: 16))=\(value.toHex()) "
            }
        }

        /// Numbers in the headers have four or eight bytes. The largest and smallest ones find the most mistakes.
        private static func value(_ random: inout JavaRandom) -> [UInt8] {
            func size(_ random: inout JavaRandom) -> Int { random.nextInt(2) == 0 ? 4 : 8 }
            switch random.nextInt(7) {
            case 0: return random.nextBytes(1)
            case 1: return random.nextBytes(4)
            case 2: return [0x7F] + [UInt8](repeating: 0xFF, count: size(&random) - 1)
            case 3: return [UInt8](repeating: 0xFF, count: size(&random))
            case 4: return bytes(size(&random))
            case 5: return [0x80] + bytes(size(&random) - 1)
            default: return bytes(3) + random.nextBytes(1)
            }
        }

        func read(_ position: Int, _ buffer: UnsafeMutableRawPointer, _ count: Int) -> Int {
            if position >= size { return -1 }
            let part = min(count, size - position)
            data.withUnsafeBytes { if part > 0 { buffer.copyMemory(from: $0.baseAddress! + position, byteCount: part) } }
            for (place, value) in changes where place >= position && place < position + part {
                buffer.storeBytes(of: value, toByteOffset: place - position, as: UInt8.self)
            }
            return part
        }

        var content: [UInt8] {
            var content = bytes(size)
            if size > 0 { _ = content.withUnsafeMutableBytes { read(0, $0.baseAddress!, size) } }
            return content
        }
    }

    /// - Parameter hasChecksum: Then every change is noticed, and nothing can be read.
    private func damage(
        _ name: String, _ data: [UInt8], _ places: [Range<Int>]? = nil, rounds: Int = DamagedFilesTests.usualRounds, hasChecksum: Bool = false,
        _ use: (DamagedSource) throws -> Void
    ) {
        var results = 0
        let seed = name.utf8.reduce(0) { $0 * 31 + Int($1) }
        for round in 0..<rounds {
            var random = JavaRandom(Int64(round * 104_729 + 17 + seed))
            let source = DamagedSource(data, &random, places ?? [data.indices])
            let start = TestData.workTime
            do {
                try use(source)
                results += 1
            } catch is UserException {
                // This is what the user should see.
            } catch is IOException {
                // The end of the file is missing.
            } catch {
                XCTFail("\(name) with \(source.note): \(error)")
            }
            XCTAssertLessThan(TestData.workTime - start, 5, "\(name) with \(source.note)")
        }
        if !hasChecksum { XCTAssertGreaterThan(results, 0, "\(name) cannot be read at all") }
    }

    private func readAll(_ source: RandomSource, _ name: String) throws {
        try use(PackageInfo.open(source, name)) { info in
            _ = try PackageDump.of(info)
            if info.canSaveFiles { try info.saveFiles(info.files, CountedFolder(), Operation()) }
        }
    }

    func testPackagesOfPs3PspAndPsVita() throws {
        for name in ["ps3.pkg", "debug.pkg", "psp.pkg", "vita.pkg"] {
            let data = try TestData.read(name)
            damage(name, data, [0..<0x141, data.indices]) { source in
                try readAll(source, name)
                // The files of PS Vita packages cannot be extracted.
                if name != "vita.pkg" { try use(NpPackage.open(source, name)) { try $0.extract(CountedFolder(), Operation()) } }
            }
        }
    }

    func testPackagesOfThePs4() throws {
        damage("ps4.pkg", try TestData.read("ps4.pkg"), [0..<0x101, 0x400..<0x441, 0x2000..<0x2B01, 0x2000..<0x8001]) { source in
            _ = try PackageSummary.read(source, "ps4.pkg")
            try readAll(source, "ps4.pkg")
        }
    }

    private static let placesOfPs5 = [0..<0x101, 0xD0000..<0xD0101, 0xD0400..<0xD0501, 0xD3560..<0xD3D51, 0xD2000..<0xD6001, 0xF0000..<0xF3BF3, 0xF3B00..<0xF3BF3]

    func testPackagesOfThePs5() throws {
        damage("ps5.pkg", try TestData.read("ps5.pkg"), Self.placesOfPs5) { source in
            _ = try PackageSummary.read(source, "ps5.pkg")
            try readAll(source, "ps5.pkg")
        }
        damage("ps5.pkg", try TestData.read("ps5.pkg"), Self.placesOfPs5) { source in
            try use(Ps5Package.open(source, "ps5.pkg")) { package in
                for entry in package.entries.prefix(100) where entry.size < 1 << 20 { _ = try package.decrypt(entry, String(repeating: "0", count: 32)) }
                _ = try package.extractSupplement(CountedFolder(), Operation())
                _ = try Ps5PackageTables.read(package, Ps5PackageTables.readConfiguration(package))
            }
        }
    }

    /// Every package that can be opened gets a report.
    func testTheCheckOfAPackageOfThePs5() throws {
        damage("ps5.pkg", try TestData.read("ps5.pkg"), Self.placesOfPs5) { source in
            try use(Ps5Package.open(source, "ps5.pkg")) { package in
                XCTAssertNoThrow(try Ps5PackageCheck.run(package, "", true, Operation()), source.note)
            }
        }
    }

    func testSplitPackagesAndDiscBackups() throws {
        let disc = SplitSamples.inMemory(try SplitSamples.disc())
        damage("app.json", try TestData.read("app.json")) { source in
            let file = MemoryFile("app.json", source.content)
            _ = Ps5DiscBackup.isList(file)
            let backup = try Ps5DiscBackup.open(file, CountedFolder(disc))
            _ = try backup.readContentId()
            _ = try backup.check(Operation())
        }
        let parts = try SplitSamples.packages()
        for name in ["x_0.pkg", "x_sc.pkg", "y_0.pkg"] {
            damage(name, try SplitSamples.find(parts, name), [0..<0x101, 0x400..<0x441]) { source in
                let files = parts.map { MemoryFile($0.name, $0.name == name ? source.content : $0.data) }
                for set in try PackageMerger.find(files).sets where set.problem == nil { _ = try PackageMerger.merge(set, CountedFolder(), Operation()) }
            }
        }
    }

    func testProgramFilesOfThePsp() throws {
        damage("EBOOT.PBP", try TestData.read("EBOOT.PBP"), [0..<0x28, 0..<0x201]) { source in
            try readAll(source, "EBOOT.PBP")
            try use(PbpFile.open(source, "EBOOT.PBP")) { file in
                _ = try file.content()
                _ = try file.discId()
                _ = try file.extract(CountedFolder(), Operation())
            }
        }
    }

    func testProgramsOfThePs5() throws {
        for name in ["eboot.bin", "libc.prx"] {
            damage(name, try TestData.read(name), [0..<0x201]) { source in
                let file = MemoryFile(name, source.content)
                _ = try Ps5Executables.identify(file)
                _ = try Ps5Executables.canStart(file)
                _ = Ps5Programs.inspectPacked(name, source.content)
            }
        }
    }

    func testTrophies() throws {
        let ps3 = try use(NpPackage.open(MemorySource(TestData.read("ps3.pkg")), "ps3.pkg")) { try $0.readFile("TROPDIR/NPWR01234_00/TROPHY.TRP") }
        let ps4 = try use(Ps4Package.open(MemorySource(TestData.read("ps4.pkg")), "ps4.pkg")) { try $0.readFile("trophy/trophy00.trp") }
        let ps5 = try use(Ps5Package.open(MemorySource(TestData.read("ps5.pkg")), "ps5.pkg")) { try $0.readFile("trophy2/trophy00.ucp") }
        for (name, data) in [("ps3.trp", ps3), ("ps4.trp", ps4), ("ps5.ucp", ps5)] {
            damage(name, try XCTUnwrap(data, name)) { source in if let set = TrophySet.tryRead(source.content) { _ = PackageDump.of(set) } }
        }
    }

    func testTextsOfPackages() throws {
        let package = try Ps5Package.open(MemorySource(TestData.read("ps5.pkg")), "ps5.pkg")
        damage("pfsimage.xml", try XCTUnwrap(Ps5PackageTables.readConfiguration(package)).utf8Bytes) { source in _ = try Ps5PackageTables.parse(source.content.text()) }
        damage("param.json", try XCTUnwrap(package.paramJson).utf8Bytes) { source in
            let param = try Ps5ParamInfo.parse(source.content.text())
            _ = [param.title, param.contentId, param.contentVersion, param.categoryText, param.requiredFirmware, param.deeplinkUri, param.toJson()]
        }
    }

    func testLicensesOfPsVita() throws {
        let license = VitaSamples.license(VitaSamples.game)
        let right = try VitaLicense.parse(license).data
        damage("license", license.utf8Bytes, hasChecksum: true) { source in
            let data = try VitaLicense.parse(source.content.text()).data
            XCTAssertEqual(right, data, source.note)
        }
    }

    func testPackagesOfPsVitaWhileTheyAreExtracted() throws {
        for (name, data) in [
            ("app", try VitaSamples.app()), ("theme", try VitaSamples.theme()), ("mobile", try VitaSamples.mobile()),
            ("psp-game", try VitaSamples.pspGame()), ("ps1-game", try VitaSamples.ps1Game()),
        ] {
            damage(name, data, [0..<0x100, 0x280..<0x300, 0x400..<0x600, 0x1000..<0x1400, 0..<data.count], rounds: Self.usualRounds / 4) { source in
                try use(VitaPackageExtractor.open(source, "game.pkg")) { package in
                    _ = try package.isLocked(CountedFolder())
                    _ = try package.existing(CountedFolder())
                    _ = try package.extract(CountedFolder(), "", Operation())
                }
            }
        }
    }

    func testTextsWithVeryManyLevels() throws {
        let json = String(repeating: "{\"a\":", count: 100_000) + "1" + String(repeating: "}", count: 100_000)
        XCTAssertEqual("param.json is damaged. Check line 1.", userMessage { try Ps5ParamInfo.parse(json) })
        let xml = String(repeating: "<dir name=\"a\">", count: 100_000) + String(repeating: "</dir>", count: 100_000)
        XCTAssertEqual("The configuration in the package is damaged.", userMessage { try Ps5PackageTables.parse("<a><pfs-image><root>\(xml)</root></pfs-image></a>") })
    }
}
