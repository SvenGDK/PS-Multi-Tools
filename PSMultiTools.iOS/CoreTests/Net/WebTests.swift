import XCTest
@testable import Core

/// Requests against a server on this computer whose script writes every byte itself.
final class WebTests: XCTestCase {
    private var server: TestTcpServer!
    private let requests = Atomic<[TestRequest]>([])

    override func tearDown() { server?.close() }

    /// Starts a server. Every connection gets one answer.
    private func start(_ answer: @escaping (TestRequest, TcpSocket) throws -> Void) throws {
        server = try TestTcpServer { [requests] socket in
            guard let request = try TestRequest.read(BufferedInput(socket.input)) else { return }
            requests.run { $0.append(request) }
            try answer(request, socket)
        }
    }

    private func address(_ path: String = "/") -> String { "http://127.0.0.1:\(server.port)\(path)" }

    private static func send(_ socket: TcpSocket, _ status: Int, _ body: [UInt8] = [], _ headers: [String] = []) throws {
        try socket.output.write((["HTTP/1.1 \(status) Test", "Content-Length: \(body.count)", "Connection: close"] + headers + ["", ""]).joined(separator: "\r\n"))
        try socket.output.write(body)
    }

    private func failure<R>(file: StaticString = #filePath, line: UInt = #line, _ work: () throws -> R) -> IOException {
        do {
            _ = try work()
            XCTFail("An error was expected.", file: file, line: line)
        } catch let error as IOException {
            return error
        } catch {
            XCTFail("An error of the connection was expected, not \(error).", file: file, line: line)
        }
        return IOException()
    }

    func testReadsPagesAndSmallFiles() throws {
        let data = noise(300_000)
        try start { request, socket in
            switch request.path {
            case "/text": try Self.send(socket, 200, "Käse".utf8Bytes)
            case "/data": try Self.send(socket, 200, data)
            case "/json": try Self.send(socket, 200, "{\"a\":[1,2]}".utf8Bytes)
            case "/empty": try Self.send(socket, 200)
            case "/error": try Self.send(socket, 500, "why".utf8Bytes)
            default: try Self.send(socket, 404, "nothing".utf8Bytes)
            }
        }
        XCTAssertEqual(try Web.text(address("/text")), "Käse")
        XCTAssertEqual(try Web.bytes(address("/data"), operation: Operation()), data)
        XCTAssertEqual(try Web.bytes(address("/empty")), [])
        XCTAssertNil(try Web.bytes(address("/none")))
        XCTAssertEqual(try Web.json(address("/json"))["a"]?.list, [.number(1), .number(2)])
        XCTAssertEqual((failure { try Web.text(address("/error")) } as? HttpStatusException)?.status, 500)
        XCTAssertEqual(failure { try Web.json(address("/text")) }.message, "The answer of the server is damaged.")
        XCTAssertEqual(userMessage { try Web.json(address("/none")) }, "Nothing found at \(address("/none")).")
        XCTAssertEqual(userMessage { try Web.bytes(address("/data"), maxSize: 100_000) }, "The file at \(address("/data")) is too large.")
        XCTAssertEqual(userMessage { try Web.text("ftp://127.0.0.1/") }, "The address has to start with http:// or https://.")
        // The content of an error is there, too.
        let answer = try Web.open(address("/error"))
        XCTAssertEqual(try answer.stream().readAll().text(), "why")
        XCTAssertEqual(requests.value.first?.headers["user-agent"], Web.userAgent)
        XCTAssertEqual(requests.value.first?.method, "GET")
        XCTAssertTrue(Web.isAddress("https://example.invalid/a b") && !Web.isAddress("example.invalid"))
    }

