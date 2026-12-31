import XCTest
@testable import Core

final class CompressedIsoTests: XCTestCase {
    private let data = DiscSamples.mixed(1, 12 * 2048 + 700)
    private var folder: DiskFolder!
    private var small: DiskFile!

    override func setUpWithError() throws {
        folder = try temporaryFolder()
        small = try folder.with("small.iso", data)
    }

    func testWritesTheSameZsoFilesAsTheDesktopProgram() throws {
        let large = try folder.with("large.iso", DiscSamples.mixed(2, 3_000_000))
        var count = 0
        for (key, value) in try DiscSamples.expected("packed.txt") {
            let parts = key.components(separatedBy: ".")
            if parts.count != 4 || parts[0] != "zso" { continue }
            let source: DiskFile = parts[1] == "small" ? small : large
            let file = try CompressedIso.compress(source, folder, "x.zso", Operation(), format: .zso, level: Int(parts[2])!, blockSize: Int(parts[3])!)
            XCTAssertEqual("\(file.size) \(try DiscSamples.sha1(file.open()))", value, key)
            count += 1
        }
        XCTAssertEqual(count, 26)
    }

    func testReadsCsoAndDaxFilesOfTheDesktopProgram() throws {
        for name in ["small.cso", "small2.cso", "small.dax", "small0.dax"] {
            let file = try folder.with(name, DiscSamples.resource(name))
            XCTAssertEqual(try CompressedIso.decompress(file, folder, "out.iso", Operation()).readAll(), data, name)
            // Small and large pieces at any place
            let source = try CompressedIsoSource(source: file.open())
            defer { source.close() }
            for position in [0, 1, 2047, 2048, 5000, 8191, 8192, 20000, data.count - 1] {
                for count in [1, 100, 2048, 9000] {
                    let end = min(data.count, position + count)
                    XCTAssertEqual(try source.readAt(position, end - position), data.part(position, end - position), "\(name) \(position) \(count)")
                }
            }
            var buffer = bytes(10)
            XCTAssertEqual(try source.read(data.count, &buffer), -1)
        }
    }

    /// The checksum behind each block of a DAX file has to be compared, also in the last block, which can have more data than the image needs.
    func testFindsWrongChecksumsInDaxFiles() throws {
        for size in [8192, 8191, 5000, 1] {
            for noise in [0, 100, 8100, 8192] {
                let image = DiscSamples.noise(noise + 1, noise) + bytes(8192 - noise)
                let packed = Zlib.pack(image, level: 9)
                var file = bytes(38)
                file.put(0, "DAX".latin1)
                file.putI32le(4, size)
                file.putI32le(32, 38)
                file.putU16le(36, packed.count)
                file += packed
                XCTAssertEqual(try CompressedIsoSource(source: MemorySource(file)).readAt(0, size), image.part(0, size), "\(size) \(noise)")
                file[file.count - 1] &+= 1
                let damaged = file
                XCTAssertEqual(userMessage { try CompressedIsoSource(source: MemorySource(damaged)).readAt(0, size) }, "The compressed image is damaged in block 0.")
                let message = userMessage { try CompressedIso.decompress(FakeFile("x.dax", damaged), folder, "x.iso", Operation()) }
                XCTAssertEqual(message, "x.dax: The compressed image is damaged in block 0.", "\(size) \(noise)")
            }
        }
    }

    func testWritesCsoFilesWithTheSameTableAsTheDesktopProgram() throws {
        for (name, format, size, level) in [("small.cso", CompressedIsoFormat.cso, 2048, 9), ("small2.cso", .cso2, 4096, 5)] {
            let file = try CompressedIso.compress(small, folder, name, Operation(), format: format, level: level, blockSize: size)
            let own = try file.readAll()
            let other = try DiscSamples.resource(name)
            XCTAssertEqual(own.part(0, 24), other.part(0, 24), "header")
            // The libraries for deflate do not find exactly the same matches, so only the marks of the blocks are equal.
            let blocks = (data.count + size - 1) / size
            for i in 0...blocks { XCTAssertEqual(own.i32le(24 + 4 * i) < 0, other.i32le(24 + 4 * i) < 0, "block \(i)") }
            XCTAssertEqual(own.i32le(24 + 4 * blocks), own.count)
            XCTAssertEqual(try use(CompressedIsoSource(source: file.open())) { try $0.readAll() }, data)
        }
    }

