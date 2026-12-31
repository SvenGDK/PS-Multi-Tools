import Foundation

/// No connection was made, so the request did not reach the service.
final class NotConnectedException: IOException, @unchecked Sendable {
    init(cause: IOException) { super.init(cause.message, cause: cause) }
}

/// The head of an answer. The names of the headers are in lower case.
struct HttpHead {
    private static let longestLine = 64 << 10
    private static let mostLines = 200

    let status: Int
    let headers: [String: String]

    var isChunked: Bool { headers["transfer-encoding"]?.containsIgnoreCase("chunked") == true }

    /// Size of the content, nil when the service does not tell it.
    var length: Int? { headers["content-length"].flatMap(Self.sizeOf) }

    /// Reads the size of a content. Nil for a value that no file can have, so nobody has to fear an overflow.
    static func sizeOf(_ text: String) -> Int? { Int(text.trim()).flatMap { (0..<1 << 60).contains($0) ? $0 : nil } }

    /// Reads the head of an answer and leaves out the ones that only announce another answer.
    static func read(_ input: ByteInput) throws -> HttpHead {
        while true {
            let first = try readLine(input)
            let parts = first.split(separator: " ", omittingEmptySubsequences: false)
            guard first.hasPrefix("HTTP/"), parts.count > 1, let status = Int(parts[1]) else { throw IOException("Not an HTTP answer: \(first.prefix(80))") }
            var headers: [String: String] = [:]
            var lines = 0
            while true {
                let line = try readLine(input)
                if line.isEmpty { break }
                lines += 1
                if lines > mostLines { throw IOException("The header is too long.") }
                guard let colon = line.firstIndex(of: ":"), colon > line.startIndex else { continue }
                headers[line[..<colon].lowercased().trim()] = String(line[line.index(after: colon)...]).trim()
            }
            if !(100...199).contains(status) { return HttpHead(status: status, headers: headers) }
        }
    }

    /// A line without its end. The end of the data also ends a line that has begun.
    static func readLine(_ input: ByteInput) throws -> String {
        var line: [UInt8] = []
        while true {
            let value = try input.read()
            if value < 0 {
                if line.isEmpty { throw EOFException() }
                break
            }
            if value == 10 { break }
            line.append(UInt8(value))
            if line.count > longestLine { throw IOException("The header is too long.") }
        }
        while line.last == 13 { line.removeLast() }
        return line.text(encoding: .isoLatin1)
    }
}

/// The content of an answer with a known length.
private final class LimitedInput: ByteInput {
    private let input: ByteInput
    private var left: Int

    init(_ input: ByteInput, _ left: Int) {
        self.input = input
        self.left = left
    }

    override func read(_ buffer: UnsafeMutableRawPointer, _ count: Int) throws -> Int {
        if count == 0 { return 0 }
        if left == 0 { return -1 }
        let read = try input.read(buffer, min(count, left))
        if read < 0 { throw EOFException() }
        left -= read
        return read
    }
}

/// An answer in parts, each with its size in front.
private final class ChunkedInput: ByteInput {
    private let input: ByteInput
    private var left = 0
    private var isFirst = true
    private var isDone = false

    init(_ input: ByteInput) { self.input = input }

    override func read(_ buffer: UnsafeMutableRawPointer, _ count: Int) throws -> Int {
        if count == 0 { return 0 }
        if left == 0 && !isDone {
            if !isFirst { _ = try HttpHead.readLine(input) }
            isFirst = false
            guard let size = Int(try HttpHead.readLine(input).substringBefore(";").trim(), radix: 16), size >= 0 else { throw IOException("Wrong size of a part.") }
            left = size
            isDone = size == 0
        }
        if isDone { return -1 }
        let read = try input.read(buffer, min(count, left))
        if read < 0 { throw EOFException() }
        left -= read
        return read
    }
}

/// The answer of a service on a console whose content is read piece by piece. For files that are too large for the memory.
/// It belongs into ``Operation/guarded(_:_:)``, so cancelling ends a read that waits for data. The names of the headers are in lower case.
final class HttpStream: Closeable {
    private let socket: TcpSocket
    private let head: HttpHead
    /// Size of the content, -1 when the service does not tell it.
    let length: Int
    /// The content from its start to its end. It fails when the connection ends too early.
    let content: ByteInput

    private init(_ socket: TcpSocket, _ input: ByteInput, _ head: HttpHead) {
        self.socket = socket
        self.head = head
        length = head.isChunked ? -1 : head.length ?? -1
        content = head.isChunked ? ChunkedInput(input) : length >= 0 ? LimitedInput(input, length) : input
    }

    var status: Int { head.status }

    var headers: [String: String] { head.headers }

    var isSuccess: Bool { (200...299).contains(status) }

    /// The whole content of a small answer, nil when it is larger than `maxSize`.
    func readAll(_ maxSize: Int) throws -> [UInt8]? {
        if length > maxSize { return nil }
        var data: [UInt8] = []
        data.reserveCapacity(max(length, 0))
        var buffer = bytes(1 << 16)
        while true {
            let read: Int
            do {
                read = try content.read(&buffer)
            } catch let error as IOException {
                // Without a length the end of the connection is the end of the answer, and some servers end it the hard way.
                if length < 0 && !head.isChunked && !data.isEmpty && !(error is SocketTimeoutException) { return data }
                throw error
            }
            if read < 0 { return data }
            data.append(contentsOf: buffer[0..<read])
            if data.count > maxSize { return nil }
        }
    }

    func close() { socket.close() }

    /// Sends a GET request and reads the head of the answer. Error codes of the service are no exception here.
    /// Fails with a ``NotConnectedException`` when nobody answers at the address.
    /// - Parameters:
    ///   - path: Path with query, already encoded.
    ///   - answerTime: Longest pause between two pieces of the answer.
    static func open(_ host: String, _ port: Int, _ path: String, _ operation: Operation, connectTime: Int = 5000, answerTime: Int = 30_000) throws -> HttpStream {
        try ConsoleHttp.checkPath(path)
        let socket: TcpSocket
        do {
            socket = try operation.connect(host, port, timeout: connectTime)
        } catch let error as IOException {
            throw NotConnectedException(cause: error)
        }
        do {
            return try operation.watch(socket) { socket in
                socket.timeout = answerTime
                let address = port == 80 ? ConsoleHttp.hostName(host) : "\(ConsoleHttp.hostName(host)):\(port)"
                try socket.output.write("GET \(path) HTTP/1.1\r\nHost: \(address)\r\nUser-Agent: PSMultiTools\r\nAccept: */*\r\nConnection: close\r\n\r\n")
                let input = BufferedInput(socket.input)
                return HttpStream(socket, input, try HttpHead.read(input))
            }
        } catch {
            socket.close()
            throw error
        }
    }
}
