import XCTest
@testable import Core

final class ReceiverStarterTests: XCTestCase {
    override func setUp() { InstallFiles.load.value = InstallSamples.read }

    /// The receiver answers as soon as `isRunning` is set.
    private func receiver(_ isRunning: Atomic<Bool>) throws -> TestHttpServer {
        try TestHttpServer { _ in
            isRunning.value ? TestAnswer(status: 404, text: "{\"status\":\"fail\",\"error\":\"use POST /api/install\"}") : TestAnswer(status: 503, text: "")
        }
    }

    func testSendsTheProgramAndWaitsForItsAnswer() throws {
        let isRunning = Atomic(false)
        let loader = try TestTcpServer.receiver()
        defer { loader.close() }
        let web = try receiver(isRunning)
        defer { web.close() }
        startThread("Test") {
            _ = loader.awaitReceived(1)
            Thread.sleep(forTimeInterval: 0.7)
            isRunning.value = true
        }
        XCTAssertTrue(try ReceiverStarter.canStart("127.0.0.1", loaderPort: loader.port))
        let found = try ReceiverStarter.start("127.0.0.1", Operation(), loaderPort: loader.port, port: web.port)
        XCTAssertEqual(found, FoundInstaller(kind: .receiver, port: web.port))
        // The first connection was the check.
        let programs = loader.received.value.filter { !$0.isEmpty }
        XCTAssertEqual(programs.count, 1)
        XCTAssertTrue(try programs[0] == InstallSamples.read("ps5-receiver.elf"))
    }

    func testCanBeCancelledWhileItWaits() throws {
        let loader = try TestTcpServer.receiver()
        defer { loader.close() }
        let web = try receiver(Atomic(false))
        defer { web.close() }
        let operation = Operation()
        startThread("Test") {
            _ = loader.awaitReceived(1)
            Thread.sleep(forTimeInterval: 0.3)
            operation.cancel()
        }
        assertThrows(CancellationException.self) { try ReceiverStarter.start("127.0.0.1", operation, loaderPort: loader.port, port: web.port) }
    }

    func testNeedsARunningLoader() throws {
        let port = try TcpServer(port: 0).port
        XCTAssertFalse(try ReceiverStarter.canStart("127.0.0.1", loaderPort: port))
        userMessage { try ReceiverStarter.start("127.0.0.1", Operation(), loaderPort: port, port: port) }
    }
}
