import XCTest
@testable import Core

final class NpPackageTests: XCTestCase {
    private static let key = parseHex("2E7B71D7C9C9A14EA3221F188828B8F8")!
    private static let number = parseHex("FEDCBA9876543210FFFFFFFFFFFFFFF0")!

    private func open(_ name: String, _ changes: String = "") throws -> NpPackage { try NpPackage.open(MemorySource(TestData.change(TestData.read(name), changes)), name) }

    func testExtractsAllFilesWithTheirFolders() throws {
        var targets: [String: DiskFolder] = [:]
        for name in ["ps3.pkg", "debug.pkg", "psp.pkg"] {
            let target = try temporaryFolder()
            targets[name] = target
            try use(open(name)) { package in
                let operation = Operation()
                try package.extract(target, operation)
                XCTAssertEqual(1, operation.progress.value.fraction)
                let found = try target.walk()
                XCTAssertEqual(package.entries.filter { !$0.isFolder }.map(\.name).sorted(), found.filter { $0.entry is StorageFile }.map(\.path).sorted())
                for entry in package.entries {
                    if entry.isFolder { XCTAssertTrue(try target.at(entry.name) is StorageFolder, entry.name) } else {
                        XCTAssertEqual(try package.readFile(entry.name), try TestData.content(target, entry.name), entry.name)
                    }
                }
            }
        }
        // The program is noise, so its content does not come from the class itself.
        XCTAssertEqual(TestData.noise(13, 4001), try TestData.content(targets["ps3.pkg"]!, "USRDIR/EBOOT.BIN"))
        XCTAssertEqual(TestData.noise(13, 4001), try TestData.content(targets["debug.pkg"]!, "USRDIR/EBOOT.BIN"))
        XCTAssertEqual(TestData.noise(17, 33), try TestData.content(targets["psp.pkg"]!, "USRDIR/CONTENT/DOCUMENT.DAT"))
        XCTAssertEqual(try TestData.read("EBOOT.PBP"), try TestData.content(targets["psp.pkg"]!, "USRDIR/CONTENT/EBOOT.PBP"))
    }

    func testExtractsOnlyTheChosenFiles() throws {
        let target = try temporaryFolder()
        try use(open("ps3.pkg")) { try $0.extract(target, Operation(), filter: { $0.name.hasPrefix("TROPDIR") }) }
        XCTAssertEqual(["TROPDIR", "TROPDIR/NPWR01234_00", "TROPDIR/NPWR01234_00/TROPHY.TRP"], try target.walk().map(\.path))
    }

    func testReplacesExistingFilesAndLeavesNoPartialOnes() throws {
        let target = try TestData.save(temporaryFolder(), [("USRDIR/EBOOT.BIN", "old".utf8Bytes)])
        try use(open("ps3.pkg")) { try $0.extract(target, Operation()) }
        XCTAssertEqual(TestData.noise(13, 4001), try TestData.content(target, "USRDIR/EBOOT.BIN"))

        // The end of the package is missing, so this file cannot be written.
        let other = try temporaryFolder()
        try use(open("ps3.pkg", "cut:C00")) { package in assertThrows(EOFException.self) { try package.extract(other, Operation()) } }
        XCTAssertNil(try other.fileAt("USRDIR/EBOOT.BIN"))
        XCTAssertNotNil(try other.fileAt("PARAM.SFO"))
        XCTAssertFalse(try other.walk().contains { $0.path.hasSuffix(".part") })
    }

    /// Runs a block with every read of a source.
    private final class WatchedSource: RandomSource {
        private let source: RandomSource
        private let onRead: (Int, Int) -> Void

        init(_ source: RandomSource, _ onRead: @escaping (Int, Int) -> Void) {
            self.source = source
            self.onRead = onRead
        }

        var size: Int { source.size }

        func read(_ position: Int, _ buffer: UnsafeMutableRawPointer, _ count: Int) throws -> Int {
            onRead(position, count)
            return try source.read(position, buffer, count)
        }
    }

