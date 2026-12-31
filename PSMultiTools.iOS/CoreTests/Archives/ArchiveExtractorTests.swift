import XCTest
@testable import Core

/// The archives in Files/archives were made by 7-Zip, Python, GNU tar, xz, bzip2 and the programs of macOS. files.txt has the size and SHA-256 of what has to come out.
final class ArchiveExtractorTests: XCTestCase {
    private var target: DiskFolder!
    private var lines: [String] = []

    override func setUpWithError() throws { target = try temporaryFolder() }

    // MARK: Helpers

    private static let samples = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("../Files/archives").standardized.path

    /// What a group of archives has, by path: size and SHA-256.
    private static let expected: [String: [String: String]] = {
        let table = (try? String(contentsOfFile: samples + "/files.txt", encoding: .utf8)) ?? ""
        var groups: [String: [String: String]] = [:]
        for parts in table.lines().map({ $0.components(separatedBy: "\t") }) where parts.count == 4 { groups[parts[0], default: [:]][parts[1]] = parts[2] + " " + parts[3] }
        return groups
    }()

    private func sample(_ name: String) -> DiskFile { DiskFile(Self.samples + "/" + name) }

    private func file(_ name: String, _ data: [UInt8]) throws -> StorageFile { try temporaryFolder().write(name, data) }

    @discardableResult
    private func extract(_ archive: StorageFile) throws -> Int { try ArchiveExtractor.extract(archive, target, Operation { self.lines.append($0) }) }

    /// Everything in a folder, by path. Folders have a "/" at their end.
    private func content(_ folder: StorageFolder) throws -> [String: String] {
        var all: [String: String] = [:]
        for (path, entry) in try folder.walk() {
            if let file = entry as? StorageFile {
                let data = try file.readAll()
                all[path] = "\(data.count) \(sha256(data).toHex())"
            } else {
                all[path + "/"] = ""
            }
        }
        return all
    }

    private func check(_ name: String, _ expected: [String: String], file: StaticString = #filePath, line: UInt = #line) throws {
        XCTAssertFalse(expected.isEmpty, file: file, line: line)
        do {
            let count = try extract(sample(name))
            XCTAssertEqual(count, expected.count, name, file: file, line: line)
        } catch {
            let cause = (error as? UserException)?.cause.map { " \($0)" } ?? ""
            XCTFail("\(name): \(error)\(cause)", file: file, line: line)
        }
        XCTAssertEqual(try content(target).filter { !$0.key.hasSuffix("/") }, expected, name, file: file, line: line)
        for entry in try target.list() { try entry.delete() }
    }

    private func damageMessage(_ name: String) -> String { "\(name) is damaged or uses an unknown compression method." }

    // MARK: 7z

    func testExtracts7zArchivesWithEveryMethod() throws {
        let tree = Self.expected["tree"] ?? [:]
        let names = ["lzma", "lzma2", "single-blocks", "two-in-a-block", "copy", "deflate", "deflate64", "bzip2", "settings", "other-settings", "delta", "end-mark"]
        for name in names { try check(name + ".7z", tree) }
    }

    func testExtracts7zArchivesWithPrograms() throws {
        let programs = Self.expected["programs"] ?? [:]
        for kind in ["x86", "arm", "armthumb", "powerpc", "sparc", "ia64", "arm64", "riscv"] {
            try check("filter-\(kind).7z", programs.filter { $0.key == kind + ".bin" })
        }
        try check("bcj2.7z", programs.filter { $0.key == "x86.bin" })
    }

    func testKeepsFoldersAndTimesOf7zArchives() throws {
        try extract(sample("lzma.7z"))
        XCTAssertEqual(try target.at("Tool/empty") is StorageFolder, true)
        XCTAssertEqual(try target.fileAt("Tool/readme.txt")?.modified, 1_700_000_000_000)
        XCTAssertEqual(try target.fileAt("empty.dat")?.size, 0)
    }

    /// An update tells which files of the old archive have to go.
    func testLeavesOutDeletionsOf7zArchives() throws {
        XCTAssertEqual(try extract(sample("update.7z")), 1)
        XCTAssertEqual(try target.walk().map(\.path), ["new.txt"])
    }

