import XCTest
@testable import Core

/// PAK and STAR archives are the same as those of the desktop program, byte for byte.
final class ArchiveTests: XCTestCase {
    private let expected = try! DiscSamples.expected("ps2.txt.gz")
    private var folder: DiskFolder!

    override func setUpWithError() throws { folder = try temporaryFolder() }

    // MARK: PAK

    func testCreatesAndReadsPakArchives() throws {
        for (name, key) in [("one", "pak"), ("up", "pakup")] {
            let root = try writeFiles("files \(name)", XCTUnwrap(expected["\(key).files"]))
            let manifest = try folder.with("\(name).txt", PakArchive.encodeManifest(XCTUnwrap(expected["\(key).manifest"])))
            let (operation, log) = DiscSamples.logged()
            // The names of the second archive start in the folder "start", which is found by itself.
            let archive = try PakArchive.create(PakArchive.readManifest(manifest), root, folder, "\(name).pak", operation)
            XCTAssertEqual(try DiscSamples.describe([archive]), expected["pak.\(name).created"], name)
            XCTAssertEqual(log.lines.joined(separator: "\n"), expected["pak.\(name).log"], name)
            try check(name, archive)
        }
        try check("plain", folder.with("plain.pak", DiscSamples.resource("plain.pak")))
    }

    private func check(_ name: String, _ archive: StorageFile) throws {
        let pak = try PakArchive.open(archive)
        defer { pak.close() }
        let entries = pak.entries.map { "\($0.path)|\($0.ident)|\($0.offset)|\($0.size)|\($0.crc32Text)|\(DiscSamples.name($0.isEncrypted))" }.joined(separator: "\n")
        XCTAssertEqual("\(pak.blockSize)\n\(entries)", expected["pak.\(name).entries"], name)
        XCTAssertEqual(pak.createManifest(), expected["pak.\(name).manifest"], name)
        XCTAssertEqual(try pak.baseFolder().nilIfEmpty ?? ".", expected["pak.\(name).base"], name)
        XCTAssertEqual(try pak.targets().joined(separator: "\n"), expected["pak.\(name).targets"], name)
        let target = try folder.newFolder("target \(name)")
        let (operation, log) = DiscSamples.logged()
        let errors = try pak.extract(target, operation, selection: name == "one" ? [0, 3, 4, 9, 10] : nil)
        XCTAssertEqual("\(errors)\n\(try listing(target))\n\(log.lines.joined(separator: "\n"))", expected["pak.\(name).extracted"], name)
    }

    func testReadsManifests() throws {
        let root = try writeFiles("root", "a.bin|1|10\nb.bin|2|20")
        func read(_ file: StorageFile) throws -> String { try PakArchive.readManifest(file).map { $0.path + ">" + $0.ident }.joined(separator: "|") }
        var count = 0
        while let text = expected["manifest.\(count).text"] {
            let file = try folder.with("list.txt", PakArchive.encodeManifest(text))
            XCTAssertEqual(DiscSamples.attempt { try read(file) }, expected["manifest.\(count).read"])
            let created = DiscSamples.attempt { try DiscSamples.sha1(PakArchive.create(PakArchive.readManifest(file), root, folder, "x.pak", Operation()).open()) }
            XCTAssertEqual(created.replacingOccurrences(of: root.location, with: "ROOT"), expected["manifest.\(count).create"], "manifest \(count)")
            count += 1
        }
        XCTAssertGreaterThan(count, 10)
        let text = "Ümläut.bin;ABCD\nb.bin;EFGH"
        let units = Array(text.utf16)
        let texts: [(String, [UInt8])] = [
            ("utf8", ("\u{FEFF}" + text).utf8Bytes), ("utf16", [0xFF, 0xFE] + units.flatMap { [UInt8($0 & 0xFF), UInt8($0 >> 8)] }),
            ("utf16be", [0xFE, 0xFF] + units.flatMap { [UInt8($0 >> 8), UInt8($0 & 0xFF)] }),
        ]
        for (name, data) in texts { XCTAssertEqual(try read(folder.with("list.txt", data)), expected["manifest.\(name)"], name) }
    }

    func testTellsWhatIsWrongWithDamagedPakArchives() throws {
        let samples = expected.filter { $0.key.hasPrefix("pakbad ") }
        XCTAssertGreaterThan(samples.count, 5)
        for (key, value) in samples {
            let file = try folder.with("damaged.pak", damage("plain.pak", key.substringAfter(" ")))
            let target = try folder.newFolder()
            let result = DiscSamples.attempt { try use(PakArchive.open(file)) { "\(try $0.extract(target, Operation())) \(try listing(target))" } }
            XCTAssertEqual(result, value, key)
        }
    }

