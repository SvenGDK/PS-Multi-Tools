import Foundation
@testable import Core

/// A value that the test changes while the threads of a server read it.
@propertyWrapper
final class Locked<T>: @unchecked Sendable {
    private let value: Atomic<T>

    init(wrappedValue: T) { value = Atomic(wrappedValue) }

    var wrappedValue: T {
        get { value.value }
        set { value.value = newValue }
    }

    var projectedValue: Atomic<T> { value }
}

/// A small FTP server for tests. Its files are in memory, so names that the Mac does not allow work, too.
/// The switches stand for habits and faults of the servers on real consoles.
final class TestFtpServer: Closeable, @unchecked Sendable {
    /// A file, a folder or a link.
    final class Node: @unchecked Sendable {
        let isFolder: Bool
        let link: String?
        @Locked var modified = 1_767_268_800_000
        @Locked var mode: Int
        private let content: Atomic<[UInt8]>

        init(isFolder: Bool, content: [UInt8] = [], link: String? = nil) {
            self.isFolder = isFolder
            self.link = link
            self.content = Atomic(content)
            mode = isFolder ? 755 : 644
        }

        var size: Int { content.run { $0.count } }

        var data: [UInt8] { content.value }

        func append(_ bytes: [UInt8], _ count: Int) { content.run { $0 += bytes[0..<count] } }

        func write(_ target: TcpSocket, _ start: Int, _ count: Int) throws { try content.run { try target.output.write($0, start, count) } }
    }

    private final class Lost: IOException, @unchecked Sendable {}

    private static let block = 1 << 16

    private let listener: TcpServer
    private let sessions = Atomic<[ObjectIdentifier: Session]>([:])
    private let nodes = Atomic<[String: Node]>(["/": Node(isFolder: true)])

    /// All commands in the order they came in, without the password.
    @Locked var commands: [String] = []

    /// Number of control connections so far.
    let connections = Atomic(0)

    @Locked var user = "anonymous"
    @Locked var password = "anonymous"

    /// The answer to FEAT names MLSD, and the server knows it.
    @Locked var hasMlsd = true

    /// The answer to FEAT names MLSD, but the command is refused.
    @Locked var refusesMlsd = false

    /// The list of MLSD has permissions and owners.
    @Locked var hasRights = false

    @Locked var hasRest = true

    @Locked var hasAppend = true

    /// RNTO replaces an existing file.
    @Locked var replacesFiles = true

    /// Sends a second answer after a refused RNTO, as FTPS5 does.
    @Locked var answersTwice = false

    /// Links look like the folder or file behind them.
    @Locked var hidesLinks = false

    /// The next `drops` transfers of files lose the connection after this many bytes.
    @Locked var dropAfter = 0
    @Locked var drops = 0

    /// A lost connection is reset, so data on its way is lost, too.
    @Locked var resets = false

    /// Only the data connection breaks, the answer is 426.
    @Locked var dropsOnlyData = false

    /// Free bytes for uploads.
    @Locked var space = Int.max

    /// Wait time before every block of a transfer in milliseconds.
    @Locked var delay = 0

    /// Accepts connections, but does not say anything.
    @Locked var isSilent = false

    /// Paths that cannot be read, written or deleted.
    @Locked var refused: Set<String> = []

    /// Sizes that lists show for some files instead of the real ones.
    @Locked var listedSizes: [String: Int] = [:]

    /// Answers to commands that the server does not know, such as "MTRW".
    @Locked var answers: [String: String] = [:]

    /// Runs after a file or folder was deleted and before the answer.
    @Locked var onDeleted: () -> Void = {}

    /// Runs before every command, for example to change something in the middle of a job.
    @Locked var onCommand: (String) -> Void = { _ in }

    init(port: Int = 0) throws {
        listener = try TcpServer(port: port, address: IPv4("127.0.0.1")!)
        startThread("FTP server") { [weak self, listener] in
            while let client = try? listener.accept() {
                guard let self else { return client.close() }
                connections.add(1)
                let session = Session(self, client)
                startThread("FTP connection") {
                    quietly { try session.run() }
                    session.close()
                }
            }
        }
    }

    deinit { listener.close() }

    var port: Int { listener.port }

    var address: FtpAddress { FtpAddress(host: "127.0.0.1", port: port, user: user, password: password) }

    @discardableResult
    func folder(_ path: String) -> TestFtpServer {
        var current = ""
        for part in path.split(separator: "/") {
            current += "/" + part
            nodes.run { if $0[current] == nil { $0[current] = Node(isFolder: true) } }
        }
        return self
    }

    @discardableResult
    func put(_ path: String, _ data: [UInt8]) -> TestFtpServer {
        folder(path.substringBeforeLast("/"))
        nodes.run { $0[path] = Node(isFolder: false, content: data) }
        return self
    }