    func testConvertsBetweenTheFormats() throws {
        let sizes = [2048, 16384, 262144]
        var file: StorageFile = small
        for (i, format) in [CompressedIsoFormat.cso, .zso, .cso2, .cso, .cso2].enumerated() {
            file = try CompressedIso.compress(file, folder, "step\(i)" + format.ending, Operation(), format: format, level: 1 + i * 2, blockSize: sizes[i % 3])
            XCTAssertEqual(try use(CompressedIsoSource(source: file.open())) { try $0.readAll() }, data)
        }
    }

    func testRefusesWrongBlockSizesAndEmptyFiles() throws {
        let expected = try DiscSamples.expected("packed.txt")
        for size in [0, 1000, 3000, 524288] {
            XCTAssertEqual(DiscSamples.attempt { try CompressedIso.compress(small, folder, "y.cso", Operation(), blockSize: size).name }, expected["blocksize.\(size)"])
        }
        let empty = try folder.with("empty.iso", [])
        XCTAssertEqual(DiscSamples.attempt { try CompressedIso.compress(empty, folder, "y.cso", Operation()).name }, expected["empty"])
        XCTAssertEqual(try folder.names(), ["empty.iso", "small.iso"])
    }

    func testTellsWhatIsWrongWithDamagedFiles() throws {
        var count = 0
        for (key, value) in try DiscSamples.expected("packed.txt") where key.hasPrefix("damage ") {
            let parts = key.components(separatedBy: " ")
            var bytes = try DiscSamples.resource(parts[1])
            if parts[2] == "cut" { bytes = bytes.part(0, Int(parts[3])!) } else { try change(&bytes, parts[2]) }
            let file = try folder.with("damaged.cso", bytes)
            let result = DiscSamples.attempt { try DiscSamples.describe([CompressedIso.decompress(file, folder, "out.iso", Operation())]) }
            // The desktop program does not always name the file.
            XCTAssertEqual(result, value.replacingOccurrences(of: "! The compressed image is damaged in", with: "! damaged.cso: The compressed image is damaged in"), key)
            count += 1
        }
        XCTAssertEqual(count, 26)
    }

    /// Point 14 of the list of faults: such a file led to an error about an index.
    func testTellsThatTheSizeInADaxFileIsMissing() throws {
        var bytes = try DiscSamples.resource("small0.dax")
        for i in 4..<8 { bytes[i] = 0 }
        XCTAssertEqual(userMessage { try CompressedIsoSource(source: MemorySource(bytes)) }, "The header of the compressed image is damaged.")
        let file = try folder.with("empty.dax", bytes)
        XCTAssertEqual(userMessage { try CompressionJobs.decompress(file, folder, "empty.iso", Operation()) }, "The header of the compressed image is damaged.")
        XCTAssertEqual(userMessage { try DiscImage.open(file) }, "empty.dax is not a readable disc image. The header of the compressed image is damaged.")
        XCTAssertNil(try DiscIds.find(file))
        // The size is right, but the tables behind the header are not there.
        bytes.putI32le(4, 0x7FFF_FFFF)
        XCTAssertEqual(DiscSamples.attempt { try CompressedIso.decompress(folder.with("empty.dax", bytes), folder, "empty.iso", Operation()).name }, "! end")
        XCTAssertEqual(try folder.names(), ["empty.dax", "small.iso"])
    }

    func testLeavesNothingBehindWhenItIsCancelled() throws {
        let large = try folder.with("large.iso", DiscSamples.mixed(2, 5_000_000))
        let packed = try CompressedIso.compress(large, folder, "large.zso", Operation(), format: .zso, level: 1)
        let operation = Operation()
        operation.cancel()
        assertThrows(CancellationException.self) { try CompressedIso.compress(large, folder, "stopped.cso", operation) }
        assertThrows(CancellationException.self) { try CompressedIso.decompress(packed, folder, "stopped.iso", operation) }
        // The user can also cancel in the middle of the work.
        let works: [(Operation) throws -> StorageFile] = [
            { try CompressedIso.compress(large, self.folder, "stopped.cso", $0) }, { try CompressedIso.decompress(packed, self.folder, "stopped.iso", $0) },
        ]
        for work in works {
            let operation = Operation()
            let watch = operation.progress.observe { if $0.done > 2_000_000 { operation.cancel() } }
            defer { watch.close() }
            assertThrows(CancellationException.self) { try work(operation) }
        }
        XCTAssertEqual(try folder.names(), ["large.iso", "large.zso", "small.iso"])
    }

