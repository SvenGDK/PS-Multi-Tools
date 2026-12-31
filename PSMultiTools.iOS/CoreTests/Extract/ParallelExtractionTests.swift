import XCTest
@testable import Core

final class ParallelExtractionTests: XCTestCase {
    /// Content that a block makes up.
    private final class MadeUp: RandomSource {
        let size: Int
        private let block: (_ position: Int, _ buffer: UnsafeMutableRawPointer, _ count: Int) throws -> Int

        init(_ size: Int, _ block: @escaping (_ position: Int, _ buffer: UnsafeMutableRawPointer, _ count: Int) throws -> Int) {
            self.size = size
            self.block = block
        }

        func read(_ position: Int, _ buffer: UnsafeMutableRawPointer, _ count: Int) throws -> Int { try block(position, buffer, count) }
    }

    private struct Problem: Error {
        let name: String
    }

    private func source(_ path: String, _ place: Int, _ data: [UInt8]) -> PackedSource { PackedSource(path: path, size: data.count, place: place) { MemorySource(data) } }

    private func broken(_ path: String, _ place: Int, size: Int = 10, _ error: Error) -> PackedSource { PackedSource(path: path, size: size, place: place) { throw error } }

    func testWritesFilesOfAllSizesInTheOrderOfTheirPlaces() throws {
        let folder = try temporaryFolder()
        var random = JavaRandom(3)
        var files: [PackedSource] = []
        var expected: [String: [UInt8]] = [:]
        for i in 0..<1500 {
            let size = i % 300 == 7 ? (2 << 20) + random.nextInt(2 << 20) : i % 100 == 0 ? 1 << 20 : random.nextInt(4) * random.nextInt(3000)
            let data = TestPackages.random(size, place: i * 80)
            expected["\(i)"] = data
            // Some files only know their size when they are open.
            files.append(i % 50 == 1 ? PackedSource(path: "\(i)", size: nil, place: 1500 - i) { MemorySource(data) } : source("\(i)", 1500 - i, data))
        }
        var order: [String] = []
        let total = expected.values.reduce(0) { $0 + $1.count }
        let operation = Operation()
        let extraction = ParallelExtraction(operation: operation, total: total) {
            order.append($0.path)
            return try folder.create($0.path)
        }
        try extraction.run(files)
        XCTAssertEqual(extraction.written, 1500)
        XCTAssertEqual(extraction.done, total)
        XCTAssertEqual(extraction.unreadable, [])
        XCTAssertEqual(extraction.lastFile?.name, "0")
        XCTAssertEqual(order, (0..<1500).reversed().map { "\($0)" })
        XCTAssertEqual(operation.progress.value.fraction, 1)
        for (name, data) in expected { XCTAssertTrue(try folder.fileAt(name)?.readAll() == data, name) }
    }

    func testDoesNothingWithoutFiles() throws {
        let extraction = ParallelExtraction(operation: Operation(), total: 1) { _ in fatalError() }
        try extraction.run([])
        XCTAssertEqual(extraction.written, 0)
        XCTAssertNil(extraction.lastFile)
    }

    func testEndsAtTheFirstErrorInTheOrderOfTheFiles() throws {
        let folder = try temporaryFolder()
        let slow = PackedSource(path: "slow", size: 5, place: 2) {
            Thread.sleep(forTimeInterval: 0.2)
            throw Problem(name: "slow")
        }
        let files = [source("a", 0, [1]), source("b", 1, [2, 3]), slow, broken("quick", 3, Problem(name: "quick")), source("c", 4, [4])]
        let extraction = ParallelExtraction(operation: Operation(), total: 1) { try folder.create($0.path) }
        XCTAssertThrowsError(try extraction.run(files)) { XCTAssertEqual(($0 as? Problem)?.name, "slow") }
        XCTAssertEqual(try TestPackages.listOf(folder).map { String($0.suffix(1)) }, ["a", "b"])

        let short = ParallelExtraction(operation: Operation(), total: 1) { try folder.create($0.path) }
        XCTAssertEqual(userMessage { try short.run([broken("x/short", 0, EOFException())]) }, "x/short is not completely in the package.")
        let unknown = ParallelExtraction(operation: Operation(), total: 1) { try folder.create($0.path) }
        let file = PackedSource(path: "size", size: nil, place: 0) { throw Problem(name: "size") }
        XCTAssertThrowsError(try unknown.run([file])) { XCTAssertEqual(($0 as? Problem)?.name, "size") }
    }

    func testLeavesOutFilesThatNobodyCanRead() throws {
        let folder = try temporaryFolder()
        // The size of a damaged file can be anything. The rest of it is not tried part by part.
        let lost = broken("lost", 1, size: Int.max - 5, UnreadableFileException())
        let empty = broken("empty", 3, size: 0, UnreadableFileException())
        let files = [source("a", 0, [1]), lost, source("b", 2, [2]), empty, source("c", 4, [3])]
        let extraction = ParallelExtraction(operation: Operation(), total: Int.max) { try folder.create($0.path) }
        try extraction.run(files)
        XCTAssertEqual(extraction.written, 4)
        XCTAssertEqual(extraction.unreadable, ["lost"])
        XCTAssertEqual(extraction.done, Int.max - 2)
        XCTAssertEqual(try folder.list().map(\.name).sorted(), ["a", "b", "c", "empty"])

        // The first parts of this file are fine, but nothing of it stays.
        let late = MadeUp(5 << 20) { position, buffer, count in
            if position + count > 3 << 20 { throw UnreadableFileException() }
            memset(buffer, 1, count)
            return count
        }
        let second = ParallelExtraction(operation: Operation(), total: 1) { try folder.create($0.path) }
        try second.run([PackedSource(path: "late", size: late.size, place: 0) { late }])
        XCTAssertEqual(second.unreadable, ["late"])
        XCTAssertEqual(try folder.list().map(\.name).sorted(), ["a", "b", "c", "empty"])
    }

    func testDoesNotWaitForADriveThatHangs() throws {
        let folder = try temporaryFolder()
        let hang = CountDown()
        let started = CountDown()
        let file = PackedSource(path: "hang", size: 100, place: 0) {
            MadeUp(100) { _, _, count in
                started.countDown()
                hang.wait()
                return count
            }
        }
        let operation = Operation()
        startThread("Cancel") {
            started.wait()
            operation.cancel()
        }
        let start = uptime
        assertThrows(CancellationException.self) { try ParallelExtraction(operation: operation, total: 1) { try folder.create($0.path) }.run([file]) }
        XCTAssertLessThan(uptime - start, 4000)
        hang.countDown()
        XCTAssertTrue(try folder.list().isEmpty)
    }
}