    // MARK: ZIP

    func testExtractsZipArchivesWithEveryMethod() throws {
        let tree = Self.expected["tree"] ?? [:]
        for name in [
            "deflate", "deflate64", "bzip2", "lzma", "store", "stream", "python-lzma", "python-bzip2", "zip64", "zip64-large", "program-in-front", "program-in-front-zip64",
        ] { try check(name + ".zip", tree) }
    }

    func testKeepsTimesOfZipArchives() throws {
        try extract(sample("stream.zip"))
        XCTAssertEqual(try target.fileAt("Tool/readme.txt")?.modified, 1_700_000_000_000)
        try extract(sample("deflate.zip"))
        XCTAssertEqual(try target.fileAt("Tool/readme.txt")?.modified, 1_700_000_000_000)
        // This one only has the time of DOS, which has no time zone.
        try extract(sample("dos-names.zip"))
        let expected = Calendar(identifier: .gregorian).date(from: DateComponents(year: 2023, month: 11, day: 14, hour: 22, minute: 13, second: 20))
        XCTAssertEqual(try target.fileAt("folder/été.txt")?.modified, expected.map { Int($0.timeIntervalSince1970) * 1000 })
    }

    func testReadsNamesInEveryForm() throws {
        let names = Self.expected["dos"] ?? [:]
        for name in ["dos-names", "utf8-names", "extra-names"] { try check(name + ".zip", names) }
    }

    func testKnowsAllSignsOfDos() {
        let signs = "ÇüéâäàåçêëèïîìÄÅÉæÆôöòûùÿÖÜ¢£¥₧ƒáíóúñÑªº¿⌐¬½¼¡«»░▒▓│┤╡╢╖╕╣║╗╝╜╛┐└┴┬├─┼╞╟╚╔╩╦╠═╬╧╨╤╥╙╘╒╓╫╪┘┌█▄▌▐▀αßΓπΣσµτΦΘΩδ∞φε∩≡±≥≤⌠⌡÷≈°∙·√ⁿ²■\u{A0}"
        XCTAssertEqual(CodePage437.text(Array(128...255)), signs)
        XCTAssertEqual(CodePage437.text("a/B 7".latin1), "a/B 7")
    }

    func testLeavesOutLinks() throws {
        XCTAssertEqual(try extract(sample("links.zip")), 1)
        XCTAssertEqual(try target.walk().map(\.path), ["file.txt", "folder"])
        XCTAssertEqual(lines, ["link is a link and was left out."])
    }

    // MARK: TAR

    func testExtractsTarArchivesWithoutTheirLinks() throws {
        let tree = Self.expected["tree"] ?? [:]
        for name in ["ustar.tar.gz", "gnu.tar.bz2", "pax.tar.xz"] {
            lines = []
            try check(name, tree)
            XCTAssertEqual(lines, ["link is a link and was left out.", "hard link is a link and was left out."], name)
        }
        try extract(sample("ustar.tar.gz"))
        XCTAssertEqual(try target.at("Tool/empty") is StorageFolder, true)
        XCTAssertEqual(try target.fileAt("Tool/readme.txt")?.modified, 1_700_000_000_000)
        XCTAssertNil(try target.at("device"))
    }

    func testExtractsTarArchivesWithEveryPacking() throws {
        let plain = try GzipInput(sample("ustar.tar.gz").open().asInput()).readAll()
        let packed = try sample("ustar.tar.gz").readAll()
        for (name, data) in [("a.tar", plain), ("a.TGZ", packed), ("a.b.Tar.Gz", packed)] {
            XCTAssertEqual(try extract(file(name, data)), 4)
            XCTAssertEqual(try content(target).count, 7)
            for entry in try target.list() { try entry.delete() }
        }
    }