    /// Point 17 of the list of faults: a damaged archive can have a file without a name. Its path is the one of a folder, also when the archive has names above its folder.
    func testNamesArchivesWithFilesWithoutAName() throws {
        let target = try folder.newFolder("target")
        for (other, name) in [("b.bin", ""), ("b.bin", "/"), ("b.bin", "a/.."), ("../FONT/b.bin", ""), ("../FONT/b.bin", "\\"), ("../FONT/b.bin", "..")] {
            var data = try DiscSamples.resource("plain.pak")
            for (i, path) in [name, other].enumerated() {
                let place = 16 + i * 0x120 + 0x20
                data.put(place, [UInt8(path.utf8.count)] + path.utf8Bytes + bytes(0xFF - path.utf8.count))
            }
            let file = try folder.with("damaged.pak", data)
            // The list still shows all files.
            XCTAssertEqual(try PakJobs.read(file).prefix(2).map(\.path), [name, other])
            XCTAssertEqual(userMessage { try PakJobs.extract(file, target, nil, Operation()) }, "The list of files in damaged.pak is damaged.", "\(other), \(name)")
            XCTAssertEqual(userMessage { try PakJobs.existing(file, target, nil, Operation()) }, "The list of files in damaged.pak is damaged.", "\(other), \(name)")
        }
        XCTAssertEqual(try target.names(), [])
    }

    /// Damaged archives lead to a message in any case, never to a crash.
    func testSurvivesAllKindsOfDamage() throws {
        var random = JavaRandom(7)
        let root = try writeFiles("root", "a.bin|1|10\nb.bin|2|3000")
        let packed = try PakArchive.create([PakSource(path: "a.bin", ident: "AAAA"), PakSource(path: "b.bin", ident: "BBBB")], root, folder, "x.pak", Operation()).readAll()
        for good in [try DiscSamples.resource("plain.pak"), packed, try DiscSamples.resource("small.star")] {
            for round in 0..<1500 {
                var data = good
                // The first four bytes are the key of a PAK archive.
                for _ in 0...random.nextInt(4) { data[4 + random.nextInt(min(data.count - 4, round % 2 == 0 ? 60 : 1000))] = UInt8(random.nextInt(256)) }
                if round % 7 == 0 { data.removeLast(random.nextInt(data.count)) }
                let file = FakeFile("x", data)
                _ = DiscSamples.attempt { try PakJobs.read(file).count.description + PakJobs.extract(file, FakeFolder("target"), nil, Operation()).message }
                _ = DiscSamples.attempt { try StarJobs.read(file).count.description + StarJobs.extract(file, FakeFolder("target"), nil, Operation()).message }
            }
        }
    }

    func testFindsTheFilesOfAManifestWithNamesAboveTheirFolder() throws {
        let sources = [PakSource(path: "main.bin", ident: "MAIN"), PakSource(path: "..\\FONT\\A.FNT", ident: "FONT")]
        let root = try writeFiles("root", "Other/main.bin|1|5\nDisc/main.bin|2|6\nDisc2/FONT/A.FNT|3|7")
        func create(_ name: String) -> String {
            DiscSamples.attempt {
                let archive = try PakArchive.create(sources, root, folder, name, Operation())
                return try use(PakArchive.open(archive)) { $0.entries.map { String($0.size) }.joined(separator: ", ") }
            }
        }
        XCTAssertEqual(create("Disc.pak"), "! Some names in the manifest begin with \"..\". Choose the folder that contains all files.")
        try root.with("font/a.fnt", bytes(8))
        // The folder with the name of the archive counts first, then the others.
        XCTAssertEqual(create("Disc.pak"), "6, 8")
        XCTAssertTrue(["5, 8", "6, 8"].contains(create("Third.pak")))
        let above = [PakSource(path: String(repeating: "../", count: 9) + "a", ident: "ABCD")]
        XCTAssertEqual(userMessage { try PakArchive.create(above, root, folder, "Third.pak", Operation()) }, "Third.pak contains names that point outside of the target folder.")
    }

    // MARK: STAR

    func testCreatesReadsAndExtractsStarPackages() throws {
        let root = try writeFiles("star", XCTUnwrap(expected["star.files"]))
        let (operation, log) = DiscSamples.logged()
        let (star, count) = try StarArchive.create(root, folder, "Update.star", operation)
        XCTAssertEqual("\(count)\n\(try DiscSamples.describe([star]))\n\(log.lines.joined(separator: "\n"))", expected["star.created"])
        XCTAssertEqual(try StarArchive.read(star).map { "\($0.path)|\($0.offset)|\($0.size)|\($0.sha1)" }.joined(separator: "\n"), expected["star.entries"])
        log.lines = []
        let target = try folder.newFolder()
        let extracted = try StarArchive.extract(star, target, operation, selection: [0, 2, 5, 6, 15])
        XCTAssertEqual("\(extracted)\n\(try listing(target))\n\(log.lines.joined(separator: "\n"))", expected["star.extracted"])
    }

