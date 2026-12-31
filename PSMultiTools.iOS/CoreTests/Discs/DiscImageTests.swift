import XCTest
@testable import Core

/// Reads images with ISO 9660 and UDF in all containers and compares the files with the results of the desktop program.
final class DiscImageTests: XCTestCase {
    private let expected = try! DiscSamples.expected("images.txt")

    func testListsTheFilesOfIso9660Images() throws {
        for name in ["ps1", "many", "extents"] { XCTAssertEqual(try dump(DiscImage.open(MemorySource(DiscSamples.resource("\(name).iso.gz")))), expected[name], name) }
    }

    func testListsTheFilesOfUdfImages() throws {
        for name in ["udf", "udf2", "udf250"] {
            let image = MemorySource(try DiscSamples.resource("\(name).iso.gz"))
            // The list of parts of this file continues in another block.
            XCTAssertEqual(try DiscImage.open(image).readFile("more.bin"), DiscSamples.numbers(2000, 5000), name)
            XCTAssertEqual(try dump(DiscImage.open(image)), expected[name], name)
        }
    }

    /// PS2 discs have files over 1 GB in one part, although its length only has 30 bits. The two bits above tell the kind of the part, for example that it is empty.
    func testFindsLargeFilesOfPs2Discs() throws {
        for size in [1 << 30, 0x6000_1234, 0xFDCB_A987] {
            var image = try DiscSamples.resource("udf.iso.gz")
            func read() throws -> DiscEntry { try XCTUnwrap(try DiscImage.open(MemorySource(image)).find("long.bin")) }
            let parts = try read().parts
            let part = try XCTUnwrap(parts.first)
            XCTAssertEqual(parts.count, 1)
            // Its size stands in the entry and in the list of parts, which is at the end of the entry.
            let entries = stride(from: 0, to: image.count, by: 2048).filter { [261, 266].contains(image.u16le($0)) && image.i64le($0 + 56) == part.length && image.u8($0 + 34) & 7 < 2 }
            XCTAssertEqual(entries.count, 1)
            let fields = entries[0] + (image.u16le(entries[0]) == 261 ? 168 : 208)
            let list = fields + 8 + image.u32le(fields)
            XCTAssertEqual(image.u32le(list), part.length)
            image.putI64le(entries[0] + 56, size)
            image.putI32le(list, size)
            let file = try read()
            XCTAssertEqual(file.size, size)
            XCTAssertEqual(file.parts, [DiscPart(offset: part.offset, length: size)])
        }
    }

    func testChoosesBetweenTwoFileSystems() throws {
        let folder = try temporaryFolder()
        for name in ["both", "bridge", "ps1"] {
            let file = try folder.with("\(name).iso", DiscSamples.resource("\(name).iso.gz"))
            XCTAssertEqual(try dump(DiscImage.open(file)), expected[name], name)
            if let udf = expected["\(name).udf"] { XCTAssertEqual(try dump(DiscImage.open(file, preferUdf: true)), udf, name) }
        }
    }

