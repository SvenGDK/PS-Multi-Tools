import XCTest
@testable import Core

final class PkgServerTests: XCTestCase {
    private struct Answer {
        let status: Int
        let headers: [String: String]
        let body: [UInt8]
    }

    private let log = Atomic<[String]>([])
    private let data = noise(3_500_000)
    private var server: PkgServer!
    private var shared: SharedPackage!
    private var address = ""

    override func setUpWithError() throws {
        server = try PkgServer.start(port: 0) { [log] line in log.run { $0.append(line) } }
        shared = server.share("Spiel 1 ä.pkg", MemorySource(data), "a", icon: [1, 2, 3])
        address = server.addressOf(shared, "127.0.0.1")
    }

    override func tearDown() { server.close() }

    /// Asks with the HTTP client of the system, which is another one than the one for consoles.
    private func open(_ url: String, _ headers: [String: String] = [:], method: String = "GET") throws -> Answer {
        try use(Web.open(url, method: method) { request in headers.forEach { request.setValue($1, forHTTPHeaderField: $0) } }) { answer in
            var found: [String: String] = [:]
            for name in ["Accept-Ranges", "Content-Disposition", "Content-Range", "ETag"] { found[name] = answer.header(name) }
            return Answer(status: answer.status, headers: found, body: try answer.stream().readAll())
        }
    }

    func testSendsACompleteFileAndCountsIt() throws {
        XCTAssertEqual(shared.progress, 0)
        let answer = try open(address)
        XCTAssertEqual(answer.status, 200)
        XCTAssertEqual(answer.headers["Accept-Ranges"], "bytes")
        XCTAssertEqual(answer.headers["Content-Disposition"], "attachment; filename*=UTF-8''Spiel%201%20%C3%A4.pkg")
        XCTAssertTrue(answer.body == data)
        try wait(shared, 1)
        XCTAssertEqual(shared.loaded, data.count)
    }

    func testAnswersRangesLikeABigServer() throws {
        func range(_ text: String, ifRange: String? = nil) throws -> Answer { try open(address, ifRange == nil ? ["Range": text] : ["Range": text, "If-Range": ifRange!]) }
        let first = try range("bytes=0-99")
        XCTAssertEqual(first.status, 206)
        XCTAssertEqual(first.headers["Content-Range"], "bytes 0-99/\(data.count)")
        XCTAssertEqual(first.body, data.part(0, 100))
        XCTAssertTrue(try range("bytes=3000000-").body == data.part(3_000_000, data.count - 3_000_000))
        XCTAssertEqual(try range("bytes=-500").body, data.part(data.count - 500, 500))
        XCTAssertEqual(try range("bytes=\(data.count - 10)-99999999").body, data.part(data.count - 10, 10))
        let none = try range("bytes=\(data.count)-")
        XCTAssertEqual(none.status, 416)
        XCTAssertEqual(none.headers["Content-Range"], "bytes */\(data.count)")
        // Several ranges and other units are ignored.
        XCTAssertEqual(try range("bytes=0-1,5-6").status, 200)
        XCTAssertEqual(try range("lines=0-1").status, 200)
        // A range counts only when the file is still the same.
        XCTAssertEqual(try range("bytes=0-99", ifRange: "\"other\"").status, 200)
        XCTAssertEqual(try range("bytes=0-99", ifRange: open(address, method: "HEAD").headers["ETag"]).status, 206)
    }

    func testReadsAllFormsOfRanges() throws {
        /// The status line and the range of the answer.
        func range(_ text: String) throws -> String {
            let answer = try ConsoleHttp.send("127.0.0.1", server.port, "HEAD", "/pkg/\(shared.id).pkg", Operation(), headers: ["Range": text])
            return "\(answer.status) \(answer.headers["content-range"] ?? "-")"
        }
        let size = data.count
        for text in ["bytes", "bytes=", "bytes=-", "bytes=a-b", "bytes=a-5", "bytes=5-b", "bytes=+1-2", "bytes 0-1", "bytes=5"] { XCTAssertEqual(try range(text), "200 -", text) }
        for text in ["bytes=-0", "bytes=5-4", "bytes=\(size)-\(size + 1)"] { XCTAssertEqual(try range(text), "416 bytes */\(size)", text) }
        XCTAssertEqual(try range("BYTES= 1 - 2 "), "206 bytes 1-2/\(size)")
        XCTAssertEqual(try range("bytes=-99999999"), "206 bytes 0-\(size - 1)/\(size)")
        XCTAssertEqual(try range("bytes=\(size - 1)-"), "206 bytes \(size - 1)-\(size - 1)/\(size)")
        XCTAssertEqual(try range("bytes=0-99999999999999999999"), "206 bytes 0-\(size - 1)/\(size)")
    }

