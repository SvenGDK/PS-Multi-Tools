import Foundation
@testable import Core

/// A server for tests that hands every connection to a function. The connection is closed when the function ends.
final class TestTcpServer: Closeable, @unchecked Sendable {
    private let listener: TcpServer
    private let open = Atomic<[TcpSocket]>([])

    /// Number of connections so far.
    let connections = Atomic(0)

    /// Everything that ``receiver(port:)`` has read, one entry per connection.
    let received = Atomic<[[UInt8]]>([])

    init(port: Int = 0, serve: @escaping (TcpSocket) throws -> Void) throws {
        listener = try TcpServer(port: port, address: IPv4("127.0.0.1")!)
        startThread("Test server") { [listener, open, connections] in
            while let client = try? listener.accept() {
                connections.add(1)
                open.run { $0.append(client) }
                startThread("Test connection") {
                    quietly { try serve(client) }
                    client.close()
                }
            }
        }
    }

    deinit { close() }

    var port: Int { listener.port }

    /// Waits until `count` connections were read to their end.
    func awaitReceived(_ count: Int) -> [[UInt8]] {
        let end = uptime + 5000
        while received.value.count < count && uptime < end { Thread.sleep(forTimeInterval: 0.005) }
        return received.value
    }

    func close() {
        listener.close()
        open.value.forEach { $0.close() }
    }

    /// Takes everything that a client sends, as the payload servers of the consoles do.
    static func receiver(port: Int = 0) throws -> TestTcpServer {
        weak var server: TestTcpServer?
        let result = try TestTcpServer(port: port) { socket in
            let data = try socket.input.readAll()
            server?.received.run { $0.append(data) }
        }
        server = result
        return result
    }
}
