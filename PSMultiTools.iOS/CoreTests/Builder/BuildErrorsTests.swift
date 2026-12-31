import XCTest
@testable import Core

/// What happens when a build cannot come to its end. In all cases no file may be left.
final class BuildErrorsTests: XCTestCase {
    private static let name = "Test.pkg"

    /// The odd file ends here.
    private static let end = 1_000_000

    /// A folder on a drive that gets full after some bytes.
    private final class FullFolder: StorageFolder {
        private let folder: BuildData.MemoryFolder
        private let limit: Int

        init(_ folder: BuildData.MemoryFolder, _ limit: Int) {
            self.folder = folder
            self.limit = limit
        }

        var name: String { folder.name }
        var modified: Int { folder.modified }
        var location: String { folder.location }
        var identity: String { folder.identity }
        var free: Int? { folder.free }

        func list() -> [StorageEntry] { folder.list() }

        func folder(_ name: String) -> StorageFolder { folder.folder(name) }

        func create(_ name: String) -> PendingFile { FullFile(folder.create(name), limit) }

        func rename(_ name: String) throws -> StorageEntry { try folder.rename(name) }

        func delete() { folder.delete() }
    }

    private final class FullFile: PendingFile, RandomTarget {
        private let file: PendingFile
        private let limit: Int

        init(_ file: PendingFile, _ limit: Int) {
            self.file = file
            self.limit = limit
        }

        var target: RandomTarget { self }
        var size: Int { file.target.size }

        func read(_ position: Int, _ buffer: UnsafeMutableRawPointer, _ count: Int) throws -> Int { try file.target.read(position, buffer, count) }

        func write(_ position: Int, _ buffer: UnsafeRawPointer, _ count: Int) throws {
            if position + count > limit { throw IOException.system(ENOSPC) }
            try file.target.write(position, buffer, count)
        }

        func truncate(_ size: Int) throws { try file.target.truncate(size) }

        func commit() throws -> StorageFile { try file.commit() }

        func close() { file.close() }
    }

    /// A file that is not what its size says, or that cannot be read. It counts how often it is open.
    private final class OddFile: StorageFile {
        let name: String
        let size: Int
        fileprivate let opened: Atomic<Int>
        fileprivate let onRead: (Int) throws -> Void

        init(_ name: String, _ size: Int, _ opened: Atomic<Int>, _ onRead: @escaping (Int) throws -> Void) {
            self.name = name
            self.size = size
            self.opened = opened
            self.onRead = onRead
        }

        var modified: Int { 0 }
        var location: String { name }
        var identity: String { name }

        func open() -> RandomSource {
            opened.add(1)
            return OddSource(self)
        }

        func edit() throws -> RandomTarget { throw IOException() }

        func replace(_ data: [UInt8]) throws { throw IOException() }

        func rename(_ name: String) throws -> StorageEntry { throw IOException() }

        func delete() throws { throw IOException() }
    }

    private final class OddSource: RandomSource {
        private let file: OddFile

        init(_ file: OddFile) { self.file = file }

        var size: Int { file.size }

        func read(_ position: Int, _ buffer: UnsafeMutableRawPointer, _ count: Int) throws -> Int {
            try file.onRead(position)
            if position + count > BuildErrorsTests.end { return -1 }
            buffer.initializeMemory(as: UInt8.self, repeating: 0, count: count)
            return count
        }

        func close() { file.opened.add(-1) }
    }

    private struct NoConverter: PictureConverter {
        func toPng(_ picture: [UInt8], _ width: Int, _ height: Int) throws -> [UInt8] { throw IOException("The picture fits.") }
    }

    private var source: BuildData.MemoryFolder!
    private var files: Ps5AppFiles!
    private var target: BuildData.MemoryFolder!

    override func setUpWithError() throws {
        BuildData.useAppFiles()
        source = try BuildData.folderOf(BuildData.sample("mixed"))
        files = try Ps5AppFiles.of(source, Operation())
        target = BuildData.MemoryFolder()
        target.put(Self.name, [1, 2, 3])
    }

    @discardableResult
    private func build(_ files: Ps5AppFiles, _ folder: StorageFolder, _ isPacked: Bool, _ operation: Operation) throws -> Ps5BuildResult {
        try Ps5PackageBuilder.build(files, folder, Self.name, Ps5PackageOptions(isPacked: isPacked), operation, encrypt: BuildData.encrypt)
    }