    func testReadsLongNamesOfTarArchives() throws {
        let long = String(repeating: "a folder with a long name/", count: 9) + "and a file with a long name, too, so that it does not fit into the old head.txt"
        for name in ["long-gnu.tgz", "long-pax.tgz"] {
            XCTAssertEqual(try extract(sample(name)), 2)
            XCTAssertEqual(try target.fileAt(long)?.readAll().text(), "long", name)
            XCTAssertEqual(try target.fileAt("short.txt")?.readAll().text(), "short", name)
            XCTAssertEqual(try target.fileAt("short.txt")?.modified, name == "long-pax.tgz" ? 1_700_000_000_500 : 1_700_000_000_000)
            for entry in try target.list() { try entry.delete() }
        }
        try extract(sample("long-ustar.tgz"))
        XCTAssertEqual(try target.fileAt(String(repeating: "a folder with a long name/", count: 4) + "file.txt")?.readAll().text(), "half")
    }

    /// Large parts without content are left out in these archives, in four different ways.
    func testExtractsFilesWithGaps() throws {
        for name in ["gnu", "0.0", "0.1", "1.0"] { try check("gaps-\(name).tgz", Self.expected["gaps"] ?? [:]) }
    }

    func testLeavesOutPointsInNames() throws {
        XCTAssertEqual(try extract(sample("dots.tar.gz")), 1)
        XCTAssertEqual(try target.walk().map(\.path), ["a", "a/b.txt"])
    }

    // MARK: Archives of macOS

    func testExtractsArchivesOfMacOs() throws {
        let tree = Self.expected["tree"] ?? [:]
        for name in ["lzma1.7z", "lzma2.7z", "bzip2.7z", "deflate.7z", "tar.zip", "zip.zip", "ditto.zip", "pax.txz", "gnu.tbz2", "ustar.tgz"] {
            lines = []
            try check("mac-" + name, tree)
            XCTAssertEqual(lines, ["Tool/link is a link and was left out."], name)
            try extract(sample("mac-" + name))
            XCTAssertEqual(try target.at("Tool/empty") is StorageFolder, true, name)
            XCTAssertEqual(try target.fileAt("Tool/readme.txt")?.modified, 1_700_000_000_000, name)
            for entry in try target.list() { try entry.delete() }
        }
        let large = tree["Tool/large.txt"] ?? ""
        for name in ["gzip.txt.gz", "bzip2.txt.bz2"] { try check("mac-" + name, [ArchiveExtractor.folderName("mac-" + name): large]) }
    }

    // MARK: Single files

    func testExtractsSingleFiles() throws {
        let single = Self.expected["single"] ?? [:]
        let programs = Self.expected["programs"] ?? [:]
        for name in [
            "large.txt.gz", "parts.txt.gz", "large.txt.bz2", "parts.txt.bz2", "runs.bin.bz2", "old-form.txt.bz2", "crc64.txt.xz", "crc32.txt.xz",
            "sha256.txt.xz", "no-check.txt.xz", "blocks.txt.xz", "small-dictionary.txt.xz", "parts.txt.xz", "not-packable.bin.xz",
        ] {
            let result = ArchiveExtractor.folderName(name)
            try check(name, [result: single[result] ?? single["large.txt"]!])
        }
        for name in ["delta", "filters"] { try check(name + ".bin.xz", [name + ".bin": programs["x86.bin"]!]) }
        for kind in ["arm", "armthumb", "powerpc", "sparc", "ia64", "arm64", "riscv"] { try check("filter-\(kind).bin.xz", ["filter-\(kind).bin": programs[kind + ".bin"]!]) }
    }

    func testGivesASingleFileTheTimeOfItsArchive() throws {
        let archive = try file("backup.bin.gz", sample("large.txt.gz").readAll())
        archive.setModified(1_600_000_000_000)
        XCTAssertEqual(try extract(archive), 1)
        XCTAssertEqual(try target.fileAt("backup.bin")?.modified, 1_600_000_000_000)
    }

    // MARK: Refused archives

    func testRefusesPathsOutsideOfTheFolder() throws {
        for name in ["outside.zip", "outside-windows.zip"] {
            let message = userMessage { try extract(sample(name)) }
            XCTAssertTrue(message.contains("outside"), message)
        }
        XCTAssertNil(try DiskFolder(target.path.substringBeforeLast("/")).find("evil.txt"))
        // A path that begins at the root of the drive stays inside.
        var data = try sample("links.zip").readAll()
        while case let place = data.indexOf("file.txt".latin1), place >= 0 { data.put(place, "/etc/abc".latin1) }
        XCTAssertEqual(try extract(file("root.zip", data)), 1)
        XCTAssertEqual(try target.fileAt("etc/abc")?.readAll().text(), "text")
    }

