import XCTest
@testable import Core

final class ConnectingTests: XCTestCase {
    private var server: TcpServer!

    override func setUpWithError() throws { server = try TcpServer(port: 0, address: IPv4("127.0.0.1")!) }

    override func tearDown() { server.close() }

    func testCancellingClosesTheConnectionThatIsBeingOpened() {
        let operation = Operation()
        var attempt: TcpSocket?
        assertThrows(CancellationException.self) {
            try operation.connect("127.0.0.1", server.port) {
                attempt = $0
                operation.cancel()
            }
        }
        XCTAssertEqual(attempt?.isClosed, true)
    }

    func testAnOpenConnectionStaysOpenUntilItsJobIsCancelled() throws {
        let operation = Operation()
        let socket = try operation.connect("127.0.0.1", server.port)
        defer { socket.close() }
        XCTAssertFalse(socket.isClosed)
        assertThrows(CancellationException.self) {
            try operation.guarded(socket) {
                operation.cancel()
                return try $0.input.read()
            }
        }
        XCTAssertTrue(socket.isClosed)
    }

    func testACancelledJobDoesNotConnectAtAll() {
        let operation = Operation()
        operation.cancel()
        assertThrows(CancellationException.self) { try operation.connect("127.0.0.1", server.port) }
    }

    func testCancellingEndsAnAttemptThatNobodyAnswers() {
        let operation = Operation()
        startThread("Test") {
            Thread.sleep(forTimeInterval: 0.2)
            operation.cancel()
        }
        let start = uptime
        // 192.0.2.0/24 is reserved for documentation, so nobody answers.
        assertThrows(CancellationException.self) { try operation.connect("192.0.2.1", 9, timeout: 10_000) }
        XCTAssertLessThan(uptime - start, 2000)
    }

    func testTheAppCanRefuseConnections() {
        let refusal = UserException("Not allowed.")
        Connections.requirePermission.value = { throw refusal }
        defer { Connections.requirePermission.value = nil }
        XCTAssertEqual(userMessage { try Connections.open("127.0.0.1", server.port) }, "Not allowed.")
    }

    func testReportsWhatIsWrongWithAnAddress() throws {
        XCTAssertEqual(userMessage { try Connections.resolve(" ") }, "Enter the IP address of the console first.")
        XCTAssertEqual(userMessage { try Connections.resolve("192.168.0") }, "192.168.0 is not a valid IP address.")
        XCTAssertEqual(userMessage { try Connections.open("127.0.0.1", 0) }, "Enter a port from 1 to 65535.")
        XCTAssertEqual(try Connections.resolve(" 192.168.178.20 ").host, "192.168.178.20")
        XCTAssertEqual(try Connections.resolve("::1").host, "::1")
        XCTAssertEqual(try Connections.resolve("::1").with(port: 2121).port, 2121)
        XCTAssertEqual(try Connections.resolve("localhost").host, "127.0.0.1")
        XCTAssertEqual(userMessage { try Connections.resolve("no-such-name.invalid") }, "No device in the network has the name no-such-name.invalid.")
    }

    func testTellsOpenPortsFromClosedOnes() throws {
        let local = try Connections.resolve("127.0.0.1")
        XCTAssertTrue(Connections.isOpen(local, server.port, 1000))
        server.close()
        // The port is free at once.
        XCTAssertFalse(Connections.isOpen(local, server.port, 1000))
        try TcpServer(port: server.port, address: IPv4("127.0.0.1")!).close()
        XCTAssertFalse(Connections.isOpen(local, 0, 1000))
        XCTAssertFalse(Connections.isOpen(local, 70_000, 1000))
        XCTAssertFalse(Connections.isOpen(try Connections.resolve("192.0.2.1"), 80, 100))
    }

    func testClosingAServerEndsACallThatWaits() throws {
        let server = try TcpServer(port: 0, address: IPv4("127.0.0.1")!)
        let isDone = CountDown()
        let error = Atomic<Error?>(nil)
        startThread("Test") {
            do { _ = try server.accept() } catch let problem { error.value = problem }
            isDone.countDown()
        }
        Thread.sleep(forTimeInterval: 0.1)
        let start = uptime
        server.close()
        XCTAssertLessThan(uptime - start, 100)
        XCTAssertTrue(isDone.wait(milliseconds: 1000))
        XCTAssertTrue(error.value is SocketException)
        assertThrows(SocketException.self) { try server.accept() }
        assertThrows(PortInUseException.self) {
            let first = try TcpServer(port: 0, address: IPv4("127.0.0.1")!)
            defer { first.close() }
            return try TcpServer(port: first.port, address: IPv4("127.0.0.1")!)
        }
    }

