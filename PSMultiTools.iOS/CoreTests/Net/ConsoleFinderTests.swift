import XCTest
@testable import Core

final class ConsoleFinderTests: XCTestCase {
    private let answer = "HTTP/1.1 200 Ok\nhost-id:1234567890AB\nhost-type:PS5\nhost-name:PS5-123\nhost-request-port:997\ndevice-discovery-protocol-version:00030010\nsystem-version:09600004\n"
    private let local = IPv4("127.0.0.1")!

    func testReadsTheAnswerToTheDiscoveryMessage() {
        XCTAssertEqual(ConsoleFinder.read(answer, "10.0.0.7"), FoundConsole(address: "10.0.0.7", console: .ps5, name: "PS5-123", version: "9.60"))
        XCTAssertEqual(
            ConsoleFinder.read("HTTP/1.1 620 Server Standby\r\nhost-type:PS4\r\nhost-name:Wohnzimmer: PS4\r\nsystem-version:07020001\r\n", "10.0.0.8"),
            FoundConsole(address: "10.0.0.8", console: .ps4, name: "Wohnzimmer: PS4", version: "7.02", isStandby: true)
        )
        XCTAssertNil(ConsoleFinder.read("SRCH * HTTP/1.1\ndevice-discovery-protocol-version:00030010\n", "10.0.0.9"))
        XCTAssertNil(ConsoleFinder.read("HTTP/1.1 200 Ok\nhost-type:TV\n", "10.0.0.9"))
    }

    func testListsTheAddressesOfANetwork() {
        func network(_ address: String, _ prefix: Int) -> LocalNetwork { LocalNetwork(name: "en0", address: IPv4(address)!, prefix: prefix) }
        let home = network("192.168.1.250", 24)
        XCTAssertEqual(home.broadcast.description, "192.168.1.255")
        XCTAssertEqual(home.hosts().count, 253)
        XCTAssertEqual(home.hosts().first?.description, "192.168.1.249")
        XCTAssertTrue(home.contains(IPv4("192.168.1.1")!) && !home.contains(IPv4("192.168.2.1")!))
        XCTAssertEqual(network("10.1.2.3", 8).hosts().count, 1021)
        XCTAssertEqual(network("10.1.2.1", 30).hosts().count, 1)
    }

    func testFindsOpenPortsAndGivesUpOnSilentAddresses() throws {
        let server = try TcpServer(port: 0, address: local)
        defer { server.close() }
        let closed = try TcpServer(port: 0, address: local)
        closed.close()
        var open: [Int] = []
        var done: Set<String> = []
        // 192.0.2.0/24 is reserved for documentation, so nobody answers.
        try PortSweep.run([local, IPv4("192.0.2.1")!], [server.port, closed.port], 400, Operation(), { open.append($1) }) { done.insert($0.description) }
        XCTAssertEqual(open, [server.port])
        XCTAssertEqual(done, ["127.0.0.1", "192.0.2.1"])
    }

    func testTriesMorePortsThanTheAppMayOpenAtOnce() throws {
        let servers = try (0..<5).map { _ in try TcpServer(port: 0, address: local) }
        defer { servers.forEach { $0.close() } }
        let wanted = Set(servers.map(\.port))
        var open: Set<Int> = []
        var done = 0
        // A Mac answers only some hundred connections to closed ports in a second, so most of them end with the time.
        try PortSweep.run([local], Array(20_000..<23_000) + wanted, 300, Operation(), { open.insert($1) }) { _ in done += 1 }
        XCTAssertTrue(open.isSuperset(of: wanted))
        XCTAssertEqual(done, 1)
        let operation = Operation()
        operation.cancel()
        assertThrows(CancellationException.self) { try PortSweep.run([local], [1], 1000, operation, { _, _ in }) { _ in } }
    }

    /// A service that answers the discovery message like a console.
    private func startConsole() throws -> UdpSocket {
        let socket = try UdpSocket()
        startThread("Test console") { [answer] in
            quietly {
                while true {
                    guard let (data, sender) = try socket.receive(timeout: 1000) else { continue }
                    if data.text() == "SRCH * HTTP/1.1\ndevice-discovery-protocol-version:00030010\n" { try socket.send(answer.utf8Bytes, to: sender) }
                }
            }
        }
        return socket
    }

    func testAsksEveryDevice() throws {
        let console = try startConsole()
        defer { console.close() }
        let finder = ConsoleFinder(networks: [], ports: ConsoleFinder.Ports(discovery: [try XCTUnwrap(console.port): "00030010"])) { _, _, _ in nil }
        var found: [FoundConsole] = []
        let start = uptime
        try finder.ask([IPv4("192.0.2.1")!, local], { !found.isEmpty }) { found.append($0) }
        XCTAssertEqual(Set(found), [FoundConsole(address: "127.0.0.1", console: .ps5, name: "PS5-123", version: "9.60")])
        XCTAssertLessThan(uptime - start, 2500)
    }