    func testFollowsRedirectionsItself() throws {
        try start { request, socket in
            switch request.path {
            case "/a": try Self.send(socket, 302, [], ["Location: b?x=1"])
            case "/b?x=1": try Self.send(socket, 301, [], ["Location: //\(request.headers["host"]!)/c d"])
            case "/c%20d": try Self.send(socket, 200, (request.headers["x-step"] ?? "").utf8Bytes)
            case "/empty": try Self.send(socket, 302, "no place".utf8Bytes)
            case "/mail": try Self.send(socket, 302, [], ["Location: mailto:a@example.invalid"])
            default: try Self.send(socket, 303, [], ["Location: \(request.path)"])
            }
        }
        var steps: [String] = []
        let answer = try Web.open(address("/a")) {
            steps.append($0.url!.path)
            $0.setValue(String(steps.count), forHTTPHeaderField: "X-Step")
        }
        XCTAssertEqual(answer.url, address("/c%20d"))
        XCTAssertEqual(try answer.stream().readAll().text(), "3")
        XCTAssertEqual(steps, ["/a", "/b", "/c d"])
        // Without a target the answer is an answer like any other.
        let empty = try Web.open(address("/empty"))
        XCTAssertEqual(empty.status, 302)
        XCTAssertEqual(try empty.stream().readAll().text(), "no place")
        XCTAssertEqual(failure { try Web.open(address("/mail")) }.message, "The server leads to an address that is not valid.")
        requests.value = []
        XCTAssertEqual(failure { try Web.open(address("/loop")) }.message, "Too many redirections.")
        XCTAssertEqual(requests.value.count, 10)
    }

    func testSendsAMethodAndABody() throws {
        try start { request, socket in try Self.send(socket, 200, "\(request.method) \(request.text) \(request.headers["content-type"] ?? "")".utf8Bytes) }
        let answer = try Web.open(address(), method: "POST") {
            $0.httpBody = Data("hello".utf8)
            $0.setValue("text/plain", forHTTPHeaderField: "Content-Type")
        }
        XCTAssertEqual(try answer.stream().readAll().text(), "POST hello text/plain")
        XCTAssertEqual(try Web.open(address(), method: "DELETE").stream().readAll().text(), "DELETE  ")
        let head = try Web.open(address(), method: "HEAD")
        XCTAssertEqual(head.length, 6)
        XCTAssertEqual(try head.stream().readAll(), [])
    }

    func testRemembersNothing() throws {
        try start { _, socket in try Self.send(socket, 200, "x".utf8Bytes, ["Set-Cookie: a=b; Path=/", "Cache-Control: public, max-age=3600", "Last-Modified: Thu, 01 Jan 2026 00:00:00 GMT", "ETag: \"1\""]) }
        for _ in 0..<3 { XCTAssertEqual(try Web.text(address("/a")), "x") }
        XCTAssertEqual(requests.value.count, 3)
        XCTAssertTrue(requests.value.allSatisfy { $0.headers["cookie"] == nil && $0.headers["if-none-match"] == nil && $0.headers["if-modified-since"] == nil })
    }

    func testUnpacksPagesButNotPartsOfFiles() throws {
        let text = String(repeating: "Hello ", count: 10_000)
        var packed: [UInt8] = [0x1F, 0x8B, 8, 0, 0, 0, 0, 0, 0, 3] + Zlib.pack(text.utf8Bytes, raw: true) + bytes(8)
        packed.putI32le(packed.count - 8, crc32(text.utf8Bytes))
        packed.putI32le(packed.count - 4, text.utf8.count)
        try start { [packed] request, socket in
            if request.headers["accept-encoding"]?.contains("gzip") == true { try Self.send(socket, 200, packed, ["Content-Encoding: gzip"]) } else { try Self.send(socket, 206, [1, 2], ["Content-Range: bytes 0-1/9"]) }
        }
        XCTAssertEqual(try Web.text(address()), text)
        // The size of the packed form would be wrong here.
        XCTAssertEqual(try Web.open(address()).length, -1)
        let answer = try Web.open(address()) { $0.setValue("bytes=0-1", forHTTPHeaderField: "Range") }
        XCTAssertEqual(answer.length, 2)
        XCTAssertEqual(try answer.stream().readAll(), [1, 2])
        XCTAssertEqual(requests.value.last?.headers["accept-encoding"], "identity")
    }

    func testReadsHeaders() throws {
        try start { _, socket in try Self.send(socket, 200, [], ["X-Name:  a b ", "x-other: Käse", "X-Empty:", "Content-Disposition: attachment; filename=\"日本.zip\""]) }
        let answer = try Web.open(address())
        XCTAssertEqual(answer.header("x-name"), "a b")
        XCTAssertEqual(answer.header("X-NAME"), "a b")
        XCTAssertNil(answer.header("X-None"))
        XCTAssertEqual(answer.length, 0)
        XCTAssertEqual(answer.header("X-Other"), "Käse")
        XCTAssertEqual(answer.header("Content-Disposition"), "attachment; filename=\"日本.zip\"")
    }

