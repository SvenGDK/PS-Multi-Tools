import XCTest
@testable import Core

/// The text files next to the firmware files hold the result, the log and the hashes of all files that the desktop version creates.
final class PupFileTests: XCTestCase {
    private func file(_ name: String) throws -> FormatSamples.File { FormatSamples.File(name, try FormatSamples.resource(name)) }

    /// Writes result, log and created files down like the reference program does.
    private func run(_ name: String, _ withTables: Bool) throws -> String {
        let folder = FormatSamples.Folder()
        folder.free = 1 << 40
        var log: [String] = []
        let result = try use(PupFile.open(file(name))) { pup in
            let result = try pup.extract(folder, withTables, Operation { log.append($0) })
            return "\(pup.isPs5 ? "True" : "False") \(pup.isContainer ? "True" : "False") \(result.written) \(result.failed.joined(separator: ","))"
        }
        let files = try folder.walk().compactMap { path, entry in (entry as? FormatSamples.File).map { "+ \(path) \(FormatSamples.shortHash($0.data))" } }.sorted()
        return (["= " + result] + log.map { "- " + $0 } + files).joined(separator: "\n") + "\n"
    }

    func testSplitsDecryptedUpdatesOfBothConsolesLikeTheDesktopVersion() throws {
        XCTAssertEqual(try run("ps4.pup", true), try FormatSamples.text("ps4.pup.txt"))
        XCTAssertEqual(try run("ps5.pup", false), try FormatSamples.text("ps5.pup.txt"))
        XCTAssertEqual(try PupExtractor.describe(file("ps4.pup")), "Decrypted PS4 update with 14 parts")
        XCTAssertEqual(try PupExtractor.describe(file("ps5.pup")), "Decrypted PS5 update with 8 parts")
    }

    func testSplitsADownloadedUpdateIntoItsFiles() throws {
        XCTAssertEqual(try run("update.pup", false), try FormatSamples.text("update.pup.txt"))
        XCTAssertEqual(try PupExtractor.describe(file("update.pup")), "Downloaded PS4 update with 2 encrypted files")
        let folder = FormatSamples.Folder()
        let result = try PupExtractor.extract(file("update.pup"), folder, false, Operation())
        XCTAssertEqual(result.message, "2 parts were written.")
        XCTAssertEqual(result.state, .good)
        XCTAssertEqual(folder.names, ["PS4UPDATE1.PUP", "PS4UPDATE2.PUP"])
    }

    func testNamesTheFolderAfterTheUpdate() {
        let names = ["PS4UPDATE1.PUP.dec", "ps5.dec", "PS4UPDATE.PUP", "update.bin", "update"]
        XCTAssertEqual(names.map(PupExtractor.folderName), ["PS4UPDATE1", "ps5", "PS4UPDATE", "update", "update"])
    }

    func testGoesOnAfterAPartThatIsDamaged() throws {
        var data = try FormatSamples.resource("ps5.pup")
        let first = try use(PupFile.open(FormatSamples.File("a", data))) { $0.parts[0] }
        XCTAssertTrue(first.isCompressed)
        // Behind the first two bytes, which decide whether the file is encrypted.
        for i in first.offset + 2..<first.offset + 60 { data[i] = 0xFF }
        let folder = FormatSamples.Folder()
        var log: [String] = []
        let result = try PupExtractor.extract(FormatSamples.File("a", data), folder, false, Operation { log.append($0) })
        XCTAssertEqual(result.message, "4 parts were written. 1 part could not be read: \(first.name).")
        XCTAssertEqual(result.state, .warning)
        XCTAssertTrue(log.contains("\(first.name) could not be unpacked: The compressed block is damaged."), log.joined(separator: "\n"))
        XCTAssertEqual(try folder.folder("parts").list().count, 4)
    }

