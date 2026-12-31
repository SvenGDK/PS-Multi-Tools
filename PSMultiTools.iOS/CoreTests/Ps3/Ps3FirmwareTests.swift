import XCTest
@testable import Core

/// Signed programs, firmware files and their archives. The text files next to them hold the result, the log and the hashes of all files that the desktop program creates.
final class Ps3FirmwareTests: XCTestCase {
    private func resource(_ name: String) throws -> [UInt8] { try Expected.bytes("media/" + name) }

    private func expected(_ name: String) throws -> String { try resource("\(name).txt").text().replacingOccurrences(of: "\r\n", with: "\n") }

    private func shortHash(_ data: [UInt8]) -> String { sha256(data).toHex(0, 16) }

    /// A file of the desktop program, or its changed content.
    private func file(_ name: String, _ data: [UInt8]? = nil) throws -> DiskFile { try temporaryFolder().testFile(name, data ?? resource(name)) }

    /// Writes result, log and created files down like the reference program does.
    private func run(_ action: (StorageFolder, Operation) throws -> String) throws -> String {
        let folder = try temporaryFolder()
        let log = TestLog()
        let result: String
        do {
            result = try action(folder, Operation(onLog: log.add))
        } catch let error where error is UserException || error is EOFException {
            result = describe(error)
        }
        let files = try folder.testTree().compactMap { path, file in try file.map { "+ \(path) \(shortHash(try $0.readAll()))" } }
        var lines = ["= \(result)"]
        lines += log.lines.map { "- \($0)" }
        lines += files.sorted()
        return lines.joined(separator: "\n") + "\n"
    }

    /// Runs a reader on changed and cut copies of a file. Only errors for the user may come out.
    private func checkDamaged(_ data: [UInt8], _ rounds: Int, _ read: ([UInt8]) throws -> Void) {
        var random = JavaRandom(1)
        for round in 0..<rounds {
            var copy = round % 3 == 0 ? Array(data.prefix(random.nextInt(data.count + 1))) : data
            if round % 3 != 0 {
                // Damage near the start hits the tables, damage elsewhere the content.
                let limit = round % 3 == 1 ? min(data.count, 512) : data.count
                for _ in 0..<1 + random.nextInt(8) { copy[random.nextInt(limit)] = random.nextInt(3) == 0 ? 255 : UInt8(truncatingIfNeeded: random.nextInt()) }
            }
            do {
                try read(copy)
            } catch let error where error is UserException || error is EOFException {
                // The expected answers. Both have a text for the user.
            } catch {
                XCTFail("Round \(round) ends with \(error)")
            }
        }
    }

    func testExtractsPs3FirmwareWithItsArchivesLikeTheDesktopProgram() throws {
        let text = try run { folder, operation in
            try use(Ps3PupFile.open(file("ps3.pup"))) { pup in
                try pup.extract(folder, true, operation)
                return "\(pup.version) \(pup.packageVersion) \(pup.imageVersion) \(pup.entries.count)"
            }
        }
        XCTAssertEqual(text, try expected("ps3.pup"))
        XCTAssertEqual(try Ps3PupExtractor.describe(file("ps3.pup")), "Firmware 4.92, 24.3 KB, 7 files")
        let folder = try temporaryFolder()
        XCTAssertEqual(try Ps3PupExtractor.extract(file("ps3.pup"), folder, false, Operation()).message, "Firmware 4.92 was unpacked: 7 files.")
        XCTAssertEqual(folder.testNames.count, 7)
    }

    func testAnswersDamagedPs3FirmwareWithAnError() throws {
        XCTAssertEqual(userMessage { try Ps3PupExtractor.describe(file("a", bytes(100))) }, "a is not a PS3 firmware file.")
        let data = try resource("ps3.pup")
        var wrong = data
        wrong.putI64be(24, -1)
        XCTAssertEqual(userMessage { try Ps3PupFile.open(file("a", wrong)) }, "The firmware file is damaged or incomplete.")
        XCTAssertEqual(userMessage { try Ps3PupFile.open(file("a", data.dropLast())) }, "The firmware file is damaged or incomplete.")
        checkDamaged(data, 500) { _ = try Ps3PupExtractor.extract(FakeGameFile("a", $0), FakeGameFolder("target"), true, Operation()) }
    }

