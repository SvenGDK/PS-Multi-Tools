import XCTest
@testable import Core

final class SmallFirstTargetTests: XCTestCase {
    private var folder: DiskFolder!
    private let border = 1 << 20

    override func setUpWithError() throws { folder = try temporaryFolder() }

    private func names() throws -> [String] { try FileManager.default.contentsOfDirectory(atPath: folder.path).sorted() }

    private func path(_ name: String) -> String { folder.path + "/" + name }

    private func content(_ name: String) throws -> [UInt8] { try DiskFile(path(name)).readAll() }

    private func exists(_ name: String) -> Bool { FileManager.default.fileExists(atPath: path(name)) }

    func testBehavesLikeAFile() throws {
        for seed in 1...60 {
            var random = JavaRandom(Int64(seed))
            let expected = try FileTarget(path("\(seed).expected"), writable: true)
            let target = SmallFirstTarget(path("\(seed).part"))
            // Every third run stays small, the others cross the border between memory and file.
            let most = seed % 3 == 0 ? 5_000 : border + 200_000
            for _ in 0..<80 {
                let position = random.nextInt(most)
                let count = random.nextInt(min(most - position, 70_000) + 1)
                switch random.nextInt(8) {
                case 0...4:
                    let data = noise(count + 7, seed: UInt64(position + 1))
                    try target.write(position, data, offset: 7, count: count)
                    try expected.write(position, data, offset: 7, count: count)
                case 5:
                    try target.truncate(position)
                    try expected.truncate(position)
                default:
                    var buffer = bytes(count + 3)
                    var other = bytes(count + 3)
                    XCTAssertEqual(try target.read(position, &buffer, offset: 3, count: count), try expected.read(position, &other, offset: 3, count: count))
                    XCTAssertTrue(buffer == other)
                }
                XCTAssertEqual(target.size, expected.size)
            }
            XCTAssertTrue(try target.readAll() == expected.readAll())
            XCTAssertTrue(exists("\(seed).part") || target.size <= border)
            let isInMemory = !exists("\(seed).part")
            XCTAssertEqual(try target.saveTo(path("\(seed).saved")), isInMemory)
            if isInMemory { XCTAssertTrue(try content("\(seed).saved") == expected.readAll()) }
            try target.saveToFile()
            target.close()
            XCTAssertTrue(try content("\(seed).part") == expected.readAll())
            expected.close()
        }
    }

    func testSmallFilesNeedNoTemporaryFile() throws {
        do {
            let file = try folder.create("small.bin")
            defer { file.close() }
            try file.target.write(0, bytes(border))
            XCTAssertEqual(try names(), [])
            XCTAssertEqual(try file.commit().size, border)
        }
        let empty = try folder.create("empty.bin")
        _ = try empty.commit()
        empty.close()
        let canceled = try folder.create("canceled.bin")
        try canceled.target.write(0, bytes(9))
        canceled.close()
        XCTAssertEqual(try names(), ["empty.bin", "small.bin"])
        XCTAssertEqual(DiskFile(path("empty.bin")).size, 0)
    }

    func testLargeFilesGetTheirNameAtTheEnd() throws {
        let data = noise(border + 1)
        do {
            let file = try folder.create("large.bin")
            defer { file.close() }
            try file.target.write(0, data)
            XCTAssertFalse(exists("large.bin"))
            XCTAssertEqual(try names().count, 1)
            XCTAssertEqual(try file.commit().readAll(), data)
        }
        let canceled = try folder.create("canceled.bin")
        try canceled.target.write(border, data)
        canceled.close()
        XCTAssertEqual(try names(), ["large.bin"])
    }

    func testSeveralThreadsCanWrite() throws {
        let data = noise(3 << 20, seed: 2)
        let target = SmallFirstTarget(path("threads.part"))
        let piece = 1000
        DispatchQueue.concurrentPerform(iterations: 8) { number in
            for at in stride(from: number * piece, to: data.count, by: 8 * piece) { try? target.write(at, data, offset: at, count: min(piece, data.count - at)) }
        }
        XCTAssertTrue(try target.readAll() == data)
        target.close()
    }
}
