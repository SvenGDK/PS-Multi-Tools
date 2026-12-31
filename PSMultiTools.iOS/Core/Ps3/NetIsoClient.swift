import Foundation

/// A file or folder on a ps3netsrv server.
struct NetIsoEntry {
    let name: String
    /// Path on the server as the server writes it. Servers on Windows do not use UTF-8.
    let path: [UInt8]
    let isFolder: Bool
    /// Size in bytes, 0 for folders.
    let size: Int
    /// Time of the last change in milliseconds since 1970.
    let modified: Int
}

/// Reads folders and files of a ps3netsrv server with the same protocol as the console. Many servers allow one connection per device,
/// so the console is not disturbed.
final class NetIsoClient: Closeable, @unchecked Sendable {
    static let defaultPort = 38008
    private static let maxEntries = 100_000
    private static let maxRead = 1 << 20
    private static let blockSize = 1 << 14
    private static let nameStart = 17
    private static let maxTime = 1 << 40
    private static let slash = UInt8(ascii: "/")

    private let socket: TcpSocket
    private let input: BufferedInput
    private let lock = Lock()
    private weak var openFile: RemoteFileSource?

    private init(_ socket: TcpSocket) {
        self.socket = socket
        input = BufferedInput(socket.input)
    }

    /// Connects to a server. The connection belongs into ``Operation/guarded(_:_:)`` or ``Operation/watch(_:_:)``.
    static func connect(_ host: String, _ port: Int, _ operation: Operation) throws -> NetIsoClient {
        do {
            let socket = try operation.connect(host, port, timeout: 4000)
            socket.timeout = 20_000
            return NetIsoClient(socket)
        } catch let error as IOException {
            throw UserException(t("No connection to the ps3netsrv server {0}:{1}.", host.trim(), port), cause: error)
        }
    }

    /// Content of a folder, or nil when it does not exist. Folders that the server adds from its lists are included.
    func list(_ folder: [UInt8]) throws -> [NetIsoEntry]? {
        try connected { () -> [NetIsoEntry]? in
            try sendPath(NetIsoProtocol.openDir, folder)
            if try readInt() != 0 { return nil }
            try socket.write(command(NetIsoProtocol.readDir))
            let count = try readLong()
            if !(0...Self.maxEntries).contains(count) { throw UserException(t("The ps3netsrv server sent an answer that makes no sense.")) }
            var list: [NetIsoEntry] = []
            var data = bytes(NetIsoProtocol.entrySize)
            let end = folder.lastIndex { $0 != Self.slash }.map { $0 + 1 } ?? 0
            let prefix = folder[..<end] + [Self.slash]
            for _ in 0..<count {
                try input.readFully(&data)
                let name = data[Self.nameStart...].prefix { $0 != 0 }
                if name.isEmpty || name == [46] || name == [46, 46] { continue }
                let isFolder = data[16] != 0
                let size = isFolder ? 0 : max(0, data.i64be(0))
                let time = min(max(data.i64be(8), 0), Self.maxTime) * 1000
                list.append(NetIsoEntry(name: ConsoleText.decode(Array(name)), path: Array(prefix + name), isFolder: isFolder, size: size, modified: time))
            }
            return list
        }
    }

    func list(_ folder: String) throws -> [NetIsoEntry]? { try list(folder.utf8Bytes) }

    /// Size of all files in a folder, 0 when it does not exist.
    func sizeOfFolder(_ folder: [UInt8]) throws -> Int {
        try connected {
            try sendPath(NetIsoProtocol.getDirSize, folder)
            return max(0, try readLong())
        }
    }

    /// A small file, or nil when it does not exist or is too large.
    func readFile(_ path: [UInt8], _ maxSize: Int) throws -> [UInt8]? {
        guard let file = try open(path), file.size <= maxSize else { return nil }
        return try file.readAt(0, file.size)
    }

    /// Opens a file for reading, or returns nil when it does not exist. The server has one open file per connection, so changing between two files is slow.
    func open(_ path: [UInt8]) throws -> RandomSource? {
        let file = RemoteFileSource(self, path)
        return try openOnServer(file) ? file : nil
    }

    func open(_ path: String) throws -> RandomSource? { try open(path.utf8Bytes) }