    func testAsksForAnotherProgramWhenThereIsAPassword() throws {
        for name in ["password.zip", "password.7z", "secret-names.7z"] {
            XCTAssertEqual(userMessage { try extract(sample(name)) }, "The archive is protected by a password. Extract it with an archive program.", name)
        }
        XCTAssertTrue(try target.list().isEmpty)
    }

    func testHasAReasonForUnknownArchives() throws {
        for name in ["ppmd.zip", "ppmd.7z"] { XCTAssertEqual(userMessage { try extract(sample(name)) }, damageMessage(name)) }
        let text = [UInt8](String(repeating: "no archive", count: 100).utf8)
        for name in ["text.zip", "text.7z", "text.tar", "text.tar.gz", "text.tar.bz2", "text.gz", "text.bz2", "text.xz"] {
            XCTAssertEqual(userMessage { try extract(file(name, text)) }, damageMessage(name))
            if name != "text.tar" { XCTAssertEqual(userMessage { try extract(file(name, [])) }, damageMessage(name)) }
        }
        // Archives without a single file are fine.
        XCTAssertEqual(try extract(file("empty.tar", [])), 0)
        XCTAssertEqual(try extract(file("empty.tar", bytes(10_240))), 0)
        XCTAssertEqual(try extract(file("empty.zip", [0x50, 0x4B, 5, 6] + bytes(18))), 0)
        XCTAssertEqual(try extract(file("empty.7z", [0x37, 0x7A, 0xBC, 0xAF, 0x27, 0x1C, 0, 4, 0x8D, 0x9B, 0xD5, 0x0F] + bytes(20))), 0)
        XCTAssertEqual(userMessage { try extract(file("text.rar", [1])) }, "text.rar is not a readable archive.")
    }

    func testLeavesNoPartialFilesOfDamagedArchives() throws {
        var data = try sample("store.zip").readAll()
        let place = data.indexOf([UInt8]("package".utf8)) + 100
        data[place] ^= 1
        XCTAssertEqual(userMessage { try extract(file("damaged.zip", data)) }, damageMessage("damaged.zip"))
        XCTAssertNil(try target.at("Tool/large.txt"))
        XCTAssertFalse(try target.walk().contains { $0.path.contains(".part") })
    }

    /// The checksum of a packed TAR archive stands behind the last file. It has to be compared, too.
    func testComparesTheChecksumBehindTheLastFile() throws {
        for name in ["ustar.tar.gz", "gnu.tar.bz2", "pax.tar.xz"] {
            var data = try sample(name).readAll()
            // GZ ends with the checksum and the size, BZ2 with the checksum. XZ has a list of the blocks and 12 bytes behind it.
            let behind = name.hasSuffix("gz") ? 8 : name.hasSuffix("bz2") ? 3 : 12 + (data.u32le(data.count - 8) + 1) * 4 + 1
            data[data.count - behind] ^= 0x10
            XCTAssertEqual(userMessage { try extract(file(name, data)) }, damageMessage(name))
        }
    }