    func testTellsWhatIsWrongWithDamagedStarPackages() throws {
        let samples = expected.filter { $0.key.hasPrefix("starbad ") }
        XCTAssertGreaterThan(samples.count, 3)
        for (key, value) in samples {
            let file = try folder.with("damaged.star", damage("small.star", key.substringAfter(" ")))
            let target = try folder.newFolder()
            let entries = DiscSamples.attempt { try StarArchive.read(file).map { "\($0.path)|\($0.size)" }.joined(separator: "\n") }
            XCTAssertEqual(entries + "\n" + DiscSamples.attempt { "\(try StarArchive.extract(file, target, Operation())) \(try listing(target))" }, value, key)
        }
    }

    func testRefusesLongPathsAndLeavesThePackageItselfOut() throws {
        func create(_ length: Int) throws -> String {
            let root = try folder.newFolder()
            try root.with(String(repeating: "a", count: 120) + "/" + String(repeating: "b", count: length), bytes(1))
            return DiscSamples.attempt { String(try StarArchive.create(root, folder, "long.star", Operation()).count) }
        }
        XCTAssertEqual(try create(127), expected["star.long"])
        XCTAssertEqual(try create(126), expected["star.longest"])
        let root = try folder.newFolder("root")
        let empty = DiscSamples.attempt { try StarArchive.create(root, folder, "x.star", Operation()).archive.name }
        XCTAssertEqual(empty.replacingOccurrences(of: root.location, with: "FOLDER"), expected["star.empty"])
        try root.with("a.bin", bytes(5))
        let first = try StarArchive.create(root, root, "Root.star", Operation()).archive.readAll()
        XCTAssertEqual(try StarArchive.create(root, root, "Root.star", Operation()).archive.readAll(), first)
    }