    @discardableResult
    func put(_ path: String, _ text: String) -> TestFtpServer { put(path, text.utf8Bytes) }

    /// Adds a link to a file or folder of the server.
    @discardableResult
    func link(_ path: String, _ target: String) -> TestFtpServer {
        folder(path.substringBeforeLast("/"))
        nodes.run { $0[path] = Node(isFolder: false, link: target) }
        return self
    }

    func node(_ path: String) -> Node? { nodes.run { $0[path] } }

    func data(_ path: String) -> [UInt8]? { node(path).flatMap { $0.isFolder ? nil : $0.data } }

    func text(_ path: String) -> String? { data(path)?.text() }

    func exists(_ path: String) -> Bool { node(path) != nil }

    /// All paths in the order of their names, without the root.
    var paths: [String] { nodes.value.keys.filter { $0 != "/" }.sorted { $0.utf8.lexicographicallyPrecedes($1.utf8) } }

    /// Renames something without a command, as if the answer of the server was lost.
    func move(_ from: String, _ to: String) { nodes.run { if let node = $0.removeValue(forKey: from) { $0[to] = node } } }

    /// Ends all connections, as a console does that is switched off.
    func disconnectAll() { sessions.value.values.forEach { $0.close() } }

    func close() {
        listener.close()
        disconnectAll()
    }

    /// False when a program of this computer uses one of the ports that ``ConsoleFtp/connectToAny(_:_:)`` tries. Tests must not talk to it.
    static func usualPortsAreFree() -> Bool { [2121, 1337].allSatisfy { (try? TcpServer(port: $0))?.close() != nil } }

    /// Follows links in all parts of a path.
    private func resolve(_ path: String, followsLast: Bool = true) -> String {
        var current = ""
        let parts = path.split(separator: "/")
        for (i, part) in parts.enumerated() {
            current += "/" + part
            if let target = node(current)?.link, followsLast || i < parts.count - 1 { current = target }
        }
        return current.isEmpty ? "/" : current
    }

    private func children(_ folder: String) -> [(name: String, node: Node)] {
        let prefix = folder == "/" ? "/" : folder + "/"
        return nodes.value.filter { $0.key.hasPrefix(prefix) && $0.key.count > prefix.count && !$0.key.dropFirst(prefix.count).contains("/") }
            .map { (String($0.key.dropFirst(prefix.count)), $0.value) }.sorted { $0.0 < $1.0 }
    }

    private final class Session: Closeable, @unchecked Sendable {
        private let server: TestFtpServer
        private let socket: TcpSocket
        private let input: ByteInput
        private let data = Atomic<TcpServer?>(nil)
        private var folder = "/"
        private var name = ""
        private var isLoggedIn = false
        private var restart = 0
        private var oldName: String?

        init(_ server: TestFtpServer, _ socket: TcpSocket) {
            self.server = server
            self.socket = socket
            input = BufferedInput(socket.input)
        }

        func run() throws {
            server.sessions.run { $0[ObjectIdentifier(self)] = self }
            if server.isSilent {
                while try input.read() >= 0 {}
                return
            }
            try reply("220-Test server\r\n220 Ready")
            while let line = try readLine() {
                let word = line.substringBefore(" ").uppercased()
                server.$commands.run { $0.append(word == "PASS" ? "PASS" : line) }
                server.onCommand(line)
                if try !handle(word, line.substringAfter(" ", "")) { return }
            }
        }

        func close() {
            server.sessions.run { $0[ObjectIdentifier(self)] = nil }
            data.value?.close()
            socket.close()
        }

        private func readLine() throws -> String? {
            var line: [UInt8] = []
            while true {
                let value = try input.read()
                if value < 0 { return nil }
                if value == 10 { break }
                line.append(UInt8(value))
            }
            while line.last == 13 { line.removeLast() }
            return line.text()
        }

        private func reply(_ text: String) throws { try socket.output.write(text + "\r\n") }

        private func pathOf(_ text: String) -> String { "/" + (text.hasPrefix("/") ? text : folder + "/" + text).split(separator: "/").filter { $0 != "." }.joined(separator: "/") }

        private func handle(_ command: String, _ value: String) throws -> Bool {
            switch command {
            case "USER":
                name = value
                try reply("331 Password please.")
            case "PASS":
                isLoggedIn = name == server.user && value == server.password
                try reply(isLoggedIn ? "230 Welcome." : "530 Wrong password.")
            case "QUIT":
                try reply("221 Bye.")
                return false
            default: if isLoggedIn { try execute(command, value) } else { try reply("530 Log in first.") }
            }
            return true
        }