    func testStopsWhenTheUserCancels() throws {
        let operation = Operation()
        let source = WatchedSource(packageWith("folder/large.bin", 20 << 20)) { position, _ in if position > 10 << 20 { operation.cancel() } }
        let target = try temporaryFolder()
        try use(NpPackage.open(source, "large.pkg")) { package in
            assertThrows(CancellationException.self) { try package.extract(target, operation) }
            XCTAssertEqual(["folder"], try target.walk().map(\.path))
        }
        try use(open("ps3.pkg")) { package in assertThrows(CancellationException.self) { try package.verify(operation) } }
    }

    func testReadsFilesAtAnyPositionAndFromSeveralThreads() throws {
        let expected = TestData.noise(13, 4001)
        for name in ["ps3.pkg", "debug.pkg"] {
            try use(open(name)) { package in
                let file = try XCTUnwrap(package.openFile("usrdir\\eboot.bin"))
                XCTAssertEqual(4001, file.size)
                DispatchQueue.concurrentPerform(iterations: 400) { i in
                    let start = i * 10
                    let count = min(1 + i * 7 % 300, 4001 - start)
                    XCTAssertEqual(expected.part(start, count), try? file.readAt(start, count), "\(name) \(start) \(count)")
                }
                var one = bytes(1)
                XCTAssertEqual(-1, try file.read(4001, &one))
            }
        }
    }

    func testComparesThePackageWithItsChecksum() throws {
        XCTAssertEqual(true, try use(open("ps3.pkg")) { try $0.verify(Operation()) })
        XCTAssertEqual(false, try use(open("ps3.pkg", "1000=00")) { try $0.verify(Operation()) })
        // A cut off package ends with something else than a checksum.
        XCTAssertNil(try use(open("ps3.pkg", "cut:C00")) { try $0.verify(Operation()) })
    }

    func testLeavesTheFilesOfOtherConsolesAlone() throws {
        try use(open("vita.pkg")) { package in
            XCTAssertEqual(.vita, package.platform)
            XCTAssertTrue(package.entries.isEmpty)
            assertThrows(UserException.self) { try package.extract(temporaryFolder(), Operation()) }
        }
    }

    func testRefusesNamesThatLeaveTheFolder() throws {
        let folder = try temporaryFolder()
        let inside = try folder.folder("inside")
        try use(NpPackage.open(packageWith("../out.bin", 4), "x.pkg")) { package in assertThrows(UserException.self) { try package.extract(inside, Operation()) } }
        XCTAssertNil(try folder.fileAt("out.bin"))
    }

    /// The file system of the PS3 tells upper and lower case apart.
    func testReadsTheRightOneOfTwoFilesWithNamesInAnotherCase() throws {
        let names = ["DATA.BIN", "data.bin", "Data.bin"]
        var table = bytes(names.count * 32 + 48 + names.count * 16)
        for (i, name) in names.enumerated() {
            table.putI32be(i * 32, names.count * 32 + i * 16)
            table.putI32be(i * 32 + 4, name.utf8.count)
            table.putI64be(i * 32 + 8, names.count * 32 + 48 + i * 16)
            table.putI64be(i * 32 + 16, 16)
            table.putI32be(i * 32 + 24, 0x8000_0003)
            table.put(names.count * 32 + i * 16, name.utf8Bytes)
            table.put(names.count * 32 + 48 + i * 16, [UInt8](repeating: UInt8(i + 1), count: 16))
        }
        let package = try NpPackage.open(MemorySource(packageHead(names.count, table.count) + zip(table, keyStream(false, 0, table.count)).map { $0 ^ $1 }), "x.pkg")
        for (i, name) in names.enumerated() { XCTAssertEqual([UInt8](repeating: UInt8(i + 1), count: 16), try package.readFile(name), name) }
        XCTAssertEqual([UInt8](repeating: 1, count: 16), try package.readFile("dAtA.bin"))
        let info = try PackageInfo.open(MemorySource(packageHead(names.count, table.count) + zip(table, keyStream(false, 0, table.count)).map { $0 ^ $1 }), "x.pkg")
        for (i, file) in info.files.enumerated() { XCTAssertEqual([UInt8](repeating: UInt8(i + 1), count: 16), try info.openFile(file).readAll(), file.name) }
    }

