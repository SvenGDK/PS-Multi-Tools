import XCTest
@testable import Core

final class OrderedWorkTests: XCTestCase {
    private final class Piece {
        var number = 0
        var square = 0
    }

    /// Squares the numbers up to a count and returns them in the order in which they were written.
    private func squares(_ count: Int, _ operation: Operation = Operation(), failAt: Int = -1, onWrite: (Int) -> Void = { _ in }) throws -> [Int] {
        var next = 0
        var result: [Int] = []
        try OrderedWork.process(
            operation,
            { Piece() },
            { piece in
                if next == count { return false }
                piece.number = next
                next += 1
                return true
            },
            { piece in
                // The first pieces take longer than the ones behind them.
                if piece.number % 7 == 0 { usleep(200) }
                if piece.number == failAt { throw UserException("Number \(failAt)") }
                piece.square = piece.number * piece.number
            },
            { piece in
                result.append(piece.square)
                onWrite(result.count)
            }
        )
        return result
    }

    func testKeepsTheOrder() throws {
        for count in [0, 1, 2, 5, 13, 14, 15, 1000] { XCTAssertEqual(try squares(count), (0..<count).map { $0 * $0 }) }
    }

    func testPassesErrorsOnAtTheirPlace() {
        for place in [0, 1, 13, 40, 99] {
            var written = 0
            XCTAssertEqual(userMessage { try squares(100, failAt: place) { written = $0 } }, "Number \(place)")
            XCTAssertEqual(written, place)
        }
    }

    func testStopsWhenItIsCancelled() {
        for place in 1...50 {
            let operation = Operation()
            var written = 0
            assertThrows(CancellationException.self) {
                try squares(100, operation) {
                    written = $0
                    if $0 == place { operation.cancel() }
                }
            }
            XCTAssertEqual(written, place)
        }
    }

    /// Several jobs at the same time do not disturb each other.
    func testRunsInSeveralThreads() {
        let good = Atomic(0)
        DispatchQueue.concurrentPerform(iterations: 40) { i in
            if (try? squares(50 + i)) == (0..<50 + i).map({ $0 * $0 }) { good.add(1) }
        }
        XCTAssertEqual(good.value, 40)
    }
}