    func close() { socket.close() }

    private func openOnServer(_ file: RemoteFileSource) throws -> Bool {
        try connected {
            openFile = nil
            try sendPath(NetIsoProtocol.openFile, file.path)
            let size = try readLong()
            _ = try readLong()
            if size < 0 { return false }
            file.size = size
            openFile = file
            return true
        }
    }

    private func read(_ file: RemoteFileSource, _ position: Int, _ buffer: UnsafeMutableRawPointer, _ count: Int) throws -> Int {
        try connected {
            if try openFile !== file && !openOnServer(file) { throw UserException(t("The ps3netsrv server could not read the file.")) }
            var command = command(NetIsoProtocol.readFile)
            command.putI32be(4, count)
            command.putI64be(8, position)
            try socket.write(command)
            let received = try readInt()
            if received < 0 || received > count { throw UserException(t("The ps3netsrv server could not read the file.")) }
            var done = 0
            while done < received {
                let read = try input.read(buffer + done, received - done)
                if read <= 0 { throw EOFException() }
                done += read
            }
            return received
        }
    }

    private func command(_ number: Int) -> [UInt8] {
        var command = bytes(NetIsoProtocol.commandSize)
        command.putU16be(0, number)
        return command
    }

    private func sendPath(_ number: Int, _ path: [UInt8]) throws {
        if path.count > 0xFFFF { throw IOException("The path is too long.") }
        var command = command(number)
        command.putU16be(2, path.count)
        try socket.write(command + path)
    }

    private func readInt() throws -> Int { try input.readExactly(4).i32be(0) }

    private func readLong() throws -> Int { try input.readExactly(8).i64be(0) }

    /// Runs one question to the server. The others wait meanwhile.
    private func connected<R>(_ work: () throws -> R) throws -> R {
        try lock.run {
            do {
                return try work()
            } catch let error as IOException {
                throw UserException(t("The connection to the ps3netsrv server was lost."), cause: error)
            }
        }
    }

    private final class RemoteFileSource: RandomSource {
        private let client: NetIsoClient
        let path: [UInt8]
        var size = 0
        private let lock = Lock()

        /// Small reads are frequent in file tables, so a little more is loaded at once.
        private var block: [UInt8] = []
        private var start = 0
        private var filled = 0

        init(_ client: NetIsoClient, _ path: [UInt8]) {
            self.client = client
            self.path = path
        }

        func read(_ position: Int, _ buffer: UnsafeMutableRawPointer, _ count: Int) throws -> Int {
            if position >= size { return -1 }
            if count >= NetIsoClient.blockSize { return try load(position, buffer, min(count, size - position, NetIsoClient.maxRead)) }
            return try lock.run {
                if position < start || position >= start + filled {
                    if block.isEmpty { block = bytes(NetIsoClient.blockSize) }
                    filled = 0
                    filled = try block.withUnsafeMutableBytes { try load(position, $0.baseAddress!, min(NetIsoClient.blockSize, size - position)) }
                    start = position
                }
                let part = min(count, start + filled - position)
                block.withUnsafeBytes { buffer.copyMemory(from: $0.baseAddress! + position - start, byteCount: part) }
                return part
            }
        }

        private func load(_ position: Int, _ buffer: UnsafeMutableRawPointer, _ count: Int) throws -> Int {
            let read = try client.read(self, position, buffer, count)
            if read <= 0 { throw EOFException() }
            return read
        }
    }
}

/// Numbers of the ps3netsrv protocol. All values are big endian.
enum NetIsoProtocol {
    static let openFile = 0x1224
    static let readFileCritical = 0x1225
    static let readCd2048Critical = 0x1226
    static let readFile = 0x1227
    static let createFile = 0x1228
    static let writeFile = 0x1229
    static let openDir = 0x122A
    static let readDirEntry = 0x122B
    static let deleteFile = 0x122C
    static let makeDir = 0x122D
    static let removeDir = 0x122E
    static let readDirEntryV2 = 0x122F
    static let statFile = 0x1230
    static let getDirSize = 0x1231
    static let readDir = 0x1232

    static let commandSize = 16

    /// Size, time, kind and 512 bytes for the name.
    static let entrySize = 529
}
