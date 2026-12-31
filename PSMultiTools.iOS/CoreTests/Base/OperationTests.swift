import XCTest
@testable import Core

final class OperationTests: XCTestCase {
    private final class Resource: Closeable {
        let closed = Atomic(0)

        func close() { closed.add(1) }
    }

    func testReportsProgress() throws {
        let operation = Operation()
        try operation.begin("Reading")
        XCTAssertNil(operation.progress.value.fraction)
        XCTAssertEqual(operation.progress.value.status, "Reading")
        try operation.report(1, 4, text: "Writing", amount: "1 of 4")
        XCTAssertEqual(operation.progress.value.fraction, 0.25)
        XCTAssertEqual(operation.progress.value.status, "Writing")
        XCTAssertEqual(operation.progress.value.amount, "1 of 4")
        try operation.part(0.5, 1).part(0, 0.5).report(1, 1)
        XCTAssertEqual(operation.progress.value.fraction, 0.75)
        XCTAssertEqual(operation.progress.value.status, "Writing")
        try operation.report(10, 0)
        XCTAssertEqual(operation.progress.value.fraction, 0)
        var count = 0
        let observer = operation.progress.observe { _ in count += 1 }
        for i in 0..<100_000 { try operation.report(i, 100_000) }
        XCTAssertTrue((50...400).contains(count), "\(count) changes")
        observer.close()
        let before = count
        try operation.report(1, 1)
        XCTAssertEqual(count, before)
    }

    func testCancellingClosesWhatIsOpen() throws {
        let operation = Operation()
        let (first, second, outer) = (Resource(), Resource(), Resource())
        XCTAssertEqual(try operation.guarded(first) { _ in 5 }, 5)
        XCTAssertEqual(first.closed.value, 1)
        XCTAssertEqual(try operation.watch(second) { _ in 6 }, 6)
        XCTAssertEqual(second.closed.value, 0)
        assertThrows(CancellationException.self) {
            try operation.watch(outer) { _ in
                // The same resource twice, as a connection inside of a longer job.
                try operation.watch(outer) { _ in }
                operation.cancel()
                throw IOException("closed")
            }
        }
        XCTAssertEqual(outer.closed.value, 1)
        assertThrows(CancellationException.self) { try operation.throwIfCancelled() }
        assertThrows(CancellationException.self) { try operation.report(1, 2) }
        assertThrows(CancellationException.self) { try operation.guarded(first) { _ in } }
        XCTAssertEqual(first.closed.value, 2)
    }

    func testABranchEndsOnItsOwnOrWithTheJob() throws {
        var lines: [String] = []
        let operation = Operation { lines.append($0) }
        assertThrows(CancellationException.self) {
            try operation.branch { branch in
                branch.log("inside")
                branch.cancel()
                try branch.throwIfCancelled()
            }
        }
        XCTAssertFalse(operation.isCancelled)
        XCTAssertEqual(lines, ["inside"])
        try operation.branch { branch in
            operation.cancel()
            XCTAssertTrue(branch.isCancelled)
        }
        assertThrows(CancellationException.self) { try operation.throwIfCancelled() }
    }

    func testSleepsButNoticesTheEnd() throws {
        let operation = Operation()
        var start = uptime
        try operation.sleep(150)
        XCTAssertTrue((140...1000).contains(uptime - start))
        startThread("Test") {
            Thread.sleep(forTimeInterval: 0.1)
            operation.cancel()
        }
        start = uptime
        assertThrows(CancellationException.self) { try operation.sleep(10_000) }
        XCTAssertLessThan(uptime - start, 1000)
    }

    func testDescribesErrors() {
        XCTAssertEqual(describe(UserException("Own text.")), "Own text.")
        XCTAssertEqual(describe(HttpStatusException(503)), "The server answered with error 503.")
        XCTAssertEqual(describe(IOException.system(ENOENT)), "A file does not exist.")
        XCTAssertEqual(describe(IOException.system(ENOSPC)), "The drive is full.")
        XCTAssertEqual(describe(IOException.system(ECONNREFUSED)), "No connection. Check the IP address, the port and that the service is running.")
        XCTAssertEqual(describe(IOException.system(ETIMEDOUT)), "No answer in time.")
        XCTAssertEqual(describe(EOFException()), "The file ends too early. It is damaged or incomplete.")
        XCTAssertEqual(describe(NSError(domain: NSURLErrorDomain, code: NSURLErrorCannotFindHost)), "The server cannot be reached. Check the internet connection.")
        XCTAssertEqual(describe(NSError(domain: NSCocoaErrorDomain, code: NSFileWriteOutOfSpaceError)), "The drive is full.")
        XCTAssertEqual(describe(CancellationException()), "Canceled.")
        XCTAssertEqual(describe(IOException("Something else")), "Something else")
    }

    func testWritesSizesAndTimes() {
        let sizes = [0, 1023, 1024, 1536, 10_240, 1 << 20, 5 << 30, 3 << 40, 5000 << 40, -2048]
        XCTAssertEqual(sizes.map(ByteSize.format), ["0 B", "1023 B", "1.00 KB", "1.50 KB", "10.0 KB", "1.00 MB", "5.00 GB", "3.00 TB", "5000 TB", "-2.00 KB"])
        XCTAssertEqual([0, 59, 60, 185, 3600, 4800].map(ByteSize.formatTime), ["1 s", "59 s", "1 min 00 s", "3 min 05 s", "1 h 00 min", "1 h 20 min"])
        XCTAssertEqual(ByteSize.formatSpeed(1_572_864), "1.50 MB/s")
        // Exact halves are rounded up, like in the desktop program.
        XCTAssertEqual([1152, 1664, 2176, 2688, 10_291].map(ByteSize.format), ["1.13 KB", "1.63 KB", "2.13 KB", "2.63 KB", "10.0 KB"])
        XCTAssertEqual(Counts.files(1), "1 file")
        XCTAssertEqual(Counts.folders(2), "2 folders")
        XCTAssertEqual(Counts.bytes(2_000_000), "2,000,000 bytes")
    }
}