    func testDoesNotWriteArchiveEntriesOutsideOfTheFolder() throws {
        var data = try resource("ps3.pup")
        let archive = try use(Ps3PupFile.open(file("a", data))) { try XCTUnwrap($0.entries.first { $0.name == "vsh.tar" }) }
        // The word "ustar" or the right checksum makes a valid header, so the checksum follows the new name.
        let start = archive.offset
        data.put(start, "../../evil.txt".utf8Bytes + bytes(86))
        let sum = TarHeader.checksum(data.part(start, 512))
        data.put(start + 0x94, (String(sum, radix: 8).padStart(6, "0") + "\0 ").utf8Bytes)
        let folder = try temporaryFolder()
        let target = try folder.testFolder("a/b")
        XCTAssertEqual(
            userMessage { try Ps3PupExtractor.extract(file("a", data), target, true, Operation()) }, "The entry \"../../evil.txt\" points outside of the target folder.")
        XCTAssertFalse(try folder.testTree().contains { $0.path.hasSuffix("evil.txt") })
    }

    func testWritesTheSameReportsAboutSignedProgramsAsTheDesktopProgram() throws {
        for name in ["wide.self", "narrow.self"] { XCTAssertEqual(try run { _, _ in SelfReport.create(try SelfFile.read(file(name))) }, try expected(name)) }
        let wide = try SelfFile.read(file("wide.self"))
        XCTAssertEqual(wide.firmwareText, "2.57")
        XCTAssertEqual(wide.firmware, 25_700)
        XCTAssertEqual(wide.contentId, "EP0001-NPEB00001_00-0123456789ABCDEF")
        XCTAssertEqual(try resource("wide.self").i64be(XCTUnwrap(wide.firmwarePosition)), 25_700)
        let narrow = try SelfFile.read(file("narrow.self"))
        XCTAssertNil(narrow.firmware)
        XCTAssertEqual(narrow.firmwareText, "")
    }

    func testReadsSeveralProgramsAndListsThoseThatFail() throws {
        let files = [try file("wide.self"), try file("b.self", bytes(500)), try file("narrow.self"), DiskFile("/none/c.self")]
        let result = try SelfReport.of(files)
        XCTAssertEqual(result.errors, ["b.self: This is not a signed PS3 program. It has no SCE header.", "c.self: A file does not exist."])
        XCTAssertTrue(result.text.hasPrefix("\(files[0].path)\n\nSELF header\n"))
        XCTAssertTrue(result.text.contains("\(SelfReport.separator)\(files[2].path)\n\nSELF header\n"))
    }

    func testAnswersDamagedProgramsWithAnError() throws {
        let data = try resource("wide.self")
        func changed(_ offset: Int, _ value: UInt8) -> String {
            var copy = data
            copy[offset] = value
            return userMessage { try SelfFile.read(MemorySource(copy)) }
        }
        XCTAssertEqual(changed(11, 2), "This is a revoke list, not a program.")
        XCTAssertEqual(changed(11, 3), "This is a system package, not a program.")
        XCTAssertEqual(changed(11, 9), "The file type 9 is unknown. Only SELF and SPRX files can be read.")
        XCTAssertEqual(changed(7, 3), "This program is not for the PS3.")
        XCTAssertEqual(changed(0x90, 0), "The program is damaged: it has no ELF header.")
        XCTAssertEqual(changed(0x28, 0x7F), "The program is damaged or incomplete: its header points outside of the file.")
        XCTAssertEqual(userMessage { try SelfFile.read(MemorySource(Array(data.prefix(50)))) }, "The program is damaged or incomplete: its header points outside of the file.")
        for name in ["wide.self", "narrow.self"] { checkDamaged(try resource(name), 1500) { _ = SelfReport.create(try SelfFile.read(MemorySource($0))) } }
        // Every byte of the header with the largest and the smallest numbers.
        for i in 0..<0x70 {
            for value: UInt8 in [0, 0x7F, 0x80, 0xFF] {
                var copy = data
                copy[i] = value
                if let file = try? SelfFile.read(MemorySource(copy)) { _ = SelfReport.create(file) }
            }
        }
    }

    func testGivesArchivesTheOwnerOfTheFirmwareLikeTheDesktopProgram() throws {
        let archive = try file("archive.tar")
        let text = try run { _, operation in try TarFixer.fix(archive, operation).joined(separator: ",") }
        XCTAssertEqual(text + "+ \(shortHash(try archive.readAll()))\n", try expected("archive.tar"))
        let folder = try temporaryFolder()
        try folder.testFile("archive.tar.bak", bytes(3))
        let log = TestLog()
        let second = try file("archive.tar")
        XCTAssertEqual(try TarFixer.fix([second], folder, Operation(onLog: log.add)).message, "The headers of 7 entries were fixed.")
        // An older copy stays.
        XCTAssertEqual(try folder.fileAt("archive.tar.bak")?.size, 3)
        XCTAssertEqual(try folder.fileAt("archive.tar (2).bak")?.readAll(), try resource("archive.tar"))
        XCTAssertEqual(log.lines.first, "Copy: \(folder.path)/archive.tar (2).bak")
        // A second run finds nothing to change.
        let before = try second.readAll()
        _ = try TarFixer.fix([second], nil, Operation())
        XCTAssertEqual(try second.readAll(), before)
        XCTAssertEqual(folder.testNames.count, 2)
    }