    func testCountsBlocksOnce() throws {
        for _ in 0..<3 { XCTAssertEqual(try open(address, ["Range": "bytes=0-1048575"]).body.count, 1 << 20) }
        try wait(shared, 0.25)
    }

    func testKeepsAConnectionOpenForSeveralRequestsAndIgnoresAQuery() throws {
        try use(connect()) { socket in
            let path = "/pkg/\(shared.id).pkg"
            try socket.write(Array("HEAD \(path)?product=0012&x=1 HTTP/1.1\r\nHost: a\r\n\r\nGET \(path) HTTP/1.1\r\nHost: a\r\nRange: bytes=5-9\r\n\r\n".utf8))
            let input = BufferedInput(socket.input)
            let head = try readHeader(input)
            XCTAssertTrue(head.hasPrefix("HTTP/1.1 200 OK") && head.contains("Content-Length: \(data.count)") && head.contains("keep-alive"), head)
            let second = try readHeader(input)
            XCTAssertTrue(second.hasPrefix("HTTP/1.1 206"), second)
            XCTAssertEqual(try input.readExactly(5), data.part(5, 5))
            // A request can arrive in small pieces.
            for sign in Array("GET \(path) HTTP/1.0\r\nRange: bytes=7-8\r\n\r\n".utf8) {
                try socket.write([sign])
                Thread.sleep(forTimeInterval: 0.001)
            }
            let third = try readHeader(input)
            XCTAssertTrue(third.hasPrefix("HTTP/1.1 206") && third.contains("Connection: close"), third)
            XCTAssertEqual(try input.readAll(), data.part(7, 2))
        }
    }

    func testOffersIconAndDescription() throws {
        XCTAssertEqual(try open(XCTUnwrap(server.iconOf(shared, "127.0.0.1"))).body, [1, 2, 3])
        let digest = String(repeating: "AB", count: 32)
        let content = SendPackage(title: "Game", fileName: "a.pkg", key: "a", size: 3_500_000, digest: digest, address: address)
        let manifest = try open(server.manifestOf(content, address, "127.0.0.1")).body.text()
        XCTAssertEqual(
            manifest,
            "{\"originalFileSize\":3500000,\"packageDigest\":\"\(digest)\",\"numberOfSplitFiles\":1,"
                + "\"pieces\":[{\"url\":\"\(address)\",\"fileOffset\":0,\"fileSize\":3500000,\"hashValue\":\"\(String(repeating: "0", count: 40))\"}]}")
        XCTAssertNil(server.iconOf(server.share("b.pkg", MemorySource(bytes(4)), "b"), "127.0.0.1"))
    }

    func testRefusesEverythingElse() throws {
        let root = "http://127.0.0.1:\(server.port)"
        XCTAssertEqual(try open("\(root)/pkg/123456789abc.pkg").status, 404)
        XCTAssertEqual(try open("\(root)/../../etc/passwd").status, 404)
        XCTAssertEqual(try open("\(root)/pkg/\(shared.id).json").status, 404)
        XCTAssertEqual(try open(address, method: "DELETE").status, 405)
        let page = try open("\(root)/").body.text()
        XCTAssertTrue(page.contains("Spiel 1 ä.pkg"), page)
        let requests = [
            ("NONSENSE\r\n\r\n", 400), ("GET /%zz HTTP/1.1\r\n\r\n", 400), ("GET \(root)/pkg/\(shared.id).png HTTP/1.1\r\n\r\n", 200), (String(repeating: "a", count: 20_000), 431),
        ]
        for (request, status) in requests {
            try use(connect()) { socket in
                try socket.write(Array(request.utf8))
                let head = try readHeader(socket.input)
                XCTAssertTrue(head.hasPrefix("HTTP/1.1 \(status)"), head)
            }
        }
    }

    func testTheAddressDependsOnTheFile() throws {
        XCTAssertTrue(shared === server.share("Spiel 1 ä.pkg", MemorySource(data), "a"))
        XCTAssertNotEqual(server.share("Spiel 1 ä.pkg", MemorySource(data), "other folder").id, shared.id)
        server.remove(shared)
        XCTAssertEqual(try open(address).status, 404)
    }