    func testClosesTheSourceWhenItCannotOpenThePackage() {
        let source = CountedSource(bytes(0x100))
        assertThrows(UserException.self) { try NpPackage.open(source, "x.pkg") }
        XCTAssertTrue(source.isClosed)
    }

    func testAsksAWebServerOnlyAFewTimes() throws {
        let source = CountedSource(try TestData.read("ps3.pkg"))
        try use(PackageInfo.open(source, "ps3.pkg")) { _ = try $0.readIcon() }
        XCTAssertEqual(1, source.reads)
    }

    func testDecryptsLargeFilesQuickly() throws {
        for isDebug in [true, false] {
            let size = 1 << 30
            try use(NpPackage.open(packageWith("USRDIR/large.bin", size, isDebug), "large.pkg")) { package in
                let target = CountedFolder()
                let speed = try TestData.speed(isDebug ? "Debug package" : "Finished package", size) { try package.extract(target, Operation()) }
                XCTAssertEqual(size, target.bytes)
                // The work runs on several cores at the same time.
                XCTAssertGreaterThan(speed, isDebug ? 40 : 200)

                // The stored bytes are zeros, so the content is the key stream itself.
                let place = size - 1000 - 5
                XCTAssertEqual(keyStream(isDebug, 64 + place, 1000), try package.openFile("USRDIR/large.bin")?.readAt(place, 1000))
            }
        }
    }

    /// Every place inside of a block and every size have to give the same bytes as the simple calculation.
    func testDecryptsPiecesOfEverySize() {
        for isDebug in [true, false] {
            let cipher: NpCipher = isDebug ? NpDebugCipher(digest: Self.number) : NpAesCipher(key: Self.key, counter: Self.number)
            let expected = keyStream(isDebug, 0, 1200)
            for start in [0, 1, 7, 15, 16, 17, 100, 127, 128, 129, 250] {
                for count in [0, 1, 2, 15, 16, 17, 31, 32, 33, 127, 128, 129, 255, 256, 257, 900] {
                    var data = bytes(count + 2)
                    cipher.process(start, &data, 1, count)
                    XCTAssertEqual([0] + expected.part(start, count) + [0], data, "\(isDebug) \(start) \(count)")
                }
            }
            // Large pieces run on several cores.
            var large = bytes(3 << 20 + 5)
            cipher.process(3, &large, 0, large.count)
            for place in [0, 1 << 16 - 20, 1 << 18 - 20, 1 << 20 - 20, 2 << 20 - 7, 3 << 20 - 100] {
                XCTAssertEqual(keyStream(isDebug, place + 3, 100), large.part(place, 100), "\(isDebug) \(place)")
            }
        }
    }

    func testReadsPackagesLargerThan4GB() throws {
        for isDebug in [true, false] {
            let place = 5 << 30 + 48
            let target = try temporaryFolder()
            try use(NpPackage.open(packageWith("USRDIR/far.bin", 100_000, isDebug, place), "large.pkg")) { package in
                XCTAssertTrue(package.isComplete)
                try package.extract(target, Operation())
            }
            XCTAssertEqual(keyStream(isDebug, place, 100_000), try TestData.content(target, "USRDIR/far.bin"))
            try use(NpPackage.open(packageWith("USRDIR/large.bin", 9 << 30, isDebug), "large.pkg")) { package in
                XCTAssertEqual([9 << 30], package.entries.map(\.size))
                XCTAssertEqual(keyStream(isDebug, 64 + 8 << 30 - 500, 1000), try package.openFile("USRDIR/large.bin")?.readAt(8 << 30 - 500, 1000))
            }
        }
    }

