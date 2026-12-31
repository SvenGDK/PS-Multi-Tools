import XCTest
@testable import Core

/// The small web servers of consoles write their answers in many ways.
final class ConsoleHttpTests: XCTestCase {
    private var server: TestTcpServer!
    private let requests = Atomic<[TestRequest]>([])
    private let operation = Operation()

    override func tearDown() { server?.close() }

    private func start(_ answer: String, resets: Bool = false) throws { try start { try $0.output.write(answer) } }

    private func start(_ answer: @escaping (TcpSocket) throws -> Void) throws {
        server?.close()
        server = try TestTcpServer { [requests] socket in
            guard let request = try TestRequest.read(BufferedInput(socket.input)) else { return }
            requests.run { $0.append(request) }
            try answer(socket)
        }
    }

    private func get(_ path: String = "/", maxSize: Int = 32 << 20) throws -> HttpAnswer { try ConsoleHttp.send("127.0.0.1", server.port, "GET", path, operation, maxSize: maxSize) }

    private func stream(_ path: String = "/") throws -> HttpStream { try HttpStream.open("127.0.0.1", server.port, path, operation) }

    func testSendsARequestInOnePiece() throws {
        try start("HTTP/1.1 201 Created\r\nX-Test: a: b\r\nContent-Length: 2\r\n\r\nokmore")
        let answer = try ConsoleHttp.send(" 127.0.0.1 ", server.port, "PUT", "/a%20b?c=d", operation, body: "body".utf8Bytes, contentType: "text/plain", headers: ["X-B": "2", "X-A": "1"])
        XCTAssertEqual(answer.status, 201)
        XCTAssertEqual(answer.text, "ok")
        XCTAssertEqual(answer.headers["x-test"], "a: b")
        XCTAssertTrue(answer.isSuccess)
        let request = requests.value[0]
        XCTAssertEqual(request.method, "PUT")
        XCTAssertEqual(request.path, "/a%20b?c=d")
        XCTAssertEqual(request.text, "body")
        XCTAssertEqual(request.headers, [
            "host": "127.0.0.1:\(server.port)", "user-agent": "PSMultiTools", "accept": "*/*", "connection": "close", "x-a": "1", "x-b": "2", "content-type": "text/plain", "content-length": "4",
        ])
        _ = try ConsoleHttp.postJson("127.0.0.1", server.port, "/x", "{}", operation)
        XCTAssertEqual(requests.value[1].headers["content-type"], "application/json")
        XCTAssertEqual(requests.value[1].text, "{}")
        assertThrows(IOException.self) { try get("/a b") }
        assertThrows(IOException.self) { try stream("/a\r\nX: y") }
    }

    func testReadsAnswersOfEveryForm() throws {
        let forms = [
            "HTTP/1.1 200 OK\r\nContent-Length: 5\r\n\r\nhello": "hello", "HTTP/1.0 200\n\nhello": "hello", "HTTP/1.1 100 Continue\r\n\r\nHTTP/1.1 200 OK\r\n\r\nhello": "hello",
            "HTTP/1.1 200 OK\r\nTransfer-Encoding: Chunked\r\n\r\n3;x=y\r\nhel\r\n2\r\nlo\r\n0\r\n\r\n": "hello", "HTTP/1.1 200 OK\r\nContent-Length: 0\r\n\r\n": "", "HTTP/1.1 200 OK\r\n\r\n": "",
        ]
        for (answer, text) in forms {
            try start(answer)
            XCTAssertEqual(try get().text, text, answer)
            let stream = try stream()
            XCTAssertEqual(try stream.readAll(100)?.text(), text, answer)
            stream.close()
        }
        try start("HTTP/1.1 404 Not Found\r\nContent-Length: 4\r\n\r\ngone")
        XCTAssertEqual(try get().text, "gone")
        assertThrows(HttpStatusException.self) { try get().requireSuccess() }
        for status in [204, 304] {
            try start("HTTP/1.1 \(status) Nothing\r\nContent-Length: 10\r\n\r\n")
            XCTAssertEqual(try get().body, [])
        }
        try start("HTTP/1.1 200 OK\r\nContent-Length: 10\r\n\r\n")
        XCTAssertEqual(try ConsoleHttp.send("127.0.0.1", server.port, "HEAD", "/", operation).headers["content-length"], "10")
    }