    func testNoticesAnIncompleteAnswer() throws {
        let data = noise(200_000)
        try start { _, socket in
            try socket.output.write("HTTP/1.1 200 OK\r\nContent-Length: 300000\r\n\r\n")
            try socket.output.write(data)
        }
        let answer = try Web.open(address())
        XCTAssertEqual(answer.length, 300_000)
        var received: [UInt8] = []
        var buffer = bytes(5000)
        _ = failure { while case let read = try answer.stream().read(&buffer), read >= 0 { received += buffer[0..<read] } }
        XCTAssertEqual(received, data, "Everything that has arrived counts.")
    }

    /// Sends nothing, or only a part of the content. The system holds back the head for the moment when the type is missing or plain text.
    private static func sendHalf(_ request: TestRequest, _ socket: TcpSocket) throws {
        let types = ["/half": "Content-Type: application/octet-stream\r\n", "/text": "Content-Type: text/plain\r\n", "/untyped": ""]
        if let type = types[request.path] { try socket.output.write("HTTP/1.1 200 OK\r\n\(type)Content-Length: 10\r\n\r\n123") }
        Thread.sleep(forTimeInterval: 5)
    }

    func testEndsAWaitThatIsTooLong() throws {
        try start(Self.sendHalf)
        var start = uptime
        let answer = try Web.open(address("/half"), answerTime: 200)
        XCTAssertEqual(try answer.stream().readExactly(3), "123".utf8Bytes)
        XCTAssertTrue(failure { try answer.stream().read() } is SocketTimeoutException)
        XCTAssertTrue((150...1500).contains(uptime - start), "\(uptime - start) ms")
        for path in ["/silent", "/untyped", "/text"] {
            start = uptime
            XCTAssertTrue(failure { try Web.open(address(path), connectTime: 300, answerTime: 200) } is SocketTimeoutException)
            XCTAssertTrue((450...2500).contains(uptime - start), "\(uptime - start) ms")
        }
    }

    func testCancellingEndsEveryWait() throws {
        try start(Self.sendHalf)
        for path in ["/silent", "/half", "/untyped", "/text"] {
            let operation = Operation()
            startThread("Test") {
                Thread.sleep(forTimeInterval: 0.2)
                operation.cancel()
            }
            let start = uptime
            assertThrows(CancellationException.self) { try Web.bytes(address(path), operation: operation) }
            XCTAssertLessThan(uptime - start, 1500)
        }
        let answer = try Web.open(address("/half"))
        startThread("Test") {
            Thread.sleep(forTimeInterval: 0.2)
            answer.close()
        }
        XCTAssertEqual(try answer.stream().readExactly(3).count, 3)
        XCTAssertTrue(failure { try answer.stream().read() } is SocketException)
    }

    func testReportsServersThatDoNotAnswer() throws {
        let closed = try TcpServer(port: 0, address: IPv4("127.0.0.1")!)
        closed.close()
        XCTAssertTrue(failure { try Web.open("http://127.0.0.1:\(closed.port)/") } is ConnectException)
        XCTAssertTrue(failure { try Web.open("http://no-such-name.invalid/") } is ServerException)
        try start { request, socket in try socket.output.write(request.path == "/ftp" ? "220 Ready.\r\n" : "This is no web server.\r\n\r\n") }
        XCTAssertEqual(failure { try Web.text(address()) }.message, "Not an HTTP answer.")
        _ = failure { try Web.text(address("/ftp")) }
    }

    func testReadsAnAnswerWithoutHeaders() throws {
        try start { _, socket in try socket.output.write("HTTP/1.0 200 OK\r\n\r\nhello") }
        XCTAssertEqual(try Web.text(address()), "hello")
        XCTAssertEqual(try Web.open(address()).length, -1)
    }