    func testASecondTryGoesOnWhereTheConsoleStopped() throws {
        func shareAgain() -> SharedPackage { server.share("Spiel 1 ä.pkg", MemorySource(data), "a") }
        XCTAssertEqual(try open(address, ["Range": "bytes=0-1048575"]).body.count, 1 << 20)
        try wait(shared, 0.25)
        XCTAssertGreaterThan(shared.lastRequest, 0)
        XCTAssertTrue(shared === shareAgain())
        XCTAssertEqual(shared.lastRequest, 0)
        XCTAssertEqual(shared.progress, 0.25, accuracy: 0.0001)
        XCTAssertTrue(try open(address).body == data)
        try wait(shared, 1)
        // The console had everything, so it starts from the beginning.
        let again = shareAgain()
        XCTAssertEqual(server.addressOf(again, "127.0.0.1"), address)
        XCTAssertEqual(again.loaded, 0)
        XCTAssertTrue(try open(address).body == data)
        try wait(again, 1)
    }

    /// A drive that was unplugged.
    private final class BrokenSource: RandomSource, @unchecked Sendable {
        let size = 100
        let isClosed = Atomic(false)

        func read(_ position: Int, _ buffer: UnsafeMutableRawPointer, _ count: Int) throws -> Int { throw IOException("The drive is gone") }

        func close() { isClosed.value = true }
    }

    func testAFileThatIsGoneAppearsInTheLog() throws {
        let item = server.share("c.pkg", BrokenSource(), "c")
        try use(connect()) { socket in
            try socket.write(Array("GET /pkg/\(item.id).pkg HTTP/1.1\r\n\r\n".utf8))
            let input = BufferedInput(socket.input)
            XCTAssertTrue(try readHeader(input).contains("Content-Length: 100"))
            XCTAssertEqual(try input.readAll().count, 0)
        }
        try waitUntil { self.log.value.contains { $0.contains("The drive is gone") } }
    }

    func testANewTryReadsFromTheNewSource() throws {
        let broken = BrokenSource()
        let item = server.share("c.pkg", broken, "c")
        let content = data.part(0, 100)
        // The user has connected the drive again.
        XCTAssertTrue(server.share("c.pkg", MemorySource(content), "c") === item)
        XCTAssertTrue(broken.isClosed.value)
        XCTAssertEqual(try open(server.addressOf(item, "127.0.0.1")).body, content)
        // The same source stays open.
        let other = BrokenSource()
        server.share("d.pkg", other, "d")
        let again = server.share("d.pkg", other, "d")
        XCTAssertFalse(other.isClosed.value)
        server.remove(again)
        XCTAssertTrue(other.isClosed.value)
    }

    func testSaysWhenThePortIsTaken() {
        let message = userMessage { try PkgServer.start(port: server.port) }
        XCTAssertTrue(message.contains("in use"), message)
    }

    func testThePortIsFreeAfterTheEnd() throws {
        let port = server.port
        for _ in 0..<3 {
            // A connection that is still open does not keep the port.
            let socket = try connect()
            server.close()
            XCTAssertLessThan((try? socket.input.read()) ?? -1, 0)
            server = try PkgServer.start(port: port)
        }
    }

    // MARK: Large packages

    /// A package of 120 GB. Every byte depends on its place.
    private final class LargeSource: RandomSource {
        let size = 120 << 30

        static func byte(_ position: Int) -> UInt8 { UInt8(truncatingIfNeeded: position ^ position >> 9 ^ position >> 21 ^ position >> 33) }

        func read(_ position: Int, _ buffer: UnsafeMutableRawPointer, _ count: Int) -> Int {
            // Drives do not always fill the whole buffer.
            let part = min(count, size - position, 300_000)
            let bytes = buffer.assumingMemoryBound(to: UInt8.self)
            for i in 0..<part { bytes[i] = Self.byte(position + i) }
            return part
        }
    }

    func testServesLargePackagesToSeveralConnections() throws {
        let source = LargeSource()
        let item = server.share("Large.pkg", source, "large")
        let count = 12 << 20
        let starts = [0, (4 << 30) - 5, (60 << 30) + 12345, source.size - count, (100 << 30) + 1, (4 << 30) + 77, 33, source.size - 2 * count]
        let problems = Atomic<[String]>([])
        // Somebody who asks for everything and does not read it is no reason for the others to wait.
        let lazy = try connect()
        defer { lazy.close() }
        try lazy.write(Array("GET /pkg/\(item.id).pkg HTTP/1.1\r\n\r\n".utf8))
        DispatchQueue.concurrentPerform(iterations: starts.count) { i in
            let range = "\(starts[i])-\(starts[i] + count - 1)"
            do {
                let answer = try ConsoleHttp.send("127.0.0.1", server.port, "GET", "/pkg/\(item.id).pkg", Operation(), headers: ["Range": "bytes=\(range)"])
                if answer.headers["content-range"] != "bytes \(range)/\(source.size)" { problems.run { $0.append("header \(answer.headers)") } }
                let isRight = answer.body.count == count && (0..<count).allSatisfy { answer.body[$0] == LargeSource.byte(starts[i] + $0) }
                if !isRight { problems.run { $0.append("data of \(range)") } }
            } catch {
                problems.run { $0.append("\(error)") }
            }
        }
        XCTAssertEqual(problems.value, [])
        XCTAssertGreaterThan(item.loaded, 0)
    }

