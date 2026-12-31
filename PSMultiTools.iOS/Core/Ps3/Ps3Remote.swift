import Foundation

/// A file or folder on a PS3 or on one of its network servers.
struct Ps3RemoteFile {
    let name: String
    /// Path on the console as text, for example "/net0/PS3ISO/Game.iso".
    let path: String
    /// The same path for web addresses.
    let webPath: String
    let isFolder: Bool
    /// Size in bytes, 0 for folders.
    let size: Int
    /// Path on the ps3netsrv server, exactly as the server writes it.
    var serverPath: [UInt8] = []

    /// A file with a known name below this folder.
    func child(_ relative: String) -> Ps3RemoteFile {
        Ps3RemoteFile(
            name: relative.substringAfterLast("/"), path: "\(path)/\(relative)", webPath: "\(webPath)/\(WebManPath.escape(relative))", isFolder: false, size: 0,
            serverPath: serverPath + "/\(relative)".utf8Bytes)
    }

    /// The folder this file is in.
    func parent() -> Ps3RemoteFile {
        let end = serverPath.lastIndex(of: UInt8(ascii: "/")) ?? 0
        return Ps3RemoteFile(name: "", path: RemotePath.folderOf(path), webPath: webPath.substringBeforeLast("/"), isFolder: true, size: 0, serverPath: Array(serverPath[..<end]))
    }
}

/// The whole content of a remote file, to read it once from the start to the end.
final class RemoteContent: Closeable {
    let length: Int
    let stream: ByteInput
    private let resource: Closeable?

    init(length: Int, stream: ByteInput, resource: Closeable?) {
        self.length = length
        self.stream = stream
        self.resource = resource
    }

    func close() { resource?.close() }
}

/// An open connection to the files of a PS3 or of a network server.
protocol RemoteSource: Closeable {
    /// True when any part of a large file is read quickly.
    var hasFastFiles: Bool { get }

    /// Content of a folder, or nil when it does not exist.
    func list(_ folder: Ps3RemoteFile, _ operation: Operation) throws -> [Ps3RemoteFile]?

    /// A small file, or nil when it does not exist or is too large.
    func read(_ file: Ps3RemoteFile, _ maxSize: Int, _ operation: Operation) throws -> [UInt8]?

    /// A whole file to read it from the start to the end, or nil when it does not exist. It belongs into ``Operation/guarded(_:_:)``.
    func open(_ file: Ps3RemoteFile, _ operation: Operation) throws -> RemoteContent?

    /// A file of which only the first `maxSize` bytes are needed, or nil when it does not exist.
    func openStart(_ file: Ps3RemoteFile, _ maxSize: Int, _ operation: Operation) throws -> RandomSource?

    /// Size of all files in a folder, 0 when it is not known.
    func sizeOf(_ folder: Ps3RemoteFile, _ operation: Operation) throws -> Int
}

extension RemoteSource {
    var hasFastFiles: Bool { false }

    func sizeOf(_ folder: Ps3RemoteFile, _ operation: Operation) throws -> Int { 0 }
}

/// Reaches the files of a PS3: over FTP, over webMAN MOD, or directly on the ps3netsrv server the console uses.
final class Ps3Remote: Sendable {
    /// Address and login of the console.
    private let address: FtpAddress
    /// Port of webMAN MOD.
    private let webPort: Int
    /// Nil for the drives of the console.
    let server: WebManServer?

    init(address: FtpAddress, webPort: Int = WebManClient.defaultPort, server: WebManServer? = nil) {
        self.address = address
        self.webPort = webPort
        self.server = server
    }

    /// Opens a connection. The caller closes it.
    func open(_ operation: Operation) throws -> RemoteSource {
        let web = WebManClient(host: address.host, port: webPort)
        if let server { return try NetIsoSource.open(server, operation) ?? WebSource(web) }
        do {
            return FtpSource(try ConsoleFtp.connect(address, operation), web)
        } catch let error as UserException {
            if try web.isReachable(operation) { return WebSource(web) }
            throw error
        }
    }

    /// Reads one small file. Nil when it does not exist or is too large.
    func read(_ file: Ps3RemoteFile, _ maxSize: Int, _ operation: Operation) throws -> [UInt8]? { try use(open(operation)) { try $0.read(file, maxSize, operation) } }

    /// Copies a file or folder into a folder of this device and returns the new one. The parts of a split image and the sheet of a CD image come along.
    func download(_ file: Ps3RemoteFile, _ target: StorageFolder, _ operation: Operation) throws -> StorageEntry {
        try use(open(operation)) { source in
            if let source = source as? FtpSource { return try download(source.ftp, file, target, operation) }
            return try download(source, file, target, operation)
        }
    }