    func testTellsEncryptedAndOtherFilesApart() throws {
        let encrypted = "a.PUP is encrypted or damaged. Only decrypted files can be split. They are created on a console and usually end with .PUP.dec."
        let data = try FormatSamples.resource("ps4.pup")
        func message(_ data: [UInt8]) -> String { userMessage { try PupExtractor.describe(FormatSamples.File("a.PUP", data)) } }
        // The place of a part is outside of the file.
        var changed = data
        changed.putI64le(0x28, 1 << 50)
        XCTAssertEqual(message(changed), encrypted)
        // The first compressed part does not start like zlib data.
        let first = try use(PupFile.open(FormatSamples.File("a", data))) { try XCTUnwrap($0.parts.first { $0.isCompressed && !$0.isBlocked }) }
        changed = data
        changed[first.offset] = 0
        XCTAssertEqual(message(changed), encrypted)
        XCTAssertEqual(message(bytes(100)), "a.PUP is not a PS4 or PS5 PUP file.")
        XCTAssertEqual(message(bytes(10)), "a.PUP is not a PUP file.")
        XCTAssertEqual(message(try FormatSamples.resource("update.pup").part(0, 2000)), "a.PUP is incomplete or damaged.")
        XCTAssertEqual(message("SLB2".utf8Bytes + bytes(96)), "a.PUP is empty.")
    }

    func testAnswersDamagedUpdatesWithAnError() throws {
        for name in ["ps4.pup", "ps5.pup", "update.pup"] {
            FormatSamples.checkDamaged(try FormatSamples.resource(name), 500) {
                _ = try PupExtractor.extract(FormatSamples.File("a", $0), FormatSamples.Folder(), true, Operation())
            }
        }
    }

    func testAsksForMoreSpaceInsteadOfFailingWithSizesThatAreTooLarge() throws {
        var data = try FormatSamples.resource("ps4.pup")
        // The sizes of all parts together do not fit into 64 bits.
        for i in 0..<14 { data.putI64le(0x38 + i * 0x20, Int.max) }
        let folder = FormatSamples.Folder()
        folder.free = 1000
        XCTAssertTrue(userMessage { try PupExtractor.extract(FormatSamples.File("a", data), folder, true, Operation()) }.hasPrefix("Not enough space in folder."))
        XCTAssertTrue(folder.names.isEmpty)
        // Without this check no part is written, and no table is loaded that does not exist.
        folder.free = nil
        XCTAssertEqual(try PupExtractor.extract(FormatSamples.File("a", data), folder, true, Operation()).state, .warning)
    }

    func testReadsNamesOfFilesWithOtherLetters() throws {
        var data = bytes(1024)
        data.put(0, "SLB2".utf8Bytes)
        data.putI32le(12, 2)
        for (i, name) in [[0x41, 0xFF, 0x2F, 0x42], [UInt8]()].enumerated() {
            data.putI32le(0x20 + i * 48, 1)
            data.putI32le(0x20 + i * 48 + 4, 16)
            data.put(0x20 + i * 48 + 16, name)
        }
        XCTAssertEqual(try use(PupFile.open(FormatSamples.File("a", data))) { $0.parts.map(\.name) }, ["A_-B", "part2.PUP"])
    }

    // Large files and cancelling

    /// A file whose content is only made up when it is read, so tests can use sizes that do not fit into memory.
    private final class LargeFile: StorageFile, RandomSource {
        let name = "large"
        let modified = 0
        let location = "large"
        let identity = "large"
        let size: Int
        private(set) var largestRead = 0
        private let head: [UInt8]

        init(_ head: [UInt8], _ size: Int) {
            self.head = head
            self.size = size
        }

        func open() throws -> RandomSource { self }

        func read(_ position: Int, _ buffer: UnsafeMutableRawPointer, _ count: Int) -> Int {
            if position >= size { return -1 }
            largestRead = max(largestRead, count)
            let used = min(count, size - position)
            buffer.initializeMemory(as: UInt8.self, repeating: 0, count: used)
            if position < head.count { head.withUnsafeBytes { buffer.copyMemory(from: $0.baseAddress! + position, byteCount: min(used, head.count - position)) } }
            return used
        }