        private func execute(_ command: String, _ value: String) throws {
            let offset = restart
            restart = 0
            let path = pathOf(value)
            switch command {
            case "FEAT":
                try reply("211-Features:\r\n UTF8\r\n SIZE\r\n" + (server.hasMlsd || server.refusesMlsd ? " MLSD\r\n" : "") + (server.hasRest ? " REST STREAM\r\n" : "") + "211 End")
            case "OPTS", "TYPE", "NOOP", "MODE", "STRU": try reply("200 OK")
            case "SYST": try reply("215 UNIX Type: L8")
            case "PWD": try reply("257 \"\(folder)\"")
            case "CWD":
                if server.node(server.resolve(path))?.isFolder == true {
                    folder = path
                    try reply("250 OK")
                } else {
                    try reply("550 No such file or directory")
                }
            case "PASV":
                data.value?.close()
                let listener = try TcpServer(port: 0, address: IPv4("127.0.0.1")!)
                data.value = listener
                // The address is wrong on purpose, clients have to take the one of the control connection.
                try reply("227 Entering Passive Mode (10,0,0,1,\(listener.port / 256),\(listener.port % 256)).")
            case "MLSD": if server.hasMlsd && !server.refusesMlsd { try sendList(mlsdLine) } else { try reply("502 Not implemented.") }
            case "LIST": try sendList(listLine)
            case "SIZE":
                let node = server.node(server.resolve(path))
                try reply(node == nil || node!.isFolder ? "550 No such file" : "213 \(node!.size)")
            case "REST":
                if server.hasRest {
                    restart = Int(value.trim())!
                    try reply("350 Restarting at \(restart).")
                } else {
                    try reply("502 Command not implemented.")
                }
            case "RETR": try send(path, offset)
            case "STOR": try receive(path, append: false)
            case "APPE": if server.hasAppend { try receive(path, append: true) } else { try reply("502 Command not implemented.") }
            case "DELE":
                let target = server.resolve(path, followsLast: false)
                guard let node = server.node(target) else { return try reply("550 No such file or directory") }
                if node.isFolder || server.refused.contains(path) { return try reply("550 Operation not permitted") }
                server.nodes.run { $0[target] = nil }
                server.onDeleted()
                try reply("250 Deleted.")
            case "MKD":
                let target = server.resolve(path)
                if server.exists(target) { return try reply("550 File exists") }
                if server.node(target.substringBeforeLast("/").nilIfEmpty ?? "/")?.isFolder != true { return try reply("550 No such file or directory") }
                server.nodes.run { $0[target] = Node(isFolder: true) }
                try reply("257 \"\(path)\" created.")
            case "RMD":
                let target = server.resolve(path)
                if server.node(target)?.isFolder != true { return try reply("550 No such file or directory") }
                if !server.children(target).isEmpty { return try reply("550 Directory not empty") }
                server.nodes.run { $0[target] = nil }
                server.onDeleted()
                try reply("250 Removed.")
            case "RNFR":
                let source = server.resolve(path, followsLast: false)
                if !server.exists(source) { return try reply("550 No such file or directory") }
                oldName = source
                try reply("350 Ready for RNTO.")
            case "RNTO": try rename(server.resolve(path, followsLast: false))
            case "SITE": try chmod(value)
            default: try reply(server.answers[command] ?? "502 Command not implemented.")
            }
        }

        private func chmod(_ value: String) throws {
            let parts = value.split(separator: " ", maxSplits: 2).map(String.init)
            if parts.first?.equalsIgnoreCase("CHMOD") != true { return try reply("504 Unknown command.") }
            guard parts.count == 3, let node = server.node(server.resolve(pathOf(parts[2]))) else { return try reply("550 No such file or directory") }
            node.mode = Int(parts[1])!
            try reply("200 Permissions changed.")
        }

        private func rename(_ target: String) throws {
            guard let source = oldName else { return try reply("503 RNFR first.") }
            oldName = nil
            if let existing = server.node(target), target != source, !server.replacesFiles || existing.isFolder {
                try reply("550 File exists")
                if server.answersTwice { try reply("226 Rename done.") }
                return
            }
            server.nodes.run { nodes in
                let moved = nodes.filter { $0.key == source || $0.key.hasPrefix(source + "/") }
                for (path, _) in moved { nodes[path] = nil }
                for (path, node) in moved { nodes[target + path.dropFirst(source.count)] = node }
            }
            try reply("250 Renamed.")
        }

        private func shown(_ node: Node) -> Node { server.hidesLinks ? node.link.flatMap { server.node(server.resolve($0)) } ?? node : node }

        private func sizeOf(_ name: String, _ node: Node) -> Int { server.listedSizes[pathOf(name)] ?? (node.isFolder ? 0 : node.size) }

        private func mlsdLine(_ name: String, _ entry: Node) -> String {
            let node = shown(entry)
            let type = node.link != nil ? "OS.unix=symlink" : node.isFolder ? "dir" : "file"
            let rights = server.hasRights ? "UNIX.mode=0\(node.mode);UNIX.owner=root;" : ""
            return "type=\(type);size=\(sizeOf(name, node));modify=\(format("yyyyMMddHHmmss", node.modified));\(rights) \(name)"
        }

