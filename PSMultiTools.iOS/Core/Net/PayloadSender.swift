import Foundation

/// Sends files to a TCP service on a console, such as an ELF loader. One connection per file, no header, the end of the connection is the end of the file.
enum PayloadSender {
    private static let blockSize = 1 << 16
    private static let largestAnswer = 1 << 20

    /// Sends a file with progress and returns what the service answers within the wait time, "" when nothing. The wait ends early when the service closes the connection.
    /// - Parameters:
    ///   - wait: Time for the answer in milliseconds.
    ///   - header: Bytes that a service expects in front of the file.
    ///   - onText: Called with every piece of text that arrives while the function waits.
    @discardableResult
    static func send(
        _ host: String, _ port: Int, _ name: String, _ source: RandomSource, _ operation: Operation, wait: Int = 2000, header: [UInt8] = [],
        onText: (String) -> Void = { _ in }
    ) throws -> String {
        if source.size == 0 { throw UserException(t("{0} is empty.", name)) }
        try operation.begin(t("Connecting to {0}:{1}", host.trim(), port))
        let socket: TcpSocket
        do {
            socket = try operation.connect(host, port)
        } catch let error as IOException {
            try operation.throwIfCancelled()
            throw UserException(t("No connection to {0}:{1}. Check the address and that the service on the console is running.", host.trim(), port), cause: error)
        }
        return try operation.guarded(socket) { socket in
            let total = source.size
            var sent = 0
            do {
                try socket.write(header)
                try operation.report(0, total, text: t("Sending {0}", name))
                var buffer = bytes(blockSize)
                while sent < total {
                    let read = try source.read(sent, &buffer)
                    if read <= 0 { break }
                    try socket.output.write(buffer, 0, read)
                    sent += read
                    try operation.report(sent, total)
                }
                // The service sees the end of the file, but can still answer.
                try socket.finishWriting()
            } catch let error as IOException {
                try operation.throwIfCancelled()
                let answer = try read(socket, 300, operation) { _ in }
                let reason = t("{0}:{1} ended the connection after {2} of {3}.", host.trim(), port, ByteSize.format(sent), ByteSize.format(total))
                throw UserException(Texts.sentences(reason, answer.isEmpty ? nil : t("Answer: {0}", answer)), cause: error)
            }
            if wait <= 0 { return "" }
            try operation.begin(t("Waiting for an answer"))
            return try read(socket, wait, operation, onText)
        }
    }

    private static func read(_ socket: TcpSocket, _ wait: Int, _ operation: Operation, _ onText: (String) -> Void) throws -> String {
        var answer: [UInt8] = []
        var buffer = bytes(blockSize)
        let end = uptime + wait
        do {
            while answer.count < largestAnswer {
                let left = end - uptime
                if left <= 0 { break }
                socket.timeout = left
                let read = try socket.input.read(&buffer)
                if read < 0 { break }
                answer += buffer[0..<read]
                onText(textOf(buffer[0..<read]))
            }
        } catch is IOException {
            // The end of the wait time, or the service has closed the connection without a goodbye.
            try operation.throwIfCancelled()
        }
        return textOf(answer[...]).trim()
    }

    private static func textOf(_ data: ArraySlice<UInt8>) -> String { String(decoding: data.filter { $0 != 0 }, as: UTF8.self) }
}
