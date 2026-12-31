import XCTest
@testable import Core

final class WorkersTests: XCTestCase {
    func testTheResultsCanBeTakenInTheirOrder() throws {
        let workers = Workers(threads: 4)
        defer { workers.close() }
        let parts = (0..<200).map { i in
            workers.start { () -> Int in
                if i % 7 == 0 { Thread.sleep(forTimeInterval: 0.002) }
                return i * i
            }
        }
        XCTAssertEqual(try parts.map { try $0.await() }, (0..<200).map { $0 * $0 })
        // A result can be read more than once.
        XCTAssertEqual(try parts[3].await(), 9)
    }

    func testNoMoreThreadsRunThanWanted() throws {
        let workers = Workers(threads: 3)
        defer { workers.close() }
        let running = Atomic(0)
        let most = Atomic(0)
        let parts = (0..<40).map { _ in
            workers.start {
                let now = running.add(1)
                most.run { $0 = max($0, now) }
                Thread.sleep(forTimeInterval: 0.002)
                running.add(-1)
            }
        }
        for part in parts { try part.await() }
        XCTAssertLessThanOrEqual(most.value, 3)
        XCTAssertGreaterThan(most.value, 1)
    }

    func testAnErrorOfTheWorkComesAsItIs() {
        let workers = Workers(threads: 2)
        defer { workers.close() }
        let part: Future<Int> = workers.start { throw UserException("broken") }
        XCTAssertEqual(userMessage { try part.await() }, "broken")
    }

    /// Work that has not begun ends with an error instead of keeping somebody waiting.
    func testClosingStopsTheWork() {
        let workers = Workers(threads: 1)
        let hasBegun = CountDown()
        let canEnd = CountDown()
        let finished = Atomic(0)
        let first = workers.start {
            hasBegun.countDown()
            canEnd.wait()
            finished.add(1)
        }
        let others = (0..<20).map { _ in workers.start { _ = finished.add(1) } }
        hasBegun.wait()
        startThread("test") {
            Thread.sleep(forTimeInterval: 0.05)
            canEnd.countDown()
        }
        workers.close()
        // Closing waits for the work that runs.
        XCTAssertEqual(finished.value, 1)
        XCTAssertNoThrow(try first.await())
        for part in others { assertThrows(CancellationException.self) { try part.await() } }
        assertThrows(CancellationException.self) { try workers.start { 1 }.await() }
    }

    func testTheNumberOfThreadsDependsOnTheMemory() {
        let processors = ProcessInfo.processInfo.activeProcessorCount
        XCTAssertEqual(Workers.countFor(1), min(processors, 16))
        XCTAssertEqual(Workers.countFor(1 << 50), 1)
        XCTAssertEqual(Workers.countFor(1, memoryOfCaller: 1 << 50), 1)
        let half = Workers.memoryOfApp / 2
        XCTAssertEqual(Workers.countFor(half / 2), min(processors, 2))
    }
}