    func testOpensAllKindsOfImages() throws {
        let folder = try temporaryFolder()
        let near = Neighbours(folder: folder)
        let iso = try DiscSamples.resource("ps1.iso.gz")
        let raw = DiscSamples.raw(iso, 2)
        let files: [(String, [UInt8])] = [
            ("mode2.bin", raw),
            ("mode1.img", DiscSamples.raw(iso, 1)),
            ("sub.img", DiscSamples.raw(iso, 2, size: 2448)),
            ("sub1.img", DiscSamples.raw(iso, 1, size: 2448)),
            ("early.bin", DiscSamples.raw(bytes(150 * 2048) + iso, 2, firstSector: 0)),
            ("part.bin", (0..<iso.count / 2048 * 2336).map { raw[$0 / 2336 * 2352 + 16 + $0 % 2336] }),
            ("short.bin", raw.part(0, raw.count - 3000)),
            ("cut.bin", raw.part(0, 20 * 2352)),
            ("cut.iso", iso.part(0, 20 * 2048)),
            ("noise.iso", DiscSamples.noise(4, 100_000)),
            ("tiny.iso", DiscSamples.noise(4, 10)),
            ("none.iso", []),
        ]
        for (name, data) in files {
            let file = try folder.with(name, data)
            XCTAssertEqual(DiscSamples.attempt { try short(dump(DiscImage.open(file))) }, expected["container.\(name)"], name)
            XCTAssertEqual(try DiscIds.find(file) ?? "null", expected["container.\(name).id"], name)
        }
        for (name, track) in [("mode2.cue", "MODE1/2352"), ("sound.cue", "AUDIO"), ("gone.cue", "MODE1/2352")] {
            let bin = name == "gone.cue" ? "nothing.bin" : "mode2.bin"
            let cue = try folder.with(name, "FILE \"\(bin)\" BINARY\r\n  TRACK 01 \(track)\r\n    INDEX 01 00:00:00\r\n".utf8Bytes)
            XCTAssertEqual(DiscSamples.attempt { try short(dump(DiscImage.open(cue, near: near))) }, expected["container.\(name)"], name)
        }

        let source = try folder.with("ps1.iso", iso)
        let vcd = try PopsImage.create(CueSheet.fromImage(DiskFile(folder.path + "/mode2.bin")), folder, "game.VCD", PopsOptions(), Operation())
        XCTAssertEqual(try short(dump(DiscImage.open(vcd))), expected["container.game.VCD"])
        XCTAssertEqual(try DiscSamples.sha1(vcd.open()), expected["container.game.VCD.sha1"])
        for (name, format) in [("ps1.cso", CompressedIsoFormat.cso), ("ps1.zso", .zso), ("ps1v2.cso", .cso2)] {
            XCTAssertEqual(try short(dump(DiscImage.open(CompressedIso.compress(source, folder, name, Operation(), format: format)))), expected["container.\(name)"], name)
        }
    }

    func testFindsAndReadsFilesByPath() throws {
        let disc = try DiscImage.open(MemorySource(DiscSamples.resource("ps1.iso.gz")))
        defer { disc.close() }
        XCTAssertEqual(try disc.find("\\data\\sub/deep.txt;1")?.path, "DATA/SUB/DEEP.TXT")
        XCTAssertEqual(try disc.readFile("DATA/SUB/DEEP.TXT")?.text(), "deep")
        XCTAssertEqual(try disc.readFile("DATA/SUB/DEEP.TXT", maxSize: 2)?.text(), "de")
        XCTAssertEqual(try disc.openFile("data/sub/deep.txt")?.readAll().text(), "deep")
        XCTAssertTrue(try disc.fileExists("SYSTEM.CNF") && disc.folderExists("DATA/SUB") && disc.folderExists("") && !disc.fileExists("DATA"))
        XCTAssertFalse(try disc.folderExists("SYSTEM.CNF") || disc.fileExists("NOTHING/HERE.BIN") || disc.folderExists("NOTHING"))
        XCTAssertNil(try disc.readFile("DATA"))
        XCTAssertEqual(try disc.files(folder: "/DATA/").map(\.path), ["DATA/EMPTY.BIN", "DATA/MOVIE.STR", "DATA/SUB"])
    }

    /// A folder deep in the disc is found, also when nobody has looked at the folders above it.
    func testFindsFoldersInAnyOrder() throws {
        let data = MemorySource(try DiscSamples.resource("ps1.iso.gz"))
        XCTAssertEqual(try DiscImage.open(data).files(folder: "data/sub").map(\.path), ["DATA/SUB/DEEP.TXT"])
        XCTAssertFalse(try DiscImage.open(data).folderExists("data/none/sub"))
        XCTAssertNil(try DiscImage.open(data).find("data/none/sub"))
    }

    func testReadsJolietNamesWhenTheyAreWanted() throws {
        let files = try XCTUnwrap(try Iso9660Files.read(MemorySource(DiscSamples.resource("ps1.iso.gz")), preferJoliet: true))
        XCTAssertEqual(try files.list("")?.map(\.path), ["A long file name.text", "DATA", "SLES_012.34", "SYSTEM.CNF"])
        XCTAssertEqual(files.sectorCount, 40)
    }