    /// A wrong byte leads to an error, or it is in a part without meaning for the content, such as a time. No file may have a wrong content without an error.
    func testNoticesDamage() throws {
        let known = Self.expected.values.reduce(into: [String: Set<String>]()) { all, group in for (path, value) in group { all[path, default: []].insert(value) } }
        var found = 0
        var rounds = 0
        for name in try FileManager.default.contentsOfDirectory(atPath: Self.samples).sorted() where name != "files.txt" && !name.hasPrefix("outside") {
            let good = try sample(name).readAll()
            var random = JavaRandom(Int64(good.count))
            for round in 0..<40 {
                var data = good
                if round < 4 {
                    data.removeLast(good.count * round / 5 + 1 + random.nextInt(20))
                } else {
                    for _ in 0..<1 + random.nextInt(3) {
                        // The end has the list of a ZIP or 7z archive.
                        let place = random.nextInt(2) == 0 ? random.nextInt(good.count) : good.count - 1 - random.nextInt(min(300, good.count))
                        data[place] = random.nextInt(4) == 0 ? 0xFF : UInt8(truncatingIfNeeded: random.nextInt())
                    }
                }
                rounds += 1
                let folder = MemoryTestFolder(limit: 30_000_000)
                do {
                    try ArchiveExtractor.extract(MemoryTestFile(name, data), folder, Operation())
                    for (path, value) in try content(folder) {
                        if let good = known[path] { XCTAssertTrue(good.contains(value), "\(name), round \(round): \(path) is wrong.") }
                    }
                } catch let error as UserException {
                    found += 1
                    XCTAssertFalse(error.message.isEmpty)
                } catch let error as IOException where error.message == MemoryTestTarget.endMessage {
                    // A damaged size led to a file that does not fit into the folder.
                } catch {
                    XCTFail("\(name), round \(round): \(error)")
                }
            }
        }
        print("## \(found) of \(rounds) damaged archives were refused")
        XCTAssertGreaterThan(found, rounds * 6 / 10)
    }

    func testSaysWhenTheTargetHasNoSpace() throws {
        /// A folder on a drive that is full.
        final class FullFolder: StorageFolder {
            var name: String { "full" }
            var modified: Int { 0 }
            var location: String { "full" }
            var identity: String { "full" }
            var free: Int? { 1000 }
            func list() -> [StorageEntry] { [] }
            func folder(_ name: String) -> StorageFolder { self }
            func create(_ name: String) throws -> PendingFile { throw DiskFullException() }
            func rename(_ name: String) -> StorageEntry { self }
            func delete() {}
        }

        XCTAssertEqual(userMessage { try ArchiveExtractor.extract(sample("lzma.7z"), FullFolder(), Operation()) }, "Not enough space in full. Needed: 15.4 KB, free: 1000 B.")
        // These formats do not tell their size, so the drive reports it.
        do {
            try ArchiveExtractor.extract(sample("ustar.tar.gz"), FullFolder(), Operation())
            XCTFail("An error was expected.")
        } catch {
            XCTAssertEqual(describe(error), "The drive is full.")
        }
    }

    // MARK: Jobs

    func testStopsWhenTheJobIsCancelled() throws {
        let cancelled = Operation()
        cancelled.cancel()
        assertThrows(CancellationException.self) { try ArchiveExtractor.extract(sample("lzma.7z"), target, cancelled) }
        // Also in the middle.
        for name in ["lzma.7z", "deflate.zip", "ustar.tar.gz", "large.txt.bz2"] {
            let operation = Operation()
            let watch = operation.progress.observe { if $0.status.hasPrefix("Extracting") { operation.cancel() } }
            defer { watch.close() }
            assertThrows(CancellationException.self) { try ArchiveExtractor.extract(sample(name), target, operation) }
        }
        XCTAssertFalse(try target.walk().contains { $0.entry is StorageFile })
    }

    func testReportsTheProgress() throws {
        for name in ["lzma.7z", "deflate.zip", "ustar.tar.gz", "large.txt.xz"] {
            let operation = Operation()
            var texts: [String] = []
            let watch = operation.progress.observe { if texts.last != $0.status { texts.append($0.status) } }
            defer { watch.close() }
            let archive = name == "large.txt.xz" ? try file(name, sample("crc64.txt.xz").readAll()) : sample(name)
            try ArchiveExtractor.extract(archive, target, operation)
            XCTAssertEqual(texts.filter { !$0.isEmpty }.first, "Opening \(name)")
            XCTAssertTrue(texts.contains("Extracting large.txt"), "\(texts)")
            XCTAssertEqual(operation.progress.value.fraction, 1)
        }
    }

    func testKnowsArchivesByTheirNames() {
        XCTAssertEqual(["a.zip", "a.7z", "a.tar.gz", "a.XZ", "a.rar", "a.pkg"].map(ArchiveExtractor.isArchive), [true, true, true, true, false, false])
        XCTAssertEqual(["a.b.zip", "Tool.tar.gz", "x.gz", ".zip"].map(ArchiveExtractor.folderName), ["a.b", "Tool", "x", ".zip"])
    }
}
