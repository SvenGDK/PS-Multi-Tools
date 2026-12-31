import Foundation
@testable import Core

/// A small web server for tests. The script answers each request and decides itself when the connection breaks.
final class FileServer: Closeable, @unchecked Sendable {
    private let server: TcpServer
    private let front: EncryptedFront?
    private let all = Atomic<[Request]>([])

    init(_ certificate: TestCertificate? = nil, answer: @escaping (Request) throws -> Void) throws {
        server = try TcpServer(port: 0, address: IPv4("127.0.0.1")!)
        front = try certificate.map { [server] in try EncryptedFront($0, to: server.port) }
        startThread("File server") { [server, all] in
            while let client = try? server.accept() {
                startThread("File connection") {
                    quietly { try Self.serve(client, all, answer) }
                    client.close()
                }
            }
        }
    }

    deinit { close() }

    /// All requests in the order in which they came in.
    var requests: [Request] {
        get { all.value }
        set { all.value = newValue }
    }

    func address(_ path: String, _ host: String = "localhost") -> String { front.map { "https://\(host):\($0.port)\(path)" } ?? "http://\(host):\(server.port)\(path)" }

    func close() {
        front?.close()
        server.close()
    }

    private static func serve(_ client: TcpSocket, _ all: Atomic<[Request]>, _ answer: (Request) throws -> Void) throws {
        let input = BufferedInput(client.input)
        func readLine() throws -> String {
            var line: [UInt8] = []
            while case let value = try input.read(), value >= 0 && value != 10 { line.append(UInt8(value)) }
            while line.last == 13 { line.removeLast() }
            return line.text()
        }
        let first = try readLine().components(separatedBy: " ")
        if first.count < 3 { return }
        var headers: [String: String] = [:]
        while case let line = try readLine(), !line.isEmpty { headers[line.substringBefore(":").lowercased()] = line.substringAfter(":").trim() }
        let request = Request(method: first[0], path: first[1], headers: headers, socket: client)
        all.run { $0.append(request) }
        try answer(request)
    }

    struct Request: @unchecked Sendable {
        let method: String
        let path: String
        let headers: [String: String]
        fileprivate let socket: TcpSocket

        fileprivate init(method: String, path: String, headers: [String: String], socket: TcpSocket) {
            self.method = method
            self.path = path
            self.headers = headers
            self.socket = socket
        }

        var output: ByteOutput { socket.output }

        /// First byte that the client wants, nil when it wants the whole file.
        var from: Int? { headers["range"].flatMap { Int($0.removePrefix("bytes=").substringBefore("-")) } }

        func head(_ status: Int, _ headers: KeyValuePairs<String, Any?> = [:]) throws {
            let lines = headers.compactMap { name, value in value.map { "\(name): \($0)\r\n" } }.joined()
            try output.write("HTTP/1.1 \(status) Test\r\nContent-Type: application/octet-stream\r\n\(lines)Connection: close\r\n\r\n")
        }

        /// Sends a file as usual servers do.
        /// - Parameter cutAfter: Ends the connection after so many bytes.
        func file(_ data: [UInt8], tag: String? = "\"1\"", cutAfter: Int? = nil, headers: KeyValuePairs<String, Any?> = [:]) throws {
            let start = from ?? 0
            let isRange = from != nil && (self.headers["if-range"] == nil || self.headers["if-range"] == tag)
            if isRange && start >= data.count { return try head(416, ["Content-Range": "bytes */\(data.count)"]) }
            let end = isRange ? Int(self.headers["range"]!.substringAfter("-")).map { $0 + 1 } ?? data.count : data.count
            let part = Array(data[(isRange ? start : 0)..<end])
            let own: [(String, Any?)] = [("Content-Length", part.count), ("ETag", tag), ("Content-Range", isRange ? "bytes \(start)-\(end - 1)/\(data.count)" : nil)]
            let lines = (own + headers.map { ($0.key, $0.value) }).compactMap { name, value in value.map { "\(name): \($0)\r\n" } }.joined()
            try output.write("HTTP/1.1 \(isRange ? 206 : 200) Test\r\n\(lines)Connection: close\r\n\r\n")
            try output.write(part, 0, min(part.count, cutAfter ?? part.count))
        }
    }
}
