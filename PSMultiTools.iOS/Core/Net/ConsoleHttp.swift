import Foundation

/// Answer of a web service. The names of the headers are in lower case.
final class HttpAnswer {
    let status: Int
    let headers: [String: String]
    let body: [UInt8]

    init(status: Int, headers: [String: String], body: [UInt8]) {
        self.status = status
        self.headers = headers
        self.body = body
    }

    var text: String { body.text() }

    var isSuccess: Bool { (200...299).contains(status) }

    @discardableResult
    func requireSuccess() throws -> HttpAnswer {
        if !isSuccess { throw HttpStatusException(status) }
        return self
    }
}

/// A small HTTP client for services on consoles. Every request has its own connection and is sent exactly once: some of these services install
/// or delete something, and their small servers do not know connections that stay open.
enum ConsoleHttp {
    static func get(_ host: String, _ port: Int, _ path: String, _ operation: Operation, connectTime: Int = 4000, answerTime: Int = 30_000) throws -> HttpAnswer {
        try send(host, port, "GET", path, operation, connectTime: connectTime, answerTime: answerTime)
    }

    static func postJson(_ host: String, _ port: Int, _ path: String, _ json: String, _ operation: Operation, answerTime: Int = 30_000) throws -> HttpAnswer {
        try send(host, port, "POST", path, operation, body: json.utf8Bytes, contentType: "application/json", answerTime: answerTime)
    }

    /// Sends a request and reads the answer completely. Error codes of the server are no exception here.
    /// - Parameters:
    ///   - path: Path with query, already encoded.
    ///   - maxSize: Larger answers are cut off.
    static func send(
        _ host: String, _ port: Int, _ method: String, _ path: String, _ operation: Operation, body: [UInt8]? = nil, contentType: String? = nil,
        headers: [String: String] = [:], connectTime: Int = 4000, answerTime: Int = 30_000, maxSize: Int = 32 << 20
    ) throws -> HttpAnswer {
        try checkPath(path)
        return try operation.guarded(operation.connect(host, port, timeout: connectTime)) { socket in
            socket.timeout = answerTime
            var head = "\(method) \(path) HTTP/1.1\r\nHost: \(hostName(host)):\(port)\r\nUser-Agent: PSMultiTools\r\nAccept: */*\r\nConnection: close\r\n"
            for (name, value) in headers.sorted(by: { $0.key < $1.key }) { head += "\(name): \(value)\r\n" }
            if let contentType { head += "Content-Type: \(contentType)\r\n" }
            if let body { head += "Content-Length: \(body.count)\r\n" }
            // One block, because some servers read the request only once.
            try socket.write((head + "\r\n").utf8Bytes + (body ?? []))
            return try read(BufferedInput(socket.input), method, maxSize)
        }
    }

    /// A blank or line break in a path would end the first line of the request.
    static func checkPath(_ path: String) throws {
        if path.utf8.contains(where: { $0 <= 32 }) { throw IOException("The path has to be encoded: \(path)") }
    }

    /// The host as it stands in a request.
    static func hostName(_ host: String) -> String {
        let name = host.trim()
        return name.contains(":") ? "[\(name)]" : name
    }

    private static func read(_ input: ByteInput, _ method: String, _ maxSize: Int) throws -> HttpAnswer {
        let head = try HttpHead.read(input)
        var body: [UInt8] = []
        if method != "HEAD" && head.status != 204 && head.status != 304 {
            if head.isChunked { try readChunks(input, &body, maxSize) } else { try readBody(input, &body, head.length, maxSize) }
        }
        return HttpAnswer(status: head.status, headers: head.headers, body: body)
    }

    private static func readBody(_ input: ByteInput, _ body: inout [UInt8], _ length: Int?, _ maxSize: Int) throws {
        var buffer = bytes(1 << 16)
        while body.count < maxSize && (length == nil || body.count < length!) {
            let read: Int
            do {
                read = try input.read(&buffer, offset: 0, count: length.map { min(buffer.count, $0 - body.count) } ?? buffer.count)
            } catch let error as IOException {
                // Without a length the end of the connection is the end of the answer, and some servers end it the hard way.
                if length == nil && !body.isEmpty && !(error is SocketTimeoutException) { return }
                throw error
            }
            if read < 0 {
                if length != nil { throw EOFException() }
                return
            }
            body.append(contentsOf: buffer[0..<read])
        }
    }

    private static func readChunks(_ input: ByteInput, _ body: inout [UInt8], _ maxSize: Int) throws {
        while body.count < maxSize {
            guard let size = Int(try HttpHead.readLine(input).substringBefore(";").trim(), radix: 16), size >= 0 else { throw IOException("Wrong size of a part.") }
            if size == 0 { return }
            try readBody(input, &body, body.count + min(size, maxSize), maxSize)
            if body.count < maxSize { _ = try HttpHead.readLine(input) }
        }
    }

    private static let digits = Array("0123456789ABCDEF".utf8)

    /// Encodes a value for a query or path. A space becomes %20, because not every small server knows the plus sign.
    static func encode(_ value: String) -> String {
        var result: [UInt8] = []
        for sign in value.utf8 {
            switch sign {
            case 48...57, 65...90, 97...122, 45, 46, 95, 126: result.append(sign)
            default: result += [37, digits[Int(sign >> 4)], digits[Int(sign & 15)]]
            }
        }
        return result.text()
    }

    /// Encodes a path and keeps its slashes.
    static func encodePath(_ path: String) -> String {
        path.utf8.split(separator: 47, omittingEmptySubsequences: false).map { encode(String(Substring($0))) }.joined(separator: "/")
    }
}
