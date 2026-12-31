import Foundation

/// Receives the log of a console over TCP: port 9081 (etaHEN) or 3232 (klogsrv).
enum KernelLogReader {
    static let etahenPort = 9081
    static let klogsrvPort = 3232
    private static let flushTime = 400

    /// Reads until the console closes the connection or the operation is cancelled.
    /// - Parameters:
    ///   - onConnected: Called once when the connection is open.
    ///   - onLines: Called with all lines of a block.
    static func read(_ host: String, _ port: Int, _ operation: Operation, onConnected: () -> Void = {}, _ onLines: ([String]) -> Void) throws {
        let socket: TcpSocket
        do {
            socket = try operation.connect(host.trim(), port)
        } catch let error as IOException {
            throw UserException(t("No connection to {0}:{1}. Turn on the kernel log in etaHEN (port 9081) or send the klogsrv payload (port 3232).", host, port), cause: error)
        }
        let splitter = LineSplitter()
        try operation.guarded(socket) { socket in
            defer { if splitter.hasRest { onLines([splitter.takeRest()]) } }
            do {
                // A console that is switched off sends nothing any more. The system notices it with these packets.
                socket.setKeepAlive()
                onConnected()
                var buffer = bytes(1 << 16)
                while true {
                    // An unfinished line is shown when nothing more arrives for a moment.
                    socket.timeout = splitter.hasRest ? flushTime : 0
                    do {
                        let read = try buffer.withUnsafeMutableBytes { try socket.read($0.baseAddress!, $0.count) }
                        if read < 0 { return }
                        let lines = splitter.add(buffer, read)
                        if !lines.isEmpty { onLines(lines) }
                    } catch is SocketTimeoutException where splitter.hasRest {
                        onLines([splitter.takeRest()])
                    }
                }
            } catch let error as IOException {
                try operation.throwIfCancelled()
                throw UserException(t("The console ended the connection."), cause: error)
            }
        }
    }

    /// Removes the priority number at the start of a line, for example "<118>".
    static func withoutPriority(_ line: String) -> String {
        let signs = line.utf8
        guard signs.first == UInt8(ascii: "<") else { return line }
        let digits = signs.dropFirst().prefix { (48...57).contains($0) }
        guard (1...3).contains(digits.count), digits.endIndex != signs.endIndex, signs[digits.endIndex] == UInt8(ascii: ">") else { return line }
        return String(Substring(signs[signs.index(after: digits.endIndex)...]))
    }
}
