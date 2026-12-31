import XCTest
@testable import Core

/// The expected orders come from the C# library.
final class KrakenCountSortTests: XCTestCase {
    func testValuesWithTheSameCountHaveTheSameOrderAsInTheDesktopProgram() {
        // The first two lists have very uneven parts, so a heap has to sort some of them.
        check(
            [38, 39, 15, 16, 10, 11, 17, 18, 36, 37, 25, 26, 20, 21, 7, 8, 11, 12, 30, 31, 36, 37, 16, 17, 17, 18, 34, 35, 1, 2, 37, 38],
            [28, 29, 14, 15, 4, 16, 5, 17, 2, 22, 3, 23, 6, 24, 25, 7, 12, 13, 10, 11, 18, 19, 26, 27, 8, 20, 30, 21, 9, 31, 0, 1])
        check(
            [1, 31, 3, 20, 7, 18, 31, 24, 14, 22, 14, 20, 9, 6, 1, 29, 5, 10, 24, 15, 26, 26, 24, 7, 9, 17, 11, 6],
            [0, 14, 2, 16, 13, 27, 4, 23, 12, 24, 17, 26, 8, 10, 19, 25, 5, 3, 11, 9, 22, 7, 18, 21, 20, 15, 1, 6])
        check([5, 5, 5, 5, 5, 5, 5, 5, 5, 5], [0, 8, 7, 6, 5, 4, 3, 2, 1, 9])
        check([4, 3, 2, 1, 4, 3, 2, 1, 4, 3, 2, 1], [11, 7, 3, 10, 6, 2, 1, 5, 9, 8, 4, 0])
        check([3, 1, 2, 2], [1, 3, 2, 0])
        check([1, 2, 1], [2, 0, 1])
        check([2, 1], [1, 0])
    }

    private func check(_ counts: [Int32], _ expected: [Int32], line: UInt = #line) {
        var sorted = counts
        var values = (0..<counts.count).map { Int32($0) }
        sorted.withUnsafeMutableBufferPointer { counts in
            values.withUnsafeMutableBufferPointer { KrakenCountSort(counts: counts.baseAddress!, values: $0.baseAddress!).sort(counts.count) }
        }
        XCTAssertEqual(sorted, counts.sorted(), line: line)
        XCTAssertEqual(values, expected, line: line)
    }
}