    func testChangesNothingInAnArchiveThatIsDamaged() throws {
        let data = try resource("archive.tar")
        XCTAssertEqual(userMessage { try TarFixer.fix(file("a.tar", [UInt8](repeating: 1, count: 2000)), Operation()) }, "a.tar is not a TAR archive.")
        var damaged = data
        damaged.put(data.count - 1536, [UInt8](repeating: UInt8(ascii: "x"), count: 1536))
        let archive = try file("a.tar", damaged)
        let message = userMessage { try TarFixer.fix(archive, Operation()) }
        XCTAssertTrue(Pattern("The archive is damaged: there is no valid entry at position [0-9]+\\. Nothing was changed\\.").matches(message), message)
        XCTAssertEqual(try archive.readAll(), damaged)
        let folder = try temporaryFolder()
        checkDamaged(data, 600) { changed in
            let copy = try folder.testFile("a.tar", changed)
            do {
                _ = try TarFixer.fix(copy, Operation())
            } catch let error as UserException {
                XCTAssertEqual(try copy.readAll(), changed)
                throw error
            }
        }
    }

    func testLeavesNoPartialFilesWhenItIsCancelled() throws {
        let operation = Operation()
        operation.cancel()
        let folder = try temporaryFolder()
        assertThrows(CancellationException.self) { try Ps3PupExtractor.extract(self.file("ps3.pup"), folder, true, operation) }
        let archive = try file("archive.tar")
        assertThrows(CancellationException.self) { try TarFixer.fix([archive], folder, operation) }
        XCTAssertEqual(try archive.readAll(), try resource("archive.tar"))
        XCTAssertEqual(folder.testNames, [])
    }

    /// Archives with names that are only valid with the longest forms, and entries that are neither files nor folders.
    func testReadsOtherFormsOfArchives() throws {
        func entry(_ name: String, _ size: Int, _ type: String, prefix: String = "", isWideSize: Bool = false) -> [UInt8] {
            var header = bytes(512)
            header.put(0, name.utf8Bytes)
            header.put(0x7C, (String(size, radix: 8).padStart(11, "0")).utf8Bytes)
            if isWideSize {
                header.put(0x7C, bytes(12))
                header[0x7C] = 0x80
                header.putI64be(0x80, size)
            }
            header.put(0x88, (String(1_600_000_000, radix: 8).padStart(11, "0")).utf8Bytes)
            header.put(0x9C, type.utf8Bytes)
            header.put(0x101, "ustar\0".utf8Bytes)
            header.put(0x159, prefix.utf8Bytes)
            header.put(0x94, (String(TarHeader.checksum(header), radix: 8).padStart(6, "0") + "\0 ").utf8Bytes)
            return header
        }
        let archive = [
            entry("dir", 0, "5"), entry("old/", 0, "0"), entry("file", 3, "0", prefix: "deep/er", isWideSize: true), "abc".utf8Bytes, bytes(509),
            entry("link", 0, "2"), bytes(1024),
        ].flatMap { $0 }
        let folder = try temporaryFolder()
        XCTAssertEqual(try TarArchive.extract(MemorySource(archive), "a.tar", folder, Operation()), 1)
        XCTAssertEqual(try folder.testTree().map(\.path), ["deep", "deep/er", "deep/er/file", "dir", "old"])
        let file = try XCTUnwrap(folder.fileAt("deep/er/file"))
        XCTAssertEqual(try file.readAll(), "abc".utf8Bytes)
        XCTAssertEqual(file.modified, 1_600_000_000_000)
        func message(_ data: [UInt8]) -> String { userMessage { try TarArchive.extract(MemorySource(data), "b.tar", folder, Operation()) } }
        XCTAssertEqual(message([UInt8](repeating: 1, count: 600)), "b.tar is not a readable archive.")
        XCTAssertEqual(message(entry("a", Int.max, "0", isWideSize: true)), "b.tar is damaged or uses an unknown compression method.")
    }
}