    /// Point 17 of the list of faults: damaged UDF discs led to all kinds of technical errors.
    func testTellsThatAUdfDiscIsDamaged() throws {
        let folder = try temporaryFolder()
        let good = try DiscSamples.resource("udf.iso.gz")
        func problem(_ data: [UInt8]) throws -> String {
            let file = try folder.with("game.iso", data)
            return DiscSamples.attempt {
                let disc = try DiscImage.open(file)
                defer { disc.close() }
                return try disc.files(recursive: true).map { entry in
                    entry.isFolder ? entry.path : DiscSamples.attempt { try entry.path + " " + String(disc.openFile(entry).readAll().count) }
                }.joined(separator: "\n")
            }
        }
        let complete = try problem(good)
        XCTAssertFalse(complete.contains("!"))
        let unreadable = "! game.iso is not a readable disc image. It has no file system that PS Multi Tools can read (ISO 9660 or UDF)."
        // The place that describes the disc, and the end of the file
        var data = good
        for i in 256 * 2048..<257 * 2048 { data[i] = 0 }
        XCTAssertEqual(try problem(data), unreadable)
        XCTAssertEqual(try problem(good.part(0, 200 * 2048)), unreadable)
        // The description of each file and folder
        let tag: [UInt8] = [5, 1]
        let entries = stride(from: 0, to: good.count, by: 2048).filter { good.hasAt($0, tag) && good.u16le($0 + 2) <= 3 }
        XCTAssertGreaterThan(entries.count, 5)
        var results: [String] = []
        for entry in entries {
            data = good
            data[entry] = 0
            results.append(try problem(data))
        }
        XCTAssertEqual(results[0], unreadable)
        XCTAssertTrue(results.contains("! The disc is damaged."))
        // Only the file that was deleted does not matter.
        XCTAssertEqual(results.filter { !$0.contains("! ") }, [complete])
    }

    /// Damaged images lead to a message in any case, never to a crash.
    func testSurvivesAllKindsOfDamage() throws {
        var random = JavaRandom(9)
        for (name, start) in [("udf", 0), ("udf2", 0), ("udf250", 0), ("bridge", 0), ("ps1", 16 * 2048), ("extents", 16 * 2048), ("many", 16 * 2048)] {
            let good = try DiscSamples.resource("\(name).iso.gz")
            // Only the used places matter.
            let used = good.indices.filter { $0 >= start && good[$0] != 0 }
            var opened = 0
            for round in 0..<700 {
                var data = good
                for _ in 0...random.nextInt(3) {
                    let place = used[random.nextInt(used.count)]
                    data[place] = random.nextInt(2) == 0 ? UInt8(random.nextInt(256)) : [0, 1, 0x7F, 0x80, 0xFF][random.nextInt(5)]
                }
                if round % 10 == 0 { data.removeLast(random.nextInt(data.count)) }
                do {
                    let disc = try DiscImage.open(MemorySource(data))
                    opened += 1
                    _ = disc.volumeLabel
                    for entry in try disc.files(recursive: true) where !entry.isFolder {
                        _ = DiscSamples.attempt { try disc.readFile(entry.path, maxSize: 5000)?.count.description ?? "" }
                        let source = disc.openFile(entry)
                        var buffer = bytes(100)
                        _ = DiscSamples.attempt { try source.read(max(0, source.size - 50), &buffer).description }
                    }
                    _ = try DiscIds.read(disc)
                } catch let error where error is UserException || error is EOFException {
                    continue
                }
            }
            XCTAssertGreaterThan(opened, 100, name)
        }
    }

    private func dump(_ disc: DiscImage) throws -> String {
        defer { disc.close() }
        var text = "\(disc.format) \(disc.volumeLabel) \(disc.data.size)\n"
        for entry in try disc.files(recursive: true) {
            text += "\(entry.path)|\(entry.isFolder ? "folder" : "file")|\(entry.size)|\(entry.firstSector)|"
            if !entry.isFolder { text += DiscSamples.attempt { String(try DiscSamples.sha1(disc.openFile(entry)).prefix(12)) } }
            text += "\n"
        }
        return text
    }

    /// The first line and a checksum for the others.
    private func short(_ dump: String) -> String { dump.substringBefore("\n") + " " + DiscSamples.sha1(("\n" + dump.substringAfter("\n")).utf8Bytes) }
}
