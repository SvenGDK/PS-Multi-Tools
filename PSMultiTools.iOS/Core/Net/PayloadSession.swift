import Foundation

/// Sends a payload to a console and passes on everything it prints until it closes the connection.
enum PayloadSession {
    private static let connectTime = 8000
    private static let blockSize = 1 << 16

    /// More text than this is only passed on line by line.
    private static let longestText = 4 << 20

    private static let reset = IOException.system(ECONNRESET).message

    /// - Parameters:
    ///   - name: Name of the payload for messages.
    ///   - onLine: Called for every complete line of the payload.
    /// - Returns: The complete text.
    @discardableResult
    static func run(_ host: String, _ port: Int, _ name: String, _ payload: RandomSource, _ operation: Operation, _ onLine: (String) throws -> Void) throws -> String {
        let total = payload.size
        if total == 0 { throw UserException(t("{0} is empty.", name)) }
        try operation.begin(t("Connecting to {0}", host))
        let socket: TcpSocket
        do {
            socket = try operation.connect(host, port, timeout: connectTime)
        } catch let error as IOException {
            throw UserException(t("No connection to {0}:{1}. Start the payload loader on the console first.", host, port), cause: error)
        }
        return try operation.guarded(socket) { socket in
            var buffer = bytes(blockSize)
            var sent = 0
            try operation.report(0, total, text: t("Sending {0}", name))
            while sent < total {
                let read = try payload.read(sent, &buffer)
                if read <= 0 { break }
                try socket.output.write(buffer, 0, read)
                sent += read
                try operation.report(sent, total)
            }
            try socket.finishWriting()
            try operation.begin(t("Waiting for the payload"))

            var all = ""
            let splitter = LineSplitter()
            func pass(_ line: String, _ end: String) throws {
                if all.utf8.count + line.utf8.count < longestText { all += line + end }
                try onLine(line)
            }
            while true {
                let read: Int
                do {
                    read = try socket.input.read(&buffer)
                } catch let error as SocketException {
                    // Some payloads end without closing the connection.
                    if operation.isCancelled || error.message != reset { throw error }
                    break
                }
                if read < 0 { break }
                for line in splitter.add(buffer, read) { try pass(line, "\n") }
            }
            if splitter.hasRest { try pass(splitter.takeRest(), "") }
            return all
        }
    }
}