    func testHearsTheReceiverOfPackages() throws {
        let free = try UdpSocket()
        let port = try XCTUnwrap(free.port)
        free.close()
        let finder = ConsoleFinder(networks: [], ports: ConsoleFinder.Ports(beacon: port)) { _, _, _ in nil }
        var found: [FoundConsole] = []
        startThread("Test receiver") { [local] in
            quietly {
                let sender = try UdpSocket()
                defer { sender.close() }
                for text in ["something else", "PKGSENDER 1.0"] {
                    Thread.sleep(forTimeInterval: 0.2)
                    try sender.send(text.utf8Bytes, to: SocketAddress(local, port: port))
                }
            }
        }
        let end = uptime + 5000
        try finder.listen({ !found.isEmpty || uptime > end }) { found.append($0) }
        XCTAssertEqual(found, [FoundConsole(address: "127.0.0.1", console: .ps5, services: ["pkg-sender"])])
    }

    func testFindsAConsoleInEveryWay() throws {
        let console = try startConsole()
        defer { console.close() }
        let free = try UdpSocket()
        let beacon = try XCTUnwrap(free.port)
        free.close()
        let receiver = try TestHttpServer { _ in TestAnswer(200, "{\"status\":\"fail\",\"error\":\"Unsupported method: use POST /api/install\"}") }
        defer { receiver.close() }
        let ftp = try TestFtpServer()
        defer { ftp.close() }
        ftp.folder("/system_ex/app/NPXS40002")
        // The own address of this network is 127.0.0.2, so its only other device is this computer.
        let network = LocalNetwork(name: "lo0", address: IPv4("127.0.0.2")!, prefix: 30)
        let ports = ConsoleFinder.Ports(discovery: [try XCTUnwrap(console.port): "00030010"], beacon: beacon, webMan: receiver.port, ftp: [ftp.port], log: [ftp.port], installer: [receiver.port], timeout: 300)
        let steps = Atomic<[Int]>([])
        let finder = ConsoleFinder(networks: [network], ports: ports) { host, port, operation in
            let text = try ConsoleHttp.get(host, port, "/api", operation).text
            return text.contains("POST /api/install") ? (.ps5, "pkg-sender receiver") : nil
        }
        let found = try finder.find(Operation()) { list in steps.run { $0.append(list.count) } }
        XCTAssertEqual(found, [FoundConsole(address: "127.0.0.1", console: .ps5, name: "PS5-123", version: "9.60", services: ["pkg-sender receiver", "FTP server", "Kernel log"])])
        XCTAssertFalse(steps.value.isEmpty)

        // Without the installer the system apps tell which console it is.
        let other = ConsoleFinder(networks: [network], ports: ConsoleFinder.Ports(discovery: [:], beacon: beacon, webMan: 1, ftp: [ftp.port], log: [], installer: [], timeout: 300)) { _, _, _ in nil }
        XCTAssertEqual(try other.find(Operation()), [FoundConsole(address: "127.0.0.1", console: .ps5, services: ["FTP server"])])
        XCTAssertEqual(try ConsoleFinder(networks: []) { _, _, _ in nil }.find(Operation()), [])
    }

    func testRecognizesAPs3() throws {
        let page = try TestHttpServer { _ in TestAnswer(200, "<html><title>wMAN MOD 1.47</title></html>") }
        defer { page.close() }
        let network = LocalNetwork(name: "lo0", address: IPv4("127.0.0.2")!, prefix: 30)
        let finder = ConsoleFinder(networks: [network], ports: ConsoleFinder.Ports(discovery: [:], beacon: 0, webMan: page.port, ftp: [], log: [], installer: [], timeout: 300)) { _, _, _ in nil }
        XCTAssertEqual(try finder.find(Operation()), [FoundConsole(address: "127.0.0.1", console: .ps3, services: ["webMAN MOD"])])
    }

    func testStopsWhenTheUserCancels() throws {
        let operation = Operation()
        startThread("Test") {
            Thread.sleep(forTimeInterval: 0.3)
            operation.cancel()
        }
        let network = LocalNetwork(name: "test", address: IPv4("192.0.2.10")!, prefix: 24)
        let start = uptime
        assertThrows(CancellationException.self) { try ConsoleFinder(networks: [network]) { _, _, _ in nil }.find(operation) }
        XCTAssertLessThan(uptime - start, 1500)
    }
}