    func testAPausedTransferNeedsLittleMemory() throws {
        let block = noise(1 << 20)
        let sent = Atomic(0)
        try start { _, socket in
            try socket.output.write("HTTP/1.1 200 OK\r\nContent-Length: \(100 << 20)\r\n\r\n")
            for _ in 0..<100 {
                try socket.output.write(block)
                sent.add(block.count)
            }
        }
        let answer = try Web.open(address())
        // Nobody reads. The server can only send what fits into the memory of the app and of the connection.
        var before = -1
        while sent.value != before {
            before = sent.value
            Thread.sleep(forTimeInterval: 0.3)
        }
        print("Sent without a reader: \(sent.value >> 20) MB")
        XCTAssertLessThan(sent.value, 32 << 20)
        var buffer = bytes(1 << 20)
        for _ in 0..<100 {
            try answer.stream().readFully(&buffer)
            if buffer != block { return XCTFail("The data is wrong.") }
        }
        XCTAssertEqual(try answer.stream().read(), -1)
        XCTAssertEqual(sent.value, 100 << 20)
    }

    /// A reader can take a break, for example while a console installs a package. Only the time counts in which it waits for the server.
    func testABreakOfTheReaderIsNoError() throws {
        let block = noise(1 << 20)
        try start { _, socket in
            try socket.output.write("HTTP/1.1 200 OK\r\nContent-Length: \(24 << 20)\r\n\r\n")
            for _ in 0..<24 { try socket.output.write(block) }
        }
        let answer = try Web.open(address(), connectTime: 500, answerTime: 500)
        var buffer = bytes(1 << 20)
        for i in 0..<24 {
            if i == 0 || i == 10 { Thread.sleep(forTimeInterval: 1.5) }
            try answer.stream().readFully(&buffer)
            if buffer != block { return XCTFail("The data is wrong.") }
        }
        XCTAssertEqual(try answer.stream().read(), -1)
    }

    /// The system has 64 threads for work of this kind. Answers that wait for their readers may not take them away from other requests.
    func testFullAnswersDoNotBlockOtherRequests() throws {
        try start { request, socket in
            if request.path != "/large" { return try Self.send(socket, 200, "small".utf8Bytes) }
            try socket.output.write("HTTP/1.1 200 OK\r\nContent-Length: \(8 << 20)\r\n\r\n")
            for _ in 0..<8 { try socket.output.write(bytes(1 << 20)) }
        }
        let answers = try (0..<70).map { _ in try Web.open(address("/large")) }
        for _ in 0..<3 {
            Thread.sleep(forTimeInterval: 0.3)
            XCTAssertEqual(try Web.text(address("/small")), "small")
        }
        for answer in answers { XCTAssertEqual(try answer.stream().readAll().count, 8 << 20) }
    }

    func testUsesAConnectionAgain() throws {
        server = try TestTcpServer { socket in
            let input = BufferedInput(socket.input)
            while try TestRequest.read(input) != nil { try socket.output.write("HTTP/1.1 200 OK\r\nContent-Type: text/plain\r\nContent-Length: 2\r\n\r\nok") }
        }
        for _ in 0..<5 { XCTAssertEqual(try Web.text(address()), "ok") }
        XCTAssertEqual(server.connections.value, 1)
    }

    func testManyRequestsAtTheSameTime() throws {
        try start { request, socket in try Self.send(socket, 200, request.path.utf8Bytes) }
        let paths = (0..<100).map { "/\($0)" }
        XCTAssertEqual(try paths.mapParallel(Operation()) { try Web.text(address($0)) }, paths)
        // Answers that nobody has read yet do not block others.
        let open = try (0..<30).map { try Web.open(address("/\($0)")) }
        XCTAssertEqual(try Web.text(address("/x")), "/x")
        XCTAssertEqual(try open.map { try $0.stream().readAll().text() }, (0..<30).map { "/\($0)" })
    }

    func testAnAnswerWithoutAnOwnerEndsItsTransfer() throws {
        let isGone = CountDown()
        try start { _, socket in
            defer { isGone.countDown() }
            try socket.output.write("HTTP/1.1 200 OK\r\nContent-Length: \(1 << 30)\r\n\r\n")
            while true { try socket.output.write(bytes(1 << 16)) }
        }
        _ = try Web.open(address()).status
        XCTAssertTrue(isGone.wait(milliseconds: 5000))
    }

    // MARK: Files that are read in parts