    private func download(_ ftp: ConsoleFtp, _ file: Ps3RemoteFile, _ target: StorageFolder, _ operation: Operation) throws -> StorageEntry {
        let name = FileNames.clean(file.name)
        if file.isFolder {
            let folder = try target.folder(name)
            _ = try ftp.downloadFolder(file.path, folder, operation)
            return folder
        }
        if !SplitFiles.isPart(file.name) && !Self.hasSheet(file.name) { return try ftp.downloadFile(file.path, target, name, operation) }
        let parts = try ftp.list(RemotePath.folderOf(file.path), operation).filter { !$0.isFolder && Self.belongsTo(file.name, $0.name) }
        let all = Double(max(1, parts.reduce(0) { $0 + $1.size }))
        var done = 0
        for part in parts {
            _ = try ftp.downloadFile(part.path, target, FileNames.clean(part.name), operation.part(Double(done) / all, Double(done + part.size) / all))
            done += part.size
        }
        return try found(name, target, file)
    }

    private func download(_ source: RemoteSource, _ file: Ps3RemoteFile, _ target: StorageFolder, _ operation: Operation) throws -> StorageEntry {
        let name = FileNames.clean(file.name)
        var files: [(file: Ps3RemoteFile, place: String)] = []
        if file.isFolder {
            try collect(source, file, name + "/", &files, 0, operation)
        } else if SplitFiles.isPart(file.name) || Self.hasSheet(file.name) {
            files = try (source.list(file.parent(), operation) ?? []).filter { !$0.isFolder && Self.belongsTo(file.name, $0.name) }.map { ($0, FileNames.clean($0.name)) }
        }
        if files.isEmpty && !file.isFolder { files.append((file, name)) }

        let total = files.reduce(0) { $0 + $1.file.size }
        try target.requireSpace(total)
        let writer = FolderWriter(target)
        var copied = 0
        for (entry, place) in files {
            try operation.throwIfCancelled()
            guard let content = try source.open(entry, operation) else { throw UserException(t("{0} could not be read.", entry.path)) }
            try operation.guarded(content) { content in
                let all = max(total, copied + content.length, 1)
                try operation.report(copied, all, text: t("Copying {0}", entry.name))
                try writer.write(place) { output in
                    var buffer = bytes(1 << 18)
                    var left = content.length
                    while left > 0 {
                        let read = try readContent(content.stream, &buffer, min(buffer.count, left))
                        try output.write(buffer, 0, read)
                        left -= read
                        try operation.report(copied + content.length - left, all)
                    }
                }
                copied += content.length
            }
        }
        return file.isFolder ? try target.folder(name) : try found(name, target, file)
    }

    private func found(_ name: String, _ target: StorageFolder, _ file: Ps3RemoteFile) throws -> StorageEntry {
        guard let entry = try target.find(name) else { throw UserException(t("{0} could not be read.", file.path)) }
        return entry
    }

    /// An error of the connection has to be told from one of the own storage.
    private func readContent(_ stream: ByteInput, _ buffer: inout [UInt8], _ count: Int) throws -> Int {
        do {
            let read = try stream.read(&buffer, count: count)
            if read <= 0 { throw EOFException() }
            return read
        } catch let error as IOException {
            throw UserException(t("The connection to the PS3 was lost."), cause: error)
        }
    }

    private func collect(
        _ source: RemoteSource, _ folder: Ps3RemoteFile, _ target: String, _ files: inout [(file: Ps3RemoteFile, place: String)], _ depth: Int, _ operation: Operation
    ) throws {
        if depth > 40 { return }
        guard let entries = try source.list(folder, operation) else { throw UserException(t("{0} could not be listed.", folder.path)) }
        for entry in entries {
            let place = target + FileNames.clean(entry.name)
            if entry.isFolder { try collect(source, entry, place + "/", &files, depth + 1, operation) } else { files.append((entry, place)) }
        }
    }

    /// True when a file next to a backup is a part of it.
    static func belongsTo(_ backup: String, _ file: String) -> Bool {
        if backup.equalsIgnoreCase(file) { return true }
        if !FileNames.stem(backup).equalsIgnoreCase(FileNames.stem(file)) { return false }
        if SplitFiles.isPart(backup) { return SplitFiles.isPart(file) }
        return hasSheet(backup) && [".cue", ".ccd", ".sub", ".mds"].contains(FileNames.ending(file))
    }

    private static func hasSheet(_ name: String) -> Bool { [".bin", ".img", ".mdf"].contains(FileNames.ending(name)) }
}

/// The drives of the console over FTP. Parts of large files come from webMAN MOD.
private final class FtpSource: RemoteSource {
    let ftp: ConsoleFtp
    private let web: WebManClient

    init(_ ftp: ConsoleFtp, _ web: WebManClient) {
        self.ftp = ftp
        self.web = web
    }

    func list(_ folder: Ps3RemoteFile, _ operation: Operation) throws -> [Ps3RemoteFile]? {
        try ftp.list(folder.path, operation).map {
            Ps3RemoteFile(name: $0.name, path: $0.path, webPath: WebManPath.escape($0.path), isFolder: $0.isFolder, size: $0.isFolder ? 0 : $0.size)
        }
    }