    // MARK: Lost sockets

    /// Takes all sockets of this process away, exactly as iOS does it with an app in the background.
    private func takeSocketsAway() throws {
        typealias Call = @convention(c) (Int32, Int32) -> Int32
        guard let address = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "pid_shutdown_sockets") else { throw XCTSkip("This system cannot take sockets away.") }
        XCTAssertEqual(unsafeBitCast(address, to: Call.self)(getpid(), 2), 0)
    }

    func testOpensThePortAgainWhenTheSystemHasTakenItAway() throws {
        let socket = try connect()
        try takeSocketsAway()
        // The system closes the connections and refuses new ones, but the server gets no error.
        XCTAssertThrowsError(try socket.input.read())
        Thread.sleep(forTimeInterval: 0.5)
        XCTAssertThrowsError(try connect())
        server.restartIfNeeded()
        XCTAssertTrue(try open(address).body == data)
        try wait(shared, 1)
        // Nothing happens as long as everything is fine.
        let next = try connect()
        server.restartIfNeeded()
        try next.write(Array("GET /pkg/\(shared.id).png HTTP/1.1\r\n\r\n".utf8))
        XCTAssertTrue(try readHeader(next.input).hasPrefix("HTTP/1.1 200"))
        next.close()
    }

    func testAClosedServerStaysClosed() throws {
        server.close()
        server.restartIfNeeded()
        XCTAssertThrowsError(try connect())
    }

    /// Puts another file in the place of the socket, so the socket itself is closed from outside.
    private func closeListener() throws {
        let port = server.port
        let listener = (0..<getdtablesize()).first { file in
            var info = sockaddr_in()
            var size = socklen_t(MemoryLayout<sockaddr_in>.size)
            return withUnsafeMutablePointer(to: &info) { info in
                info.withMemoryRebound(to: sockaddr.self, capacity: 1) { address in
                    if getsockname(file, address, &size) != 0 || address.pointee.sa_family != sa_family_t(AF_INET) { return false }
                    let isRight = in_port_t(bigEndian: info.pointee.sin_port) == port
                    // The sockets of connections have the same port, but also somebody at the other end.
                    return isRight && getpeername(file, address, &size) != 0
                }
            }
        }
        let other = Darwin.open("/dev/null", O_RDONLY)
        defer { Darwin.close(other) }
        XCTAssertGreaterThanOrEqual(dup2(other, try XCTUnwrap(listener)), 0)
    }

    func testOpensThePortAgainAfterAnError() throws {
        for _ in 0..<3 {
            try closeListener()
            server.restartIfNeeded()
            XCTAssertEqual(try open(address, ["Range": "bytes=0-9"]).body, data.part(0, 10))
        }
        // It also notices an error without help.
        try closeListener()
        try waitUntil { (try? self.connect()) != nil }
    }

    // MARK: Helpers

    private func connect() throws -> TcpSocket { try Operation().connect("127.0.0.1", server.port, timeout: 5000) { $0.timeout = 10_000 } }

    /// The server counts a block after it has sent it, so the client can be faster.
    private func wait(_ item: SharedPackage, _ expected: Double) throws { try waitUntil { item.progress == expected } }

    private func waitUntil(_ condition: () -> Bool) throws {
        let end = uptime + 10_000
        while !condition() {
            if uptime > end { return XCTFail("The server took too long. \(log.value)") }
            Thread.sleep(forTimeInterval: 0.005)
        }
    }

    private func readHeader(_ input: ByteInput) throws -> String {
        var text = [UInt8]()
        while !text.suffix(4).elementsEqual([13, 10, 13, 10]) {
            let sign = try input.read()
            if sign < 0 { throw IOException("The answer ends too early: \(text.text())") }
            text.append(UInt8(sign))
        }
        return text.text()
    }
}
