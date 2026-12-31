import XCTest
@testable import Core

final class TurnsTests: XCTestCase {
    private let turns = Turns(2)
    private let order = Atomic<[String]>([])

    /// Starts a job and waits until it works or has a place in the queue.
    @discardableResult
    private func start(_ name: String, _ end: CountDown, _ operation: Operation = Operation()) -> CountDown {
        let isDone = CountDown()
        startThread(name) { [turns, order] in
            do {
                try turns.take(operation) {
                    order.run { $0.append(name) }
                    end.wait()
                }
            } catch {
                order.run { $0.append("\(name) cancelled") }
            }
            isDone.countDown()
        }
        let limit = uptime + 5000
        while !order.value.contains(name) && operation.progress.value.status != "Waiting" && uptime < limit { Thread.sleep(forTimeInterval: 0.002) }
        return isDone
    }

    private func waitFor(_ text: String) {
        let limit = uptime + 5000
        while !order.value.contains(text) && uptime < limit { Thread.sleep(forTimeInterval: 0.002) }
        XCTAssertTrue(order.value.contains(text), "\(text) is missing in \(order.value)")
    }

    func testJobsWorkInTheOrderOfTheirStart() throws {
        let ends = (0..<5).map { _ in CountDown() }
        let workers = ends.enumerated().map { start("job \($0.offset)", $0.element) }
        XCTAssertEqual(order.value, ["job 0", "job 1"])
        ends[1].countDown()
        waitFor("job 2")
        ends[2].countDown()
        waitFor("job 3")
        ends[0].countDown()
        waitFor("job 4")
        ends[3].countDown()
        ends[4].countDown()
        XCTAssertTrue(workers.allSatisfy { $0.wait(milliseconds: 5000) })
        XCTAssertEqual(order.value, (0..<5).map { "job \($0)" })
        XCTAssertEqual(try turns.take(Operation()) { 1 }, 1)
    }

    func testACancelledJobLeavesTheQueue() {
        let end = CountDown()
        let first = (0..<2).map { start("job \($0)", end) }
        let cancelled = Operation()
        let waiting = start("waiting", end, cancelled)
        let last = start("last", end)
        cancelled.cancel()
        waitFor("waiting cancelled")
        end.countDown()
        XCTAssertTrue((first + [waiting, last]).allSatisfy { $0.wait(milliseconds: 5000) })
        XCTAssertEqual(order.value, ["job 0", "job 1", "waiting cancelled", "last"])
        // Both places are free again.
        let both = CountDown(2)
        for _ in 0..<2 {
            startThread("Test") { [turns] in
                try? turns.take(Operation()) {
                    both.countDown()
                    XCTAssertTrue(both.wait(milliseconds: 5000))
                }
            }
        }
        XCTAssertTrue(both.wait(milliseconds: 5000))
    }

    func testAnErrorGivesThePlaceBack() throws {
        for _ in 0..<3 { XCTAssertEqual(userMessage { try turns.take(Operation()) { throw UserException("problem") } }, "problem") }
        XCTAssertEqual(try turns.take(Operation()) { "fine" }, "fine")
    }
}