    func read(_ file: Ps3RemoteFile, _ maxSize: Int, _ operation: Operation) throws -> [UInt8]? {
        if file.size > maxSize { return nil }
        do {
            return try ftp.read(file.path, operation, maxSize: maxSize)
        } catch let error as UserException {
            // The size of a file that was not listed is not known before.
            if let entry = try ftp.find(file.path, operation), entry.size > maxSize { return nil }
            throw error
        }
    }

    func open(_ file: Ps3RemoteFile, _ operation: Operation) throws -> RemoteContent? { try web.open(file.webPath, operation) }

    func openStart(_ file: Ps3RemoteFile, _ maxSize: Int, _ operation: Operation) throws -> RandomSource? { try web.openStart(file.webPath, maxSize, operation) }

    func sizeOf(_ folder: Ps3RemoteFile, _ operation: Operation) throws -> Int { try ftp.listTree(folder.path, operation).reduce(0) { $0 + ($1.isFolder ? 0 : $1.size) } }

    func close() { ftp.close() }
}

/// Drives and network folders over the web server of webMAN MOD.
private final class WebSource: RemoteSource {
    private let web: WebManClient

    init(_ web: WebManClient) { self.web = web }

    func list(_ folder: Ps3RemoteFile, _ operation: Operation) throws -> [Ps3RemoteFile]? {
        let path = folder.path.trimEnd("/")
        return try web.list(folder.webPath, operation)?.map { Ps3RemoteFile(name: $0.name, path: "\(path)/\($0.name)", webPath: $0.path, isFolder: $0.isFolder, size: $0.size) }
    }

    func read(_ file: Ps3RemoteFile, _ maxSize: Int, _ operation: Operation) throws -> [UInt8]? { try web.get(file.webPath, maxSize, operation) }

    func open(_ file: Ps3RemoteFile, _ operation: Operation) throws -> RemoteContent? { try web.open(file.webPath, operation) }

    func openStart(_ file: Ps3RemoteFile, _ maxSize: Int, _ operation: Operation) throws -> RandomSource? { try web.openStart(file.webPath, maxSize, operation) }

    func close() {}
}

/// The files of a ps3netsrv server, read directly from it.
private final class NetIsoSource: RemoteSource {
    private let client: NetIsoClient
    /// Name of the server on the console.
    private let mountPoint: String

    private init(_ client: NetIsoClient, _ mountPoint: String) {
        self.client = client
        self.mountPoint = mountPoint
    }

    /// Nil when the server cannot be reached from this device or does not accept it.
    static func open(_ server: WebManServer, _ operation: Operation) throws -> NetIsoSource? {
        // The list of the console is used then.
        guard let client = try answered({ try NetIsoClient.connect(server.host, server.port, operation) }) else { return nil }
        do {
            if try answered({ try operation.watch(client) { _ = try $0.list("/") } }) != nil { return NetIsoSource(client, server.name) }
        } catch {
            client.close()
            throw error
        }
        client.close()
        return nil
    }

    private static func answered<R>(_ work: () throws -> R) throws -> R? {
        do {
            return try work()
        } catch is UserException {
            return nil
        }
    }

    var hasFastFiles: Bool { true }

    func list(_ folder: Ps3RemoteFile, _ operation: Operation) throws -> [Ps3RemoteFile]? {
        try operation.watch(client) { client in
            try client.list(folder.serverPath.isEmpty ? "/".utf8Bytes : folder.serverPath)?.map {
                Ps3RemoteFile(
                    name: $0.name, path: "\(folder.path)/\($0.name)", webPath: "/\(mountPoint)\(WebManPath.escape($0.path))", isFolder: $0.isFolder, size: $0.size,
                    serverPath: $0.path)
            }
        }
    }

    func read(_ file: Ps3RemoteFile, _ maxSize: Int, _ operation: Operation) throws -> [UInt8]? { try operation.watch(client) { try $0.readFile(file.serverPath, maxSize) } }

    /// Cancelling closes the connection to the server, because the file has none of its own.
    func open(_ file: Ps3RemoteFile, _ operation: Operation) throws -> RemoteContent? {
        try operation.watch(client) { client in
            guard let source = try client.open(file.serverPath) else { return nil }
            // The server joins the parts of a split file when the first one is opened. Whoever copies all parts needs only this one here.
            let length = SplitFiles.isPart(file.name) && file.size > 0 ? min(file.size, source.size) : source.size
            return RemoteContent(length: length, stream: SourceInput(source, end: length), resource: source)
        }
    }

    func openStart(_ file: Ps3RemoteFile, _ maxSize: Int, _ operation: Operation) throws -> RandomSource? { try operation.watch(client) { try $0.open(file.serverPath) } }

    func sizeOf(_ folder: Ps3RemoteFile, _ operation: Operation) throws -> Int { try operation.watch(client) { try $0.sizeOfFolder(folder.serverPath) } }

    func close() { client.close() }
}