    /// The system stores "Ü" as two characters when Foundation creates the name. The package needs one, like the packages of the desktop program.
    func testStoresLettersWithMarksAsOneCharacter() throws {
        let root = try folder.newFolder("root")
        let path = "\u{DC}bung/\u{E4}.bin"
        try FileManager.default.createDirectory(atPath: root.path + "/\u{DC}bung", withIntermediateDirectories: true)
        XCTAssertTrue(FileManager.default.createFile(atPath: root.path + "/" + path, contents: Data([1, 2, 3])))
        // Without two characters on the drive, this test would prove nothing.
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: root.path).map(\.utf8Bytes), ["U\u{308}bung".utf8Bytes])

        XCTAssertEqual(try root.walk().map(\.path.utf8Bytes), ["\u{DC}bung".utf8Bytes, path.utf8Bytes])
        let star = try StarArchive.create(root, folder, "marks.star", Operation()).archive
        XCTAssertEqual(try star.readAll().part(8, path.utf8.count + 3), path.utf8Bytes + [1, 2, 3])
        XCTAssertEqual(try StarArchive.read(star).map(\.path.utf8Bytes), [path.utf8Bytes])
        // Both forms lead to the file.
        XCTAssertEqual(try root.fileAt(path)?.size, 3)
        XCTAssertEqual(try root.fileAt("U\u{308}bung/a\u{308}.bin")?.size, 3)
    }

    // MARK: Both

    func testSuggestsNamesAndTellsTheResults() throws {
        let star = try folder.with("Update.star", DiscSamples.resource("small.star"))
        let pak = try folder.with("Disc.pak", DiscSamples.resource("plain.pak"))
        XCTAssertEqual(StarJobs.folderName(star.name), "Update_extracted")
        XCTAssertEqual(StarJobs.archiveName("Update_extracted"), "Update.star")
        XCTAssertEqual(StarJobs.archiveName("_extracted"), "_extracted.star")
        XCTAssertEqual([PakJobs.folderName(pak.name), PakJobs.manifestName(pak.name), PakJobs.archiveName("Disc.txt")], ["Disc_extracted", "Disc.txt", "Disc.pak"])
        XCTAssertEqual(try StarJobs.read(star).map(\.path), ["a.bin", "b/c.bin", "metadata.xml"])
        XCTAssertEqual(try PakJobs.read(pak).map(\.kind), ["KIN0", "KIN1", "KIN2"])

        let target = try folder.newFolder("target")
        XCTAssertNil(try StarJobs.existing(star, target, nil, Operation()))
        XCTAssertEqual(try StarJobs.extract(star, target, [1], Operation()).message, "1 file was extracted and checked.")
        XCTAssertEqual(try StarJobs.existing(star, target, nil, Operation())?.question, "c.bin is already in the output folder.")
        XCTAssertNil(try StarJobs.existing(star, target, [0, 2], Operation()))
        XCTAssertEqual(try StarJobs.extract(star, target, nil, Operation()).message, "3 files were extracted and checked.")
        XCTAssertEqual(try StarJobs.existing(star, target, nil, Operation())?.question, "3 of these files are already in \(target.location).")
        XCTAssertEqual(try StarJobs.create(target, folder, "again.star", Operation()).message, "again.star with 3 files was created.")
        XCTAssertEqual(try DiskFile(folder.path + "/again.star").readAll(), try star.readAll())

        let result = try PakJobs.extract(pak, target, nil, Operation())
        XCTAssertEqual(result.message, "3 files were extracted. 1 of them has a wrong checksum. The archive is damaged. The log shows which one.")
        XCTAssertTrue(result.isWarning)
        XCTAssertEqual(try PakJobs.extract(pak, target, [0], Operation()).message, "1 file was extracted.")
        XCTAssertEqual(try PakJobs.saveManifest(pak, folder, "Disc.txt").message, "Disc.txt was saved.")
        XCTAssertEqual(try DiskFile(folder.path + "/Disc.txt").readAll().text(encoding: .isoLatin1), "file0.bin;KIN0\nfile1.bin;KIN1\n/abs/né:w.bin;KIN2\n")
        let manifest = try folder.with("New.txt", "file0.bin;KIN0\nfile1.bin;KIN1\n".utf8Bytes)
        XCTAssertEqual(try PakJobs.create(manifest, target, folder, "New.pak", Operation()).message, "New.pak with 2 files was created.")
    }

    func testDoesNotReplaceTheArchiveWithOneOfItsFiles() throws {
        let root = try folder.newFolder("root")
        let message = "The new files would have the same names as the source files. Choose another name or folder."
        try root.with("Same.star", bytes(3))
        let star = try StarArchive.create(root, folder, "Same.star", Operation()).archive
        XCTAssertEqual(userMessage { try StarArchive.extract(star, folder, Operation()) }, message)
        try root.with("Same.pak", bytes(3))
        let pak = try PakArchive.create([PakSource(path: "Same.pak", ident: "ABCD")], root, folder, "Same.pak", Operation())
        XCTAssertEqual(userMessage { try use(PakArchive.open(pak)) { try $0.extract(folder, Operation()) } }, message)
    }

    func testLeavesNothingBehindWhenItIsCancelled() throws {
        let root = try writeFiles("root", "a.bin|1|10\nb.bin|2|600000")
        let target = try folder.newFolder("target")
        let sources = [PakSource(path: "a.bin", ident: "AAAA"), PakSource(path: "b.bin", ident: "BBBB")]
        let works: [(Operation) throws -> Void] = [
            { _ = try StarArchive.create(root, target, "x.star", $0) }, { _ = try PakArchive.create(sources, root, target, "x.pak", $0) },
        ]
        for work in works {
            var operation: Operation!
            operation = Operation { _ in operation.cancel() }
            assertThrows(CancellationException.self) { try work(operation) }
            XCTAssertEqual(try target.names(), [])
        }
    }

    /// Creates files from lines "path|seed|size".
    private func writeFiles(_ name: String, _ list: String) throws -> DiskFolder {
        let root = try folder.newFolder(name)
        for line in list.components(separatedBy: "\n") {
            let parts = line.components(separatedBy: "|")
            try root.with(parts[0], DiscSamples.noise(XCTUnwrap(Int(parts[1])), XCTUnwrap(Int(parts[2]))))
        }
        return root
    }

    private func damage(_ name: String, _ change: String) throws -> [UInt8] { try damage(DiscSamples.resource(name), change) }

    private func damage(_ data: [UInt8], _ change: String) throws -> [UInt8] {
        if change.hasPrefix("cut") { return data.part(0, try XCTUnwrap(Int(change.substringAfter(" ")))) }
        var data = data
        for one in change.components(separatedBy: ",") {
            data[try XCTUnwrap(Int(one.substringBefore(":")))] = UInt8(truncatingIfNeeded: try XCTUnwrap(Int(one.substringAfter(":"))))
        }
        return data
    }

    private func listing(_ root: DiskFolder) throws -> String {
        try root.walk().compactMap { path, entry in (entry as? StorageFile).map { (path, $0) } }.sorted { $0.0.utf16.lexicographicallyPrecedes($1.0.utf16) }
            .map { path, file in "\(path)|\(file.size)|\(DiscSamples.sha1(try file.readAll()).prefix(12))" }.joined(separator: "\n")
    }
}