    func testPacksLz4BlocksThatCanBeReadAgain() throws {
        for size in [0, 1, 5, 12, 13, 14, 100, 2048, 65536, 262144] {
            for level in [1, 5, 9] {
                let plain = DiscSamples.mixed(6, size)
                var packed = bytes(size + size / 200 + 32)
                let space = packed.count
                let length = Lz4Encoder(maxBlock: max(1, size), level: level).compress(plain, 0, size, &packed, 0, space)
                XCTAssertTrue(length > 0 || size == 0, "\(size) \(level)")
                var back = bytes(size)
                XCTAssertEqual(try Lz4Block.decompress(packed, 0, length, &back, 0, size), size)
                XCTAssertEqual(back, plain)
            }
        }
        // A block that does not fit into the target
        var target = bytes(100)
        XCTAssertEqual(Lz4Block.compress(DiscSamples.noise(1, 2048), &target), 0)
    }

    /// Long images need positions with more than 31 bits, so their blocks are aligned.
    func testAlignsTheBlocksOfLargeImages() throws {
        let size = 5 << 30
        let folder = CountingFolder()
        let file = FakeFile("large.iso") { ZeroSource(size) }
        _ = try CompressedIso.compress(file, folder, "large.zso", Operation(), format: .zso, level: 1, blockSize: 262144)
        let head = try XCTUnwrap(folder.start)
        XCTAssertEqual(head.i64le(8), size)
        XCTAssertEqual(head[21], 2)
        let blocks = size / 262144
        XCTAssertEqual(head.u32le(24) * 4, (24 + 4 * (blocks + 1) + 3) / 4 * 4)
        XCTAssertEqual(head.u32le(24 + 4 * blocks) * 4, folder.size)
    }

    /// Damaged files lead to a message in any case, never to a crash.
    func testSurvivesAllKindsOfDamage() throws {
        var random = JavaRandom(5)
        for name in ["small.cso", "small2.cso", "small.dax", "small0.dax"] {
            let good = try DiscSamples.resource(name)
            for round in 0..<600 {
                var bytes = good
                for _ in 0...random.nextInt(4) { bytes[random.nextInt(round % 2 == 0 ? 100 : bytes.count)] = UInt8(random.nextInt(256)) }
                if round % 5 == 0 { bytes.removeLast(random.nextInt(bytes.count)) }
                do {
                    let source = try CompressedIsoSource(source: MemorySource(bytes))
                    if source.size > 1 << 20 { continue }
                    var buffer = [UInt8](repeating: 0, count: source.size)
                    try source.readFully(0, &buffer)
                    _ = try CompressedIso.decompress(FakeFile(name, bytes), CountingFolder(), "x.iso", Operation())
                } catch let error where error is UserException || error is EOFException {
                    continue
                }
            }
        }
    }

    private func change(_ bytes: inout [UInt8], _ places: String) throws {
        for place in places.components(separatedBy: ",") { bytes[try XCTUnwrap(Int(place.substringBefore(":")))] = UInt8(try XCTUnwrap(Int(place.substringAfter(":")))) }
    }
}

/// A folder that only keeps the first bytes of a file and its size.
private final class CountingFolder: StorageFolder {
    private let target = CountingTarget()

    var start: [UInt8]? { target.start }
    var size: Int { target.size }

    let name = "counting"
    let modified = 0
    var location: String { name }
    var identity: String { name }
    var free: Int? { nil }

    func list() -> [StorageEntry] { [] }

    func folder(_ name: String) throws -> StorageFolder { self }

    func create(_ name: String) -> PendingFile { Pending(name, target) }

    func rename(_ name: String) throws -> StorageEntry { self }

    func delete() {}

    private final class Pending: PendingFile {
        private let name: String
        let target: RandomTarget

        init(_ name: String, _ target: RandomTarget) {
            self.name = name
            self.target = target
        }

        func commit() -> StorageFile {
            let size = target.size
            return FakeFile(name) { ZeroSource(size) }
        }

        func close() {}
    }
}

private final class CountingTarget: RandomTarget {
    private(set) var start = bytes(1 << 18)
    private(set) var size = 0

    func read(_ position: Int, _ buffer: UnsafeMutableRawPointer, _ count: Int) throws -> Int { throw IOException("The bytes are lost.") }

    func write(_ position: Int, _ buffer: UnsafeRawPointer, _ count: Int) {
        if position < start.count { start.withUnsafeMutableBytes { _ = memcpy($0.baseAddress! + position, buffer, min(count, $0.count - position)) } }
        size = max(size, position + count)
    }

    func truncate(_ size: Int) { self.size = size }
}