        func edit() throws -> RandomTarget { throw IOException() }

        func replace(_ data: [UInt8]) throws { throw IOException() }

        func rename(_ name: String) throws -> StorageEntry { throw IOException() }

        func delete() throws { throw IOException() }
    }

    /// Counts what is written and ends the job after 20 MB.
    private final class CountingFolder: FormatSamples.Folder {
        private final class Output: PendingFile, RandomTarget {
            let folder: CountingFolder

            init(_ folder: CountingFolder) { self.folder = folder }

            var target: RandomTarget { self }

            var size: Int { folder.written }

            func read(_ position: Int, _ buffer: UnsafeMutableRawPointer, _ count: Int) -> Int { -1 }

            func write(_ position: Int, _ buffer: UnsafeRawPointer, _ count: Int) {
                folder.written += count
                if folder.written > 20 << 20 { folder.operation.cancel() }
            }

            func truncate(_ size: Int) {}

            func commit() throws -> StorageFile {
                XCTFail("The file is not complete.")
                throw IOException()
            }

            func close() {}
        }

        let operation = Operation()
        private(set) var written = 0

        override func create(_ name: String) throws -> PendingFile { Output(self) }
    }

    func testReadsLargeUpdatesInSmallPartsAndStopsWhenItIsCancelled() {
        let size = 3 << 30
        let file = LargeFile(head(1) + entry(6 << 20, 0x40, size, size), size + 0x40)
        let folder = CountingFolder()
        assertThrows(CancellationException.self) { try PupExtractor.extract(file, folder, false, folder.operation) }
        XCTAssertTrue((20 << 20...24 << 20).contains(folder.written), "\(folder.written)")
        XCTAssertLessThanOrEqual(file.largestRead, 1 << 20)
    }

    func testLeavesNoPartialFilesWhenItIsCancelled() throws {
        let operation = Operation()
        operation.cancel()
        let folder = FormatSamples.Folder()
        assertThrows(CancellationException.self) { try PupExtractor.extract(file("ps4.pup"), folder, true, operation) }
        XCTAssertTrue(folder.names.isEmpty)
    }

    // The checksum behind packed data

    private func head(_ count: Int) -> [UInt8] {
        var head = bytes(0x20)
        head.putI32le(0, 0x1D3D_154F)
        head.putU16le(0x18, count)
        return head
    }

    private func entry(_ flags: Int, _ offset: Int, _ storedSize: Int, _ size: Int) -> [UInt8] {
        var entry = bytes(0x20)
        entry.putI32le(0, flags)
        entry.putI64le(8, offset)
        entry.putI64le(16, storedSize)
        entry.putI64le(24, size)
        return entry
    }

    /// Data that has exactly this size after packing: noise, which cannot be made smaller, and zeros behind it.
    private func packed(_ size: Int) throws -> (plain: [UInt8], packed: [UInt8]) {
        for seed in 1...20 {
            var count = size - 40
            for _ in 0..<10 {
                let plain = noise(count, seed: UInt64(seed)) + bytes(1000)
                let packed = Zlib.pack(plain)
                if packed.count == size { return (plain, packed) }
                count -= packed.count - size
            }
        }
        throw IOException("No data has the size \(size).")
    }