    private func startFile(_ data: [UInt8], tag: @escaping () -> String = { "\"1\"" }, cutAfter: Int? = nil) throws {
        try start { request, socket in
            guard request.path != "/none" else { return try Self.send(socket, 404) }
            let mark = request.headers["if-range"]
            guard request.path != "/whole", let range = request.headers["range"]?.removePrefix("bytes=").components(separatedBy: "-"), mark == nil || mark == tag() else { return try Self.send(socket, 200, data) }
            let start = Int(range[0])!
            let part = Array(data[start...(Int(range[1]) ?? data.count - 1)])
            try socket.output.write("HTTP/1.1 206 Part\r\nContent-Length: \(part.count)\r\nContent-Range: bytes \(start)-\(start + part.count - 1)/\(data.count)\r\nETag: \(tag())\r\nConnection: close\r\n\r\n")
            try socket.output.write(part, 0, min(part.count, cutAfter ?? part.count))
        }
    }

    func testReadsAFileInParts() throws {
        let data = noise(3_000_000)
        try startFile(data)
        let source = try HttpSource.open(" " + address("/a%20b/game%2B1.pkg?x=/y") + " ")
        defer { source.close() }
        XCTAssertEqual(source.size, data.count)
        XCTAssertEqual(source.name, "game+1.pkg")
        requests.value = []
        // Reading on uses the same connection.
        XCTAssertEqual(try source.readAll(), data)
        XCTAssertEqual(requests.value.count, 1)
        XCTAssertEqual(requests.value[0].headers["if-range"], "\"1\"")
        XCTAssertEqual(try source.readAt(1_000_000, 100), Array(data[1_000_000..<1_000_100]))
        XCTAssertEqual(try source.readAt(1_000_100, 100), Array(data[1_000_100..<1_000_200]))
        XCTAssertEqual(requests.value.count, 2)
        var one = bytes(1)
        XCTAssertEqual(try source.read(data.count, &one), -1)
        let places = (0..<40).map { $0 * 70_000 }
        XCTAssertEqual(try places.mapParallel(Operation(), threads: 8) { try source.readAt($0, 1000) }, places.map { Array(data[$0..<$0 + 1000]) })
        source.close()
        _ = failure { try source.readAt(0, 1) }
    }

    func testReadsAFileOverConnectionsThatBreak() throws {
        let data = noise(500_000)
        try startFile(data, cutAfter: 200_000)
        XCTAssertEqual(try use(HttpSource.open(address("/a"))) { try $0.readAll() }, data)
    }

    func testClosingAFileEndsAReadThatWaits() throws {
        try start { request, socket in
            if request.headers["range"] == "bytes=0-0" { return try Self.send(socket, 206, [1], ["Content-Range: bytes 0-0/1000"]) }
            Thread.sleep(forTimeInterval: 5)
        }
        let source = try HttpSource.open(address("/a"))
        startThread("Test") {
            Thread.sleep(forTimeInterval: 0.2)
            source.close()
        }
        let start = uptime
        XCTAssertEqual(failure { try source.readAt(0, 10) }.message, "The file is closed.")
        XCTAssertLessThan(uptime - start, 1500)
    }

    func testExplainsWhyAFileCannotBeReadInParts() throws {
        let tag = Atomic("\"1\"")
        try startFile(noise(1000), tag: { tag.value })
        XCTAssertEqual(userMessage { try HttpSource.open("no address") }, "The address has to start with http:// or https://.")
        XCTAssertEqual(userMessage { try HttpSource.open(address("/none")) }, "Nothing found at \(address("/none")).")
        XCTAssertEqual(userMessage { try HttpSource.open(address("/whole")) }, "The server cannot send a part of a file. Download the package first.")
        let source = try HttpSource.open(address("/a"))
        defer { source.close() }
        tag.value = "\"2\""
        XCTAssertEqual(userMessage { try source.readAt(0, 10) }, "The file on the server has changed. Start again.")
        for (address, name) in ["https://example.invalid/a/b%20c.pkg?d=e/f#g": "b c.pkg", "https://example.invalid/a/": "", "https://example.invalid": "", "": "", "https://example.invalid/a+b.pkg": "a+b.pkg"] {
            XCTAssertEqual(HttpSource.nameOf(address), name)
        }
    }
}
