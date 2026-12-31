import XCTest
@testable import Core

final class ReadAheadSourceTests: XCTestCase {
    private static let block = 0x10000

    func testKeepsTheLastBlocks() throws {
        let data = TestData.noise(1, 40 * Self.block + 1234)
        let counted = CountedSource(data)
        let source = ReadAheadSource.of(counted)
        XCTAssertTrue(source === ReadAheadSource.of(source))
        XCTAssertEqual(data.count, source.size)
        func read(_ block: Int) throws { XCTAssertEqual(data.part(block * Self.block + 100, 50), try source.readAt(block * Self.block + 100, 50)) }

        for _ in 0..<3 { for block in 0..<16 { try read(block) } }
        XCTAssertEqual(16, counted.reads)
        // The first block was used a moment ago, so the second one goes away.
        try read(0)
        try read(16)
        XCTAssertEqual(17, counted.reads)
        try read(0)
        XCTAssertEqual(17, counted.reads)
        try read(1)
        XCTAssertEqual(18, counted.reads)
    }

    func testReadsAcrossTheBordersOfBlocks() throws {
        let data = TestData.noise(2, 3 * Self.block + 1234)
        let source = ReadAheadSource.of(MemorySource(data))
        for (start, count) in [(Self.block - 10, 20), (0, data.count), (data.count - 5, 5), (Self.block, Self.block), (5, Self.block * 2)] {
            XCTAssertEqual(data.part(start, count), try source.readAt(start, count), "\(start) \(count)")
        }
        var one = bytes(1)
        XCTAssertEqual(-1, try source.read(data.count, &one))
        assertThrows(EOFException.self) { try source.readAt(data.count - 5, 6) }
    }

    func testCanBeUsedFromSeveralThreads() throws {
        let data = TestData.noise(3, 64 * Self.block)
        let source = ReadAheadSource.of(MemorySource(data))
        DispatchQueue.concurrentPerform(iterations: 2000) { i in
            let start = i * 7919 * 131 % (data.count - 300)
            XCTAssertEqual(data.part(start, 300), try? source.readAt(start, 300))
        }
    }
}