    /// The package of an earlier build is still there, and nothing else.
    private func checkFolder(_ step: String = "", line: UInt = #line) {
        XCTAssertEqual(Array(target.entries.keys), [Self.name], step, line: line)
        XCTAssertEqual(try target.file(Self.name).data, [1, 2, 3], step, line: line)
    }

    func testCancellingEndsTheBuildAtEveryStep() {
        for step in ["Reading the files...", "Fake-signed", "Packing the files...", "Packed 30 %", "Writing the container", "Checking the package..."] {
            for isPacked in [true, false] {
                var operation: Operation!
                operation = Operation { if $0.hasPrefix(step) { operation.cancel() } }
                assertThrows(CancellationException.self) { try build(files, target, isPacked, operation) }
                checkFolder(step)
            }
        }
    }

    func testCancellingEndsTheWorkOnLargePicturesAtOnce() {
        let shortcut = Ps5Shortcut()
        shortcut.link = "https://example.org"
        shortcut.background = SamplePng.make("1920:1080:soft:2:8:0", 1)
        var operation: Operation!
        var start = 0
        operation = Operation { line in
            guard line.hasPrefix("Writing the container") else { return }
            start = uptime
            startThread("cancel") {
                Thread.sleep(forTimeInterval: 0.1)
                operation.cancel()
            }
        }
        assertThrows(CancellationException.self) { try shortcut.build(target, Self.name, Ps5PackageOptions(), NoConverter(), operation, BuildData.encrypt) }
        XCTAssertTrue(start > 0 && uptime - start < 3000, "The build ended after \(uptime - start) ms.")
        checkFolder()
    }

    func testAFullDriveIsReported() throws {
        let size = try build(files, BuildData.MemoryFolder(), false, Operation()).file.size
        for isPacked in [true, false] {
            for limit in [0, 65_536, 700_000, isPacked ? 900_000 : size - 1] {
                XCTAssertThrowsError(try build(files, FullFolder(target, limit), isPacked, Operation()), "\(limit)") { XCTAssertEqual(describe($0), "The drive is full.") }
                checkFolder("\(limit)")
            }
        }
    }

    func testABuildWithoutPackingNeedsSpaceForAllFiles() throws {
        let folder = BuildData.MemoryFolder()
        folder.free = files.size - 1
        let message = userMessage { try build(files, folder, false, Operation()) }
        XCTAssertTrue(message.contains("space"), message)
        // Packed files can need less.
        try build(files, folder, true, Operation())
    }

    func testAFileThatChangesOrCannotBeReadEndsTheBuild() throws {
        for isPacked in [true, false] {
            let opened = Atomic(0)
            func app(_ onRead: @escaping (Int) throws -> Void) throws -> Ps5AppFiles {
                let folder = BuildData.MemoryFolder()
                folder.put("eboot.bin", try source.file("eboot.bin").data)
                folder.sub("sce_sys").put("param.json", try source.file(Ps5AppFiles.param).data)
                folder.sub("data").entries["movie.bin"] = OddFile("movie.bin", 4_000_000, opened, onRead)
                return try Ps5AppFiles.of(folder, Operation())
            }
            XCTAssertEqual(userMessage { try build(app { _ in }, target, isPacked, Operation()) }, "'data/movie.bin' got smaller during the build.")
            checkFolder()
            let removed = try app { if $0 > 500_000 { throw IOException("The drive was removed.") } }
            XCTAssertThrowsError(try build(removed, target, isPacked, Operation())) { XCTAssertEqual(describe($0), "The drive was removed.") }
            checkFolder()
            XCTAssertEqual(opened.value, 0, "Files are still open.")
        }
    }

    func testWrongOptionsAreRefusedBeforeAnythingIsWritten() {
        func message(_ options: Ps5PackageOptions) -> String { userMessage { try Ps5PackageBuilder.build(files, target, Self.name, options, Operation()) } }
        let zeros = String(repeating: "0", count: 31)
        XCTAssertEqual(message(Ps5PackageOptions(passcode: zeros)), "The passcode needs 32 characters. It has 31.")
        XCTAssertEqual(message(Ps5PackageOptions(passcode: "ä" + zeros)), "The passcode can only contain digits, letters without accents, - and _.")
        let keyProblem = "The key of an add-on needs 32 hexadecimal digits (0 to 9 and a to f)."
        XCTAssertEqual(message(Ps5PackageOptions(isAddOn: true, entitlementKey: "0x" + zeros)), keyProblem)
        XCTAssertEqual(message(Ps5PackageOptions(isAddOn: true, entitlementKey: String(repeating: "g", count: 32))), keyProblem)
        checkFolder()
    }
}
