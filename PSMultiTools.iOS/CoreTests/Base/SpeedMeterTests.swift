import XCTest
@testable import Core

final class SpeedMeterTests: XCTestCase {
    private let meter = SpeedMeter()

    /// A point of a job in MB. The part of the job covers the progress bar from `from` to `to`.
    private func at(_ done: Int, _ total: Int, _ from: Double = 0, _ to: Double = 1, amount: String? = nil) -> JobProgress {
        JobProgress(fraction: from + (to - from) * Double(done) / Double(total), done: done << 20, total: total << 20, amount: amount)
    }

    func testSpeedAndTimeAppearAfterSomeSeconds() {
        XCTAssertEqual(meter.describe(at(0, 100), now: 0), "0 B of 100 MB")
        XCTAssertEqual(meter.describe(at(10, 100), now: 1000), "10.0 MB of 100 MB, 10.0 MB/s")
        _ = meter.describe(at(20, 100), now: 2000)
        XCTAssertEqual(meter.describe(at(30, 100), now: 3000), "30.0 MB of 100 MB, 10.0 MB/s, 7 s left")
        XCTAssertEqual(meter.describe(at(100, 100), now: 4000), "100 MB of 100 MB, 25.0 MB/s")
    }

    func testAJobThatContinuesDoesNotCountTheOldBytes() {
        _ = meter.describe(at(80, 100), now: 0)
        XCTAssertEqual(meter.describe(at(82, 100), now: 1000), "82.0 MB of 100 MB, 2.00 MB/s")
    }

    func testTheNextPartKeepsSpeedAndTime() {
        for i in 0...5 { _ = meter.describe(at(i * 10, 50, 0, 0.5), now: i * 1000) }
        XCTAssertEqual(meter.describe(at(10, 50, 0.5, 1), now: 6000), "10.0 MB of 50.0 MB, 10.0 MB/s, 4 s left")
    }

    func testOldValuesLoseTheirWeight() {
        for i in 0...10 { _ = meter.describe(at(i, 1000), now: i * 1000) }
        var text = ""
        for i in 1...11 { text = meter.describe(at(10 + i * 40, 1000), now: 10_000 + i * 1000) }
        XCTAssertEqual(text, "450 MB of 1000 MB, 40.0 MB/s, 13 s left")
    }

    func testAJobThatStandsStillHasNoSpeed() {
        for i in 0...3 { _ = meter.describe(at(i * 10, 100), now: i * 1000) }
        var text = ""
        for i in 4...14 { text = meter.describe(at(30, 100), now: i * 1000) }
        XCTAssertEqual(text, "30.0 MB of 100 MB")
    }

    func testJobsWithoutBytesHaveNoText() {
        XCTAssertEqual(meter.describe(JobProgress(status: "Reading"), now: 0), "")
        XCTAssertEqual(meter.describe(JobProgress(fraction: 0.5, status: "File 5", done: 5, total: 10), now: 1000), "")
    }

    func testAJobCanMeasureItsSpeedItself() {
        XCTAssertEqual(meter.describe(at(10, 100, amount: ""), now: 0), "")
        XCTAssertEqual(meter.describe(at(10, 100, amount: "10.0 MB of 100 MB, 5.00 MB/s"), now: 1000), "10.0 MB of 100 MB, 5.00 MB/s")
    }
}
