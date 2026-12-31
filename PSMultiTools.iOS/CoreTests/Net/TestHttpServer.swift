import Foundation
@testable import Core

/// A request that a test server got. The names of the headers are in lower case.
struct TestRequest {
    let method: String
    let path: String
    let headers: [String: String]
    let body: [UInt8]

    var text: String { body.text() }

    /// Reads one line of a request without its end.
    static func readLine(_ input: ByteInput) throws -> String {
        var line: [UInt8] = []
        while case let value = try input.read(), value >= 0 && value != 10 { line.append(UInt8(value)) }
        while line.last == 13 { line.removeLast() }
        return line.text()
    }

    /// Nil when the connection ends before a request.
    static func read(_ input: ByteInput) throws -> TestRequest? {
        let first = try readLine(input).components(separatedBy: " ")
        if first.count < 2 { return nil }
        var headers: [String: String] = [:]
        while case let line = try readLine(input), !line.isEmpty { headers[line.substringBefore(":").lowercased()] = line.substringAfter(":").trim() }
        return TestRequest(method: first[0], path: first[1], headers: headers, body: try input.readExactly(headers["content-length"]?.toInt() ?? 0))
    }
}

/// The answer of a test server.
struct TestAnswer {
    var status = 200
    var body: [UInt8] = []
    var type = "application/json"
    var headers: [String: String] = [:]
    /// Ends the connection after so many bytes of the body.
    var cutAfter: Int?

    init(status: Int = 200, body: [UInt8] = [], type: String = "application/json", headers: [String: String] = [:], cutAfter: Int? = nil) {
        self.status = status
        self.body = body
        self.type = type
        self.headers = headers
        self.cutAfter = cutAfter
    }

    init(status: Int, text: String) { self.init(status: status, body: text.utf8Bytes) }

    init(_ status: Int, _ text: String = "") { self.init(status: status, body: text.utf8Bytes) }
}

/// A small HTTP server for tests. Every request gets its own connection.
final class TestHttpServer: Closeable, @unchecked Sendable {
    private let server: TestTcpServer
    private let all = Atomic<[TestRequest]>([])

    init(port: Int = 0, answer: @escaping (TestRequest) throws -> TestAnswer) throws {
        server = try TestTcpServer(port: port) { [all] socket in
            guard let request = try TestRequest.read(BufferedInput(socket.input)) else { return }
            all.run { $0.append(request) }
            let result = try answer(request)
            var head = "HTTP/1.1 \(result.status) Test\r\nContent-Type: \(result.type)\r\nContent-Length: \(result.body.count)\r\n"
            for (name, value) in result.headers { head += "\(name): \(value)\r\n" }
            try socket.output.write(head + "Connection: close\r\n\r\n")
            if request.method != "HEAD" { try socket.output.write(result.body, 0, result.cutAfter ?? result.body.count) }
        }
    }

    var port: Int { server.port }

    /// All requests in the order in which they came in.
    var requests: [TestRequest] {
        get { all.value }
        set { all.value = newValue }
    }

    func close() { server.close() }

    /// An answer for a file with support for ranges.
    static func file(_ request: TestRequest, _ data: [UInt8], tag: String = "\"1\"", cutAfter: Int? = nil) -> TestAnswer {
        guard let range = request.headers["range"]?.removePrefix("bytes=").components(separatedBy: "-") else {
            return TestAnswer(body: data, type: "application/octet-stream", headers: ["ETag": tag], cutAfter: cutAfter)
        }
        let start = Int(range[0])!
        let end = Int(range[1]) ?? data.count - 1
        return TestAnswer(status: 206, body: Array(data[start...end]), type: "application/octet-stream", headers: ["ETag": tag, "Content-Range": "bytes \(start)-\(end)/\(data.count)"], cutAfter: cutAfter)
    }
}