    func testWritesLargeFilesToADrive() throws {
        let size = 40 << 20
        let target = try temporaryFolder()
        try use(NpPackage.open(packageWith("large.bin", size), "large.pkg")) { try $0.extract(target, Operation()) }
        try use(FileTarget(target.path + "/large.bin")) { file in
            XCTAssertEqual(size, file.size)
            XCTAssertEqual(keyStream(false, 64 + size - 100, 100), try file.readAt(size - 100, 100))
        }
    }

    /// The numbers in the header of a damaged package can be anything. They must never lead to a number that is too large.
    func testReadsHeadersWithAnyNumbers() throws {
        for value in ["7FFFFFFFFFFFFFFF", "8000000000000000", "0000040000000001", "FFFFFFFFFFFFFFFF"] {
            for place in ["18", "20", "28"] {
                let message = userMessage { try open("ps3.pkg", "\(place)=\(value)") }
                XCTAssertEqual("The package is damaged: its header points outside of the file.", message, "\(place) \(value)")
            }
        }
        try use(open("ps3.pkg", "28=0000040000000000")) { XCTAssertNil($0.filesProblem) }
    }

    /// The bytes that decrypt the data area from a position on, calculated in the simplest way.
    private func keyStream(_ isDebug: Bool, _ position: Int, _ count: Int) -> [UInt8] {
        let aes = AesEcb(key: Self.key, decrypt: false)
        var result: [UInt8] = []
        for block in position / 16...(position + count) / 16 {
            if isDebug {
                var input = bytes(64)
                for half in 0...1 { for copy in 0...1 { input.put(half * 16 + copy * 8, Self.number, from: half * 8, count: 8) } }
                input.putI64be(56, block)
                result += sha1(input).part(0, 16)
            } else {
                // Adds the number of the block byte by byte.
                var counter = Self.number
                var carry = block
                for i in stride(from: 15, through: 0, by: -1) {
                    let sum = Int(counter[i]) + carry & 255
                    carry = carry >> 8 + (sum >> 8)
                    counter[i] = UInt8(sum & 255)
                }
                result += aes.process(counter)
            }
        }
        return result.part(position % 16, count)
    }

    /// The first bytes of a package with everything up to the data area.
    private func packageHead(_ items: Int, _ dataSize: Int, _ isDebug: Bool = false) -> [UInt8] {
        var head = bytes(0x100)
        head.putI32be(0, 0x7F50_4B47)
        head.putI32be(4, isDebug ? 1 : 0x8000_0001)
        head.putI32be(0x14, items)
        head.putI64be(0x18, 0x100 + dataSize)
        head.putI64be(0x20, 0x100)
        head.putI64be(0x28, dataSize)
        head.put(isDebug ? 0x60 : 0x70, Self.number)
        return head
    }

    /// Bytes at the start and zeros behind them. Nothing large has to be in memory.
    private final class ZerosBehind: RandomSource {
        let size: Int
        private let start: [UInt8]

        init(_ start: [UInt8], _ size: Int) {
            self.start = start
            self.size = size
        }

        func read(_ position: Int, _ buffer: UnsafeMutableRawPointer, _ count: Int) -> Int {
            if position >= size { return -1 }
            let part = min(count, size - position)
            memset(buffer, 0, part)
            if position < start.count { start.withUnsafeBytes { buffer.copyMemory(from: $0.baseAddress! + position, byteCount: min(part, start.count - position)) } }
            return part
        }
    }

    /// A package with one file whose stored bytes are zeros.
    /// - Parameter place: Position of the file in the data area.
    private func packageWith(_ name: String, _ size: Int, _ isDebug: Bool = false, _ place: Int = 64) -> RandomSource {
        var table = bytes(64)
        table.putI32be(0, 32)
        table.putI32be(4, name.utf8.count)
        table.putI64be(8, place)
        table.putI64be(16, size)
        table.putI32be(24, 0x8000_0003)
        table.put(32, name.utf8Bytes)
        return ZerosBehind(packageHead(1, place + size, isDebug) + zip(table, keyStream(isDebug, 0, 64)).map { $0 ^ $1 }, 0x100 + place + size)
    }
}