    func testKnowsTheNetworksOfTheDevice() {
        for network in Connections.localNetworks() {
            XCTAssertTrue((1...32).contains(network.prefix), "\(network)")
            XCTAssertTrue(network.contains(network.address) && network.contains(network.broadcast), "\(network)")
            XCTAssertFalse(network.address.isLoopback, "\(network)")
            XCTAssertEqual(Connections.addressTowards(network.hosts().first?.description ?? ""), network.address.description)
        }
        XCTAssertEqual(Connections.addressTowards("127.0.0.1"), "127.0.0.1")
        XCTAssertNil(Connections.addressTowards("192.168.0"))
    }

    func testReadsDataAndTheEndOfAConnection() throws {
        let pair = try pairOfSockets()
        let (client, console) = (pair.client, pair.server)
        try client.output.write("hello")
        try client.finishWriting()
        XCTAssertEqual(try console.input.readAll().text(), "hello")
        try console.output.write("bye")
        console.close()
        XCTAssertEqual(try client.input.readAll().text(), "bye")
        client.close()
        assertThrows(SocketException.self) { try client.input.read() }
        assertThrows(SocketException.self) { try client.output.write("x") }
    }

    func testAResetIsAnError() throws {
        let pair = try pairOfSockets()
        let (client, console) = (pair.client, pair.server)
        console.resetOnClose()
        console.close()
        var reset: String?
        do { while try client.input.read() >= 0 {} } catch let error as SocketException { reset = error.message }
        XCTAssertEqual(reset, IOException.system(ECONNRESET).message)
    }

    /// The system overlooks some of the resets that come right after data. Then it has to ask the other side.
    func testNoticesEveryResetSoon() throws {
        for _ in 0..<5 {
            let pair = try pairOfSockets()
            let start = uptime
            startThread("Test") {
                quietly { for _ in 0..<5 { try pair.server.output.write(bytes(60_000)) } }
                pair.server.resetOnClose()
                pair.server.close()
            }
            assertThrows(SocketException.self) {
                var buffer = bytes(1 << 18)
                while try pair.client.input.read(&buffer) >= 0 {}
            }
            XCTAssertLessThan(uptime - start, 10_000)
        }
    }

    func testAPauseThatIsTooLongIsAnError() throws {
        let pair = try pairOfSockets()
        pair.client.timeout = 150
        let start = uptime
        assertThrows(SocketTimeoutException.self) { try pair.client.input.read() }
        XCTAssertTrue((140...1000).contains(uptime - start))
        // The connection is still fine.
        try pair.server.output.write("x")
        XCTAssertEqual(try pair.client.input.read(), 120)
    }

    private func pairOfSockets() throws -> (client: TcpSocket, server: TcpSocket) {
        let client = try Connections.open("127.0.0.1", server.port)
        return (client, try server.accept())
    }

    func testRunsWorkAtTheSameTimeAndKeepsTheOrder() throws {
        let running = Atomic(0)
        let most = Atomic(0)
        let result = try Array(0..<60).mapParallel(Operation(), threads: 20) { number -> Int in
            let now = running.add(1)
            most.run { $0 = max($0, now) }
            Thread.sleep(forTimeInterval: 0.01)
            running.add(-1)
            return number * 2
        }
        XCTAssertEqual(result, (0..<60).map { $0 * 2 })
        XCTAssertTrue((5...20).contains(most.value), "\(most.value) at the same time")
        XCTAssertEqual(try [Int]().mapParallel(Operation()) { $0 }, [])
        XCTAssertEqual(try [7].mapParallel(Operation()) { $0 + 1 }, [8])
    }

    func testPassesOnTheFirstErrorOfParallelWork() {
        let count = Atomic(0)
        XCTAssertEqual(
            userMessage {
                try Array(0..<1000).mapParallel(Operation(), threads: 4) { number -> Int in
                    count.add(1)
                    if number == 5 { throw UserException("five") }
                    return number
                }
            },
            "five"
        )
        XCTAssertLessThan(count.value, 1000)
        let operation = Operation()
        assertThrows(CancellationException.self) {
            try Array(0..<1000).mapParallel(operation, threads: 4) { number -> Int in
                if number == 5 { operation.cancel() }
                return number
            }
        }
    }
}