    /// Reads a file with some parts through a source that passes on at most `most` bytes at once. Returns the content of the files, the names of the parts that failed
    /// and what the user reads about them.
    private func extract(_ data: [UInt8], _ most: Int = Int.max) throws -> (folder: FormatSamples.Folder, failed: [String], problems: [String]) {
        final class SlowFile: StorageFile {
            let file: FormatSamples.File
            let most: Int

            init(_ data: [UInt8], _ most: Int) {
                file = FormatSamples.File("a", data)
                self.most = most
            }

            var name: String { file.name }

            var size: Int { file.size }

            var modified: Int { 0 }

            var location: String { "" }

            var identity: String { "" }

            func open() throws -> RandomSource { FormatSamples.SlowSource(file.data, most) }

            func edit() throws -> RandomTarget { throw IOException() }

            func replace(_ data: [UInt8]) throws { throw IOException() }

            func rename(_ name: String) throws -> StorageEntry { throw IOException() }

            func delete() throws { throw IOException() }
        }
        let folder = FormatSamples.Folder()
        var log: [String] = []
        let failed = try use(PupFile.open(SlowFile(data, most))) { try $0.extract(folder, false, Operation { log.append($0) }).failed }
        return (folder, failed, log.filter { $0.contains("could not be unpacked") })
    }

    /// The desktop program missed a wrong checksum when it was not in memory yet after the last byte of the data.
    func testNoticesAWrongChecksumAtEverySize() throws {
        // The data is read in pieces of 64 KB, so the checksum of these sizes is before, on and behind the end of a piece.
        for size in Array(65_526...65_546) + Array(131_070...131_080) {
            let (plain, packed) = try packed(size)
            let start = head(1) + entry(6 << 20 | 8, 0x40, size, plain.count)
            let good = try extract(start + packed)
            XCTAssertEqual(good.failed, [], "\(size)")
            XCTAssertEqual(try good.folder.bytes("system_fs_image.img"), plain)
            for place in 1...4 {
                var wrong = packed
                wrong[size - place] ^= 1
                let bad = try extract(start + wrong)
                XCTAssertEqual(bad.failed, ["system_fs_image.img"], "\(size), byte \(place) from the end")
                XCTAssertEqual(bad.problems, ["system_fs_image.img could not be unpacked: The compressed block is damaged."])
                XCTAssertEqual(try bad.folder.count(), 0)
            }
        }
    }

    func testNoticesAWrongChecksumWhenTheDriveIsSlow() throws {
        let plain = noise(200) + bytes(5000)
        let packed = Zlib.pack(plain)
        let start = head(1) + entry(6 << 20 | 8, 0x40, packed.count, plain.count)
        for most in 1...packed.count + 1 {
            XCTAssertEqual(try extract(start + packed, most).failed, [], "\(most)")
            var wrong = packed
            wrong[packed.count - 1] ^= 1
            XCTAssertEqual(try extract(start + wrong, most).failed, ["system_fs_image.img"], "\(most)")
        }
    }

    /// The data is complete when only its checksum is missing, as before. Everything else that is too short fails.
    func testAcceptsDataWithoutItsChecksum() throws {
        let plain = noise(100_000)
        let packed = Zlib.pack(plain)
        for missing in 0...4 {
            let part = packed.part(0, packed.count - missing)
            let result = try extract(head(1) + entry(6 << 20 | 8, 0x40, part.count, plain.count) + part)
            XCTAssertEqual(try result.folder.bytes("system_fs_image.img"), plain)
        }
        let short = packed.part(0, packed.count - 100)
        XCTAssertEqual(try extract(head(1) + entry(6 << 20 | 8, 0x40, short.count, plain.count) + short).failed, ["system_fs_image.img"])
        // The data has another size than the part.
        for size in [70_000, plain.count - 1, plain.count + 1] {
            XCTAssertEqual(try extract(head(1) + entry(6 << 20 | 8, 0x40, packed.count, size) + packed).failed, ["system_fs_image.img"], "\(size)")
        }
    }

