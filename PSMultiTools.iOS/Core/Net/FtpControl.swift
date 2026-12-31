import Foundation

/// Answer of an FTP server: a number and its text.
struct FtpReply {
    let code: Int
    let text: String

    var isSuccess: Bool { (200...399).contains(code) }
}

/// The server refused a command.
final class FtpRefusal: IOException, @unchecked Sendable {
    let reply: FtpReply

    init(reply: FtpReply) {
        self.reply = reply
        super.init("\(reply.code) \(reply.text)")
    }

    /// 421, 425 and 426 are lost connections and no refusals.
    var isFinal: Bool { (400...599).contains(reply.code) && ![421, 425, 426].contains(reply.code) }

    var saysMissing: Bool { ["no such", "not found", "exist"].contains { reply.text.containsIgnoreCase($0) } }
}

/// The control connection of FTP: commands and answers as lines of text.
final class FtpControl: Closeable {
    /// Time limits for answers in milliseconds: simple commands, answers that need work on the console, data, and the answer after a broken transfer.
    static let commandTime = 20_000
    static let slowTime = 120_000
    static let dataTime = 30_000
    static let brokenTime = 1500

    private static let place = Pattern("[0-9]+,[0-9]+,[0-9]+,[0-9]+,([0-9]{1,3}),([0-9]{1,3})")

    let socket: TcpSocket
    private let input: ByteInput
    private(set) var hasMlsd = false

    init(socket: TcpSocket) {
        self.socket = socket
        input = BufferedInput(socket.input, size: 1 << 14)
    }

    func login(_ user: String, _ password: String) throws {
        var reply = try readReply(Self.commandTime)
        // 120 announces that the server needs some more time.
        while (100...199).contains(reply.code) { reply = try readReply(Self.slowTime) }
        if !reply.isSuccess { throw FtpRefusal(reply: reply) }
        reply = try execute("USER \(user)")
        if reply.code == 331 || reply.code == 332 { reply = try execute("PASS \(password)") }
        if !reply.isSuccess {
            throw UserException(t("The FTP server at {0}:{1} refused the user name or password.", socket.remote?.host, socket.remote?.port), cause: FtpRefusal(reply: reply))
        }
        reply = try execute("FEAT")
        let features = reply.isSuccess ? reply.text.uppercased() : ""
        hasMlsd = features.contains("MLSD") || features.contains("MLST")
        if features.contains("UTF8") { _ = try execute("OPTS UTF8 ON") }
        try command("TYPE I")
    }

    /// Sends a command and returns the answer, also when it is a refusal.
    func execute(_ command: String, timeout: Int = commandTime) throws -> FtpReply {
        try Self.checkText(command)
        try socket.write((command + "\r\n").utf8Bytes)
        return try readReply(timeout)
    }

    /// Sends a command and fails when the server refuses it.
    @discardableResult
    func command(_ command: String, timeout: Int = commandTime) throws -> FtpReply {
        let reply = try execute(command, timeout: timeout)
        if !reply.isSuccess { throw FtpRefusal(reply: reply) }
        return reply
    }

    /// Sends a command and tells whether the server has accepted it.
    @discardableResult
    func attempt(_ command: String) throws -> Bool {
        let reply = try execute(command)
        if reply.isSuccess { return true }
        let refusal = FtpRefusal(reply: reply)
        if !refusal.isFinal { throw refusal }
        return false
    }

    func readReply(_ timeout: Int) throws -> FtpReply {
        socket.timeout = timeout
        var line = try readLine()
        guard line.count >= 3, let code = line.text(0, 3).toInt(), (100...699).contains(code) else { throw IOException("Not an FTP answer: \(line.text().prefix(80))") }
        let number = Array(line.prefix(3))
        var lines = [Array(line.dropFirst(4))]
        if line.count > 3 && line[3] == 45 {
            while true {
                line = try readLine()
                if line == number || line.starts(with: number + [32]) {
                    lines.append(Array(line.dropFirst(4)))
                    break
                }
                lines.append(line.starts(with: number + [45]) ? Array(line.dropFirst(4)) : line)
            }
        }
        return FtpReply(code: code, text: lines.map { $0.text().trim() }.filter { !$0.isEmpty }.joined(separator: "\n"))
    }

    /// Opens a data connection. The address in the answer to PASV is ignored: it is wrong on consoles with LAN and WLAN.
    func openData(_ operation: Operation) throws -> TcpSocket {
        let reply = try command("PASV")
        let port = Self.place.find(reply.text).flatMap { match in Int(match[1]).flatMap { high in Int(match[2]).map { high * 256 + $0 } } }
        guard let port, HostNames.isValidPort(port), let console = socket.remote else { throw IOException("PASV: \(reply.text)") }
        let data = try TcpSocket(for: console.with(port: port))
        do {
            data.setBuffers(receive: 1 << 20, send: 1 << 20)
            data.setKeepAlive(idle: Connections.idleTime)
            try operation.watch(data) { try $0.connect(timeout: 8000) }
            return data
        } catch {
            data.close()
            throw error
        }
    }

    private func readLine() throws -> [UInt8] {
        var line: [UInt8] = []
        while true {
            let value = try input.read()
            if value < 0 { throw EOFException() }
            if value == 10 { return line }
            if value != 13 { line.append(UInt8(value)) }
            if line.count > 1 << 16 { throw IOException("The answer is too long.") }
        }
    }

    func close() { socket.close() }

    /// A line break in a file name would start a second command.
    static func checkText(_ text: String) throws {
        if text.utf8.contains(where: { $0 == 13 || $0 == 10 || $0 == 0 }) { throw UserException(t("Names with line breaks cannot be used on the console.")) }
    }
}