    func testNoticesDamagedAnswers() throws {
        let damaged = [
            "", "SSH-2.0-x\r\n", "HTTP/1.1\r\n\r\n", "HTTP/1.1 abc\r\n\r\n", "HTTP/1.1 200 OK\r\nContent-Length: 9\r\n\r\nhello", "HTTP/1.1 200 OK\r\nTransfer-Encoding: chunked\r\n\r\nxyz\r\n",
            "HTTP/1.1 200 OK\r\nTransfer-Encoding: chunked\r\n\r\n-5\r\nhello", "HTTP/1.1 200 OK\r\nTransfer-Encoding: chunked\r\n\r\n5\r\nhe", "HTTP/1.1 200 OK\r\n" + String(repeating: "x", count: 70_000),
            "HTTP/1.1 200 OK\r\n" + (0..<250).map { "X-\($0): 1\r\n" }.joined() + "\r\n",
        ]
        for answer in damaged {
            try start(answer)
            assertThrows(IOException.self) { try get() }
            assertThrows(IOException.self) { try use(stream()) { try $0.readAll(1000) } }
        }
    }

    func testAnEndTheHardWayIsAnEndWhenTheLengthIsUnknown() throws {
        for (head, pause) in [("HTTP/1.0 200 OK\r\n\r\n", 0.2), ("HTTP/1.0 200 OK\r\n\r\n", 0), ("HTTP/1.0 200 OK\r\nContent-Length: 10\r\n\r\n", 0.2)] {
            try start { socket in
                try socket.output.write(head + "hello")
                Thread.sleep(forTimeInterval: pause)
                socket.resetOnClose()
            }
            if head.contains("Length") {
                assertThrows(IOException.self) { try get() }
                assertThrows(IOException.self) { try use(stream()) { try $0.readAll(1000) } }
            } else {
                XCTAssertEqual(try get().text, "hello")
                XCTAssertEqual(try use(stream()) { try $0.readAll(1000)?.text() }, "hello")
            }
        }
    }

    func testLimitsTheSizeOfAnswers() throws {
        let data = noise(100_000)
        for hasLength in [true, false] {
            try start { socket in
                try socket.output.write("HTTP/1.1 200 OK\r\n" + (hasLength ? "Content-Length: \(data.count)\r\n" : "") + "\r\n")
                try socket.output.write(data)
            }
            XCTAssertEqual(try get().body, data)
            XCTAssertGreaterThanOrEqual(try get(maxSize: 1000).body.count, 1000)
            XCTAssertNil(try use(stream()) { try $0.readAll(1000) })
            XCTAssertEqual(try use(stream()) { try $0.readAll(data.count) }, data)
            XCTAssertEqual(try use(stream()) { $0.length }, hasLength ? data.count : -1)
        }
    }

    func testTellsWhetherTheRequestWasSent() throws {
        let closed = try TcpServer(port: 0, address: IPv4("127.0.0.1")!)
        closed.close()
        assertThrows(NotConnectedException.self) { try HttpStream.open("127.0.0.1", closed.port, "/", operation) }
        assertThrows(ConnectException.self) { try ConsoleHttp.get("127.0.0.1", closed.port, "/", operation) }
        try start { _ in Thread.sleep(forTimeInterval: 2) }
        assertThrows(SocketTimeoutException.self) { try ConsoleHttp.get("127.0.0.1", server.port, "/", operation, answerTime: 100) }
        assertThrows(SocketTimeoutException.self) { try HttpStream.open("127.0.0.1", server.port, "/", operation, answerTime: 100) }
        let job = Operation()
        startThread("Test") {
            Thread.sleep(forTimeInterval: 0.2)
            job.cancel()
        }
        let start = uptime
        assertThrows(CancellationException.self) { try ConsoleHttp.get("127.0.0.1", server.port, "/", job) }
        XCTAssertLessThan(uptime - start, 1500)
    }

    func testEncodesValuesAndPaths() {
        XCTAssertEqual(ConsoleHttp.encode("a b+c*d~e/ä&=.-_"), "a%20b%2Bc%2Ad~e%2F%C3%A4%26%3D.-_")
        XCTAssertEqual(ConsoleHttp.encodePath("/dev_hdd0/GAMES/a b/ü.iso"), "/dev_hdd0/GAMES/a%20b/%C3%BC.iso")
        XCTAssertEqual(ConsoleHttp.encodePath("a//b/"), "a//b/")
        XCTAssertEqual(ConsoleHttp.encode(""), "")
    }
}