    /// A file with a part in blocks of 128 KB and its table. Returns also the place of each block and of the table.
    private func blocked(_ blocks: [[UInt8]], _ size: Int, isTablePacked: Bool = false, isStored: Bool = false) -> (data: [UInt8], starts: [Int], table: Int, end: Int) {
        var content: [UInt8] = []
        var starts: [Int] = []
        var places = bytes(blocks.count * 32)
        for block in blocks {
            // Without filling, the number in the table is only the size.
            let filler = isStored ? 0 : (16 - block.count % 16) % 16
            var place = bytes(8)
            place.putI32le(0, starts.isEmpty ? 0 : content.count)
            place.putI32le(4, block.count + filler | filler)
            places += place
            starts.append(0x60 + content.count)
            content += block + bytes(filler)
        }
        let table = isTablePacked ? Zlib.pack(places) : places
        let start = 0x60 + content.count
        let part = entry(6 << 20 | 0x5000 | 0x800 | 8, 0x60, content.count, size)
        return (head(2) + part + entry(isTablePacked ? 9 : 1, start, table.count, places.count) + content + table, starts, start, start + table.count)
    }

    func testNoticesAWrongChecksumOfABlock() throws {
        // The first block is stored as it is, because packing does not make it smaller. The second one is larger than the 64 KB that are read at once.
        let first = noise(1 << 17, seed: 2)
        for size in 65_534...65_542 {
            let (second, packed) = try packed(size)
            let file = blocked([first, packed], first.count + second.count)
            let good = try extract(file.data)
            XCTAssertEqual(good.failed, [], "\(size)")
            XCTAssertEqual(try good.folder.bytes("system_fs_image.img"), first + second)
            for place in 1...4 {
                var wrong = file.data
                wrong[file.starts[1] + size - place] ^= 0x80
                XCTAssertEqual(try extract(wrong).failed, ["system_fs_image.img"], "\(size), byte \(place) from the end")
            }
        }
    }

    /// A short last block can have the same number in its table as one that is stored as it is. A wrong checksum must not turn packed data into plain data.
    func testDoesNotTakePackedDataForPlainData() throws {
        // 992 packed bytes with 8 bytes of filling look like the size 1000.
        let plain = try XCTUnwrap((880..<1000).lazy.map { noise($0) + bytes(1000 - $0) }.first { Zlib.pack($0, level: 9).count == 984 })
        let file = blocked([Zlib.pack(plain, level: 9)], plain.count)
        XCTAssertEqual(try extract(file.data).folder.bytes("system_fs_image.img"), plain)
        var wrong = file.data
        wrong[file.starts[0] + 983] ^= 1
        XCTAssertEqual(try extract(wrong).problems, ["system_fs_image.img could not be unpacked: The compressed block is damaged."])
        // Plain data that has the start of zlib data stays plain data.
        let stored = [0x78, 0x9C] + noise(998, seed: 5)
        XCTAssertEqual(try extract(blocked([stored], stored.count, isStored: true).data).folder.bytes("system_fs_image.img"), stored)
    }

    func testNoticesAWrongChecksumOfATable() throws {
        let plain = noise(1 << 17) + noise(1000, seed: 3)
        let file = blocked([plain.part(0, 1 << 17), Zlib.pack(plain.part(1 << 17, 1000))], plain.count, isTablePacked: true)
        XCTAssertEqual(try extract(file.data).folder.bytes("system_fs_image.img"), plain)
        for most in [Int.max, 7, 1] {
            var wrong = file.data
            wrong[file.end - 1] ^= 1
            XCTAssertEqual(try extract(wrong, most).problems, ["system_fs_image.img could not be unpacked: The compressed block is damaged."])
        }
    }

    /// Only the places at the start of the table matter, so it can hold more data than the file says.
    func testAcceptsATableThatIsLongerThanItsSize() throws {
        let plain = noise(1000, seed: 4)
        let file = blocked([plain], plain.count, isStored: true)
        let table = Zlib.pack(Array(file.data[file.table..<file.end]) + noise(200_000))
        let head = head(2) + entry(6 << 20 | 0x5000 | 0x800 | 8, 0x60, plain.count, plain.count) + entry(9, 0x60 + plain.count, table.count, 40)
        XCTAssertEqual(try extract(head + plain + table).folder.bytes("system_fs_image.img"), plain)
    }
}
