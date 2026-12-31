import XCTest
@testable import Core

final class TransferStatusTests: XCTestCase {
    func testTheTextChangesTwicePerSecond() {
        let speed = TransferSpeed(total: 100 << 20, lastTime: 0)
        XCTAssertNil(speed.add(1 << 20, now: 100))
        XCTAssertNil(speed.add(1 << 20, now: 499))
        XCTAssertEqual(speed.add(3 << 20, now: 500), "5.00 MB of 100 MB, 10.0 MB/s, 9 s left")
        XCTAssertNil(speed.add(1 << 20, now: 900))
        XCTAssertEqual(speed.add(4 << 20, now: 1000), "10.0 MB of 100 MB, 10.0 MB/s, 9 s left")
        XCTAssertEqual(speed.add(90 << 20, now: 1500), "100 MB of 100 MB, 61.0 MB/s")
    }

    func testCompleteFilesDoNotChangeTheSpeed() {
        let speed = TransferSpeed(total: 1000 << 20, lastTime: 0)
        speed.skip(900 << 20)
        XCTAssertEqual(speed.add(5 << 20, now: 500), "905 MB of 1000 MB, 10.0 MB/s, 9 s left")
    }

    func testMoreBytesThanExpectedStayAtTheTotal() {
        // Some servers send other sizes than their list names.
        XCTAssertEqual(TransferSpeed(total: 2 << 20, lastTime: 0).add(3 << 20, now: 500), "2.00 MB of 2.00 MB, 6.00 MB/s")
    }

    func testTheNameAndTheAmountAreSeparate() throws {
        let operation = Operation()
        let status = TransferStatus(operation: operation, total: 100 << 20)
        try operation.report(0, 100 << 20, text: "Downloading game.pkg")
        try status.add(1 << 20, "game.pkg")
        XCTAssertEqual(operation.progress.value.status, "Downloading game.pkg")
        XCTAssertNil(operation.progress.value.amount)
        Thread.sleep(forTimeInterval: 0.51)
        try status.add(1 << 20, "game.pkg")
        let progress = operation.progress.value
        XCTAssertEqual(progress.status, "game.pkg")
        XCTAssertEqual(progress.amount?.substringBefore(","), "2.00 MB of 100 MB")
        XCTAssertEqual(try XCTUnwrap(progress.fraction), 0.02, accuracy: 1e-9)
        try status.skip(48 << 20)
        XCTAssertEqual(operation.progress.value.amount, progress.amount)
        XCTAssertEqual(try XCTUnwrap(operation.progress.value.fraction), 0.5, accuracy: 1e-9)
    }
}
