import Foundation

/// Values that the shell server shows after the connection.
struct ConsoleStatus: Hashable {
    let model: String
    let serial: String
    let software: String
    let socTemperature: String
    let cpuTemperature: String
    let cpuFrequency: String
}

/// Takes the commands of telnet and the carriage returns out of a text that arrives in pieces.
private struct TelnetText {
    private static let command: UInt8 = 0xFF
    private(set) var signs: [UInt8] = []
    /// Bytes of a command that is not complete yet.
    private var open: [UInt8] = []

    mutating func add(_ data: ArraySlice<UInt8>) {
        for sign in data {
            if open.isEmpty {
                if sign == Self.command { open = [sign] } else if sign != 13 && sign != 0 { signs.append(sign) }
            } else if open.count == 1 && (0xFB...0xFE).contains(sign) {
                // These commands have an option behind them.
                open.append(sign)
            } else {
                // The byte 0xFF itself is sent twice.
                if open.count == 1 && sign == Self.command { signs.append(sign) }
                open = []
            }
        }
    }

    /// The text in front of the prompt "/$ ", nil when it has not arrived yet.
    var beforePrompt: String? {
        let text = signs.last == 10 ? signs.dropLast() : signs[...]
        guard text.suffix(2).elementsEqual(Array("$ ".utf8)) else { return nil }
        return Array(text[..<(text.lastIndex(of: 10) ?? 0)]).text().trim()
    }
}

/// Connection to shsrv, a simple shell on the PS5 (telnet, port 2323). It is ready when its prompt "/$ " arrives.
final class ShellClient: Closeable {
    static let port = 2323
    /// The server starts a program for each connection, which can take several seconds.
    private static let greetingTime = 30_000
    private static let answerTime = 15_000
    private static let maxAnswer = 4 << 20
    private let socket: TcpSocket

    /// Text shown before the first prompt.
    private(set) var greeting = ""

    private init(_ socket: TcpSocket) { self.socket = socket }

    static func connect(_ host: String, _ operation: Operation, port: Int = ShellClient.port) throws -> ShellClient {
        let shell: ShellClient
        do {
            shell = ShellClient(try operation.connect(host.trim(), port))
        } catch let error as IOException {
            throw noConnection(host, port, error)
        }
        do {
            try operation.watch(shell) { $0.greeting = try $0.readToPrompt(greetingTime) }
            return shell
        } catch {
            shell.close()
            guard let error = error as? IOException else { throw error }
            throw noConnection(host, port, error)
        }
    }

    private static func noConnection(_ host: String, _ port: Int, _ error: IOException) -> UserException {
        UserException(t("No connection to {0}:{1}. Send the shsrv payload to the PS5 first.", host, port), cause: error)
    }

    /// Runs a command and returns its output without the echo and the prompt.
    func run(_ command: String, _ operation: Operation) throws -> String {
        try operation.watch(socket) { socket in
            do {
                try socket.write(Array((command + "\r\n").utf8))
                let answer = try readToPrompt(Self.answerTime)
                // Some versions repeat the command in the first line.
                return answer == command || answer.hasPrefix(command + "\n") ? answer.removePrefix(command).trim() : answer
            } catch let error as IOException {
                try operation.throwIfCancelled()
                throw UserException(t("The PS5 closed the connection to the shell."), cause: error)
            }
        }
    }

    func close() { socket.close() }

    private func readToPrompt(_ time: Int) throws -> String {
        var text = TelnetText()
        var buffer = bytes(4096)
        var total = 0
        let end = uptime + time
        while total < Self.maxAnswer {
            let left = end - uptime
            do {
                if left <= 0 { throw SocketTimeoutException() }
                socket.timeout = left
                let read = try buffer.withUnsafeMutableBytes { try socket.read($0.baseAddress!, $0.count) }
                if read < 0 { break }
                text.add(buffer[0..<read])
                total += read
            } catch is SocketTimeoutException {
                if total == 0 { throw UserException(t("The shell server on the PS5 did not answer in time.")) }
                break
            }
            if let answer = text.beforePrompt { return answer }
        }
        return text.signs.text().trim()
    }

    /// Reads the values of the greeting. Fails when none of them is there.
    static func parseStatus(_ greeting: String) throws -> ConsoleStatus {
        var values: [String: String] = [:]
        for line in greeting.lines() where line.contains(":") {
            let key = line.substringBefore(":").trim().lowercased()
            if !key.isEmpty && values[key] == nil { values[key] = line.substringAfter(":").trim() }
        }
        let found = ["model", "s/n", "s/w", "soc temp", "cpu temp", "cpu freq"].map { values[$0] ?? "" }
        if found.allSatisfy(\.isEmpty) { throw UserException(t("The shell server sent no console data. Its version may be too old.")) }
        return ConsoleStatus(model: found[0], serial: found[1], software: found[2], socTemperature: found[3], cpuTemperature: found[4], cpuFrequency: found[5])
    }
}