        private func listLine(_ name: String, _ entry: Node) -> String {
            let node = shown(entry)
            let rights = String(node.mode).compactMap(\.wholeNumberValue).map { digit in (0..<3).map { digit >> (2 - $0) & 1 == 1 ? ["r", "w", "x"][$0] : "-" }.joined() }.joined()
            let type = node.link != nil ? "l" : node.isFolder ? "d" : "-"
            return "\(type)\(rights)   1 root     wheel    \(String(sizeOf(name, node)).padStart(12)) \(format("MMM dd HH:mm", node.modified)) \(name)" + (node.link.map { " -> \($0)" } ?? "")
        }

        private func format(_ pattern: String, _ time: Int) -> String {
            let format = DateFormatter()
            format.locale = Locale(identifier: "en_US_POSIX")
            format.timeZone = TimeZone(identifier: "UTC")
            format.dateFormat = pattern
            return format.string(from: Date(timeIntervalSince1970: Double(time) / 1000))
        }

        private func sendList(_ line: (String, Node) -> String) throws {
            try transfer { connection in
                let entries = [(".", Node(isFolder: true)), ("..", Node(isFolder: true))] + server.children(server.resolve(folder)).map { ($0.name, $0.node) }
                try connection.output.write(entries.map { line($0.0, $0.1) + "\r\n" }.joined())
                return "226 Transfer complete."
            }
        }

        private func send(_ path: String, _ offset: Int) throws {
            guard let node = server.node(server.resolve(path)), !node.isFolder else { return try refuse("550 No such file or directory") }
            if server.refused.contains(path) { return try refuse("550 Permission denied") }
            try transfer { connection in
                let limit = Limit(self)
                let delay = server.delay
                var position = offset
                while position < node.size {
                    if delay > 0 { Thread.sleep(forTimeInterval: Double(delay) / 1000) }
                    let count = limit.allow(min(TestFtpServer.block, node.size - position))
                    try node.write(connection, position, count)
                    position += count
                    try limit.count(count, connection)
                }
                return "226 Transfer complete."
            }
        }

        private func receive(_ path: String, append: Bool) throws {
            let target = server.resolve(path)
            if server.node(target.substringBeforeLast("/").nilIfEmpty ?? "/")?.isFolder != true { return try refuse("550 No such file or directory") }
            if server.refused.contains(path) || server.node(target)?.isFolder == true { return try refuse("550 Permission denied") }
            try transfer { connection in
                let node = append ? server.node(target) ?? Node(isFolder: false) : Node(isFolder: false)
                server.nodes.run { $0[target] = node }
                let limit = Limit(self)
                var buffer = bytes(TestFtpServer.block)
                while true {
                    if server.delay > 0 { Thread.sleep(forTimeInterval: Double(server.delay) / 1000) }
                    let read = try connection.input.read(&buffer, offset: 0, count: limit.allow(TestFtpServer.block))
                    if read < 0 { break }
                    if server.space < Int.max && server.nodes.value.values.reduce(0, { $0 + $1.size }) + read > server.space { return "552 No space left on device" }
                    node.append(buffer, read)
                    try limit.count(read, connection)
                }
                return "226 Transfer complete."
            }
        }

        private func refuse(_ text: String) throws {
            data.value?.close()
            data.value = nil
            try reply(text)
        }

        /// Counts the bytes of a transfer that is meant to break.
        private final class Limit {
            private let session: Session
            private let limit: Int
            private var done = 0

            init(_ session: Session) {
                self.session = session
                limit = session.server.drops > 0 ? session.server.dropAfter : -1
            }

            func allow(_ count: Int) -> Int { limit < 0 ? count : min(count, limit - done) }

            func count(_ bytes: Int, _ connection: TcpSocket) throws {
                done += bytes
                if limit < 0 || done < limit { return }
                let server = session.server
                server.$drops.add(-1)
                if server.resets { connection.resetOnClose() }
                if server.dropsOnlyData { throw Lost() }
                if server.resets { session.socket.resetOnClose() } else { try connection.finishWriting() }
                connection.close()
                session.close()
                throw Lost()
            }
        }

        private func transfer(_ block: (TcpSocket) throws -> String) throws {
            guard let listener = data.value else { return try reply("425 Use PASV first.") }
            defer { listener.close() }
            data.value = nil
            try reply("150 Opening data connection.")
            let connection = try listener.accept()
            defer { connection.close() }
            var end: String
            do {
                end = try block(connection)
            } catch let error as IOException {
                if socket.isClosed { throw error }
                end = "426 Connection closed; transfer aborted."
            }
            connection.close()
            listener.close()
            try reply(end)
        }
    }
}
