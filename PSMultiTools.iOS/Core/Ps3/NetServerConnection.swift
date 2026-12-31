import Foundation

/// The files behind the paths of the protocol. For any number of threads.
final class NetServerFiles: Closeable, @unchecked Sendable {
    static let gameMark = "/***PS3***"
    static let dataMark = "/***DVD***"
    private static let keepTime = 60_000

    let tree: SharedTree

    /// Ends long work, such as reading a large game folder, when the server stops.
    let work = Operation()

    private let lock = Lock()

    /// Game folders that were read last. A console opens them several times in a row.
    private var discs: [(key: String, disc: FolderDisc, created: Int)] = []

    init(share: NetServerShare) { tree = SharedTree(share: share) }

    /// Opens a file, or a folder as disc image. Nil when it does not exist.
    /// webMAN MOD writes a mark in front of the folders: PS3 games get the disc header of the console, other folders become a plain data disc.
    func open(_ path: String) throws -> OpenFile? {
        let mark = [Self.gameMark, Self.dataMark].first { path.hasPrefix($0) }
        guard let names = tree.namesOf(String(path.dropFirst(mark?.count ?? 0))) else { return nil }
        let entry = try tree.find(names)
        if mark == nil && entry?.isFolder != true { return try openFile(names) }
        guard let entry, entry.isFolder, !names.isEmpty else { return nil }
        let key = (mark ?? "") + "/" + names.joined(separator: "/").lowercased()
        let known = lock.run { discs.first { $0.key == key && uptime - $0.created < Self.keepTime } }
        if let known { return OpenFile(source: known.disc, modified: entry.modified) }
        let disc = try FolderDisc.create(entry.folders, entry.name, mark.map { $0 == Self.gameMark }, operation: work)
        lock.run { discs = [(key, disc, uptime)] + discs.filter { $0.key != key }.prefix(1) }
        return OpenFile(source: disc, modified: entry.modified)
    }

    private func openFile(_ names: [String]) throws -> OpenFile? {
        guard let file = try tree.open(names) else { return nil }
        // The list of the encrypted regions is at the start of an image, so a later part alone cannot be decrypted.
        guard let name = names.last, names.count > 1, names[0].equalsIgnoreCase("PS3ISO"), SplitFiles.joinedName(name).hasSuffixIgnoreCase(".iso"),
              !SplitFiles.isLaterPart(name) else { return file }
        do {
            guard let key = try SharedKeys.find(tree, names) else { return file }
            return OpenFile(source: try EncryptedDisc.open(file.source, key), modified: file.modified)
        } catch {
            file.source.close()
            throw error
        }
    }

    func close() { work.cancel() }
}

/// One connection of a console: a file that is read, a folder that is listed and a file that is written.
final class NetServerConnection: Closeable, @unchecked Sendable {
    /// Not a file, but the request to close the open one.
    private static let closeRequest = "/CLOSEFILE"
    private static let block = 1 << 20

    /// The largest piece of a file in one answer. The original server has the same limit.
    private static let mostAtOnce = 4 << 20
    private static let mostEntries = 4096
    private static let maxName = 512

    let address: String
    private let socket: TcpSocket
    private let input: BufferedInput
    private let files: NetServerFiles
    private let allowsWriting: Bool
    private let log: (String) -> Void
    private let sent: Atomic<Int>
    private let onEnd: (NetServerConnection) -> Void
    private let ended = CountDown()
    private let used = Atomic(NetServerConnection.now)

    // Only the thread of the connection uses these.
    private var command = bytes(NetIsoProtocol.commandSize)
    private var buffer = bytes(1 << 16)
    private var source: RandomSource?
    private var sourcePath = ""
    private var layout: SectorLayout?
    private var listed: [SharedEntry]?
    private var nextListed = 0
    private var pending: PendingFile?
    private var pendingPath = ""
    private var written = 0

    init(
        _ socket: TcpSocket, _ address: String, _ files: NetServerFiles, _ allowsWriting: Bool, _ log: @escaping (String) -> Void, _ sent: Atomic<Int>,
        _ onEnd: @escaping (NetServerConnection) -> Void
    ) {
        self.socket = socket
        self.address = address
        self.files = files
        self.allowsWriting = allowsWriting
        self.log = log
        self.sent = sent
        self.onEnd = onEnd
        input = BufferedInput(socket.input)
    }

    private static var now: UInt64 { DispatchTime.now().uptimeNanoseconds }

    /// Time of the last command.
    var lastUse: UInt64 { used.value }

    func start() { startThread("Net server client") { self.run() } }

    func close() { socket.close() }

    /// - Parameter end: The end of the waiting as ``uptime``.
    func waitForEnd(_ end: Int) { _ = ended.wait(milliseconds: max(0, end - uptime)) }

    private func run() {
        do {
            while try readCommand(), try answer() { used.value = Self.now }
            // The console has finished properly, so the last written file is complete.
            try finishWriting()
        } catch is IOException {
            // The console ends connections at any time.
        } catch is CancellationException {
            // The server stops.
        } catch {
            log("\(address): \(describe(error))")
        }
        socket.close()
        closeFile()
        pending?.close()
        onEnd(self)
        ended.countDown()
    }

    /// False when the console has closed the connection between two commands.
    private func readCommand() throws -> Bool {
        let first = try input.read()
        if first < 0 { return false }
        command[0] = UInt8(first)
        try input.readFully(&command, offset: 1)
        return true
    }

    private func readPath() throws -> String {
        var path = try input.readExactly(command.u16be(2))
        while let last = path.last, last == 0 || last == 10 || last == 13 { path.removeLast() }
        return ConsoleText.decode(path).replacingOccurrences(of: "\\", with: "/")
    }

    /// Runs one command. False for commands that nobody knows: their length is not known, so the connection cannot go on.
    private func answer() throws -> Bool {
        let number = command.u16be(0)
        if number != NetIsoProtocol.writeFile { try finishWriting() }
        switch number {
        case NetIsoProtocol.openFile: try openFile(readPath())
        case NetIsoProtocol.readFileCritical: return try readFile(command.u32be(4), command.i64be(8), isCritical: true)
        case NetIsoProtocol.readFile: return try readFile(command.u32be(4), command.i64be(8), isCritical: false)
        case NetIsoProtocol.readCd2048Critical: return try readSectors(command.u32be(4), command.u32be(8))
        case NetIsoProtocol.openDir: try openFolder(readPath())
        case NetIsoProtocol.readDir: try sendFolder()
        case NetIsoProtocol.readDirEntry: try sendEntry(withTimes: false)
        case NetIsoProtocol.readDirEntryV2: try sendEntry(withTimes: true)
        case NetIsoProtocol.statFile: try sendStatus(readPath())
        case NetIsoProtocol.getDirSize: try sendSize(readPath())
        case NetIsoProtocol.createFile: try change(readPath(), createFile)
        case NetIsoProtocol.writeFile: try writeFile(command.u32be(4))
        case NetIsoProtocol.deleteFile: try change(readPath(), deleteFile)
        case NetIsoProtocol.makeDir: try change(readPath(), createFolder)
        case NetIsoProtocol.removeDir: try change(readPath(), deleteFolder)
        default: return false
        }
        return true
    }

    /// Runs work on the files of this device. Its errors belong to the user of the device, the console only learns that it did not work.
    private func attempt<R>(_ path: String, _ work: () throws -> R?) throws -> R? {
        do {
            return try work()
        } catch let error as CancellationException {
            throw error
        } catch {
            log("\(address): \(path): \(describe(error))")
            return nil
        }
    }

    private func namesOf(_ path: String) -> [String]? {
        let names = files.tree.namesOf(path)
        if names == nil { log(t("{0}: {1} is outside of the shared folders", address, path)) }
        return names
    }

    private func send(_ count: Int) throws {
        try buffer.withUnsafeBytes { try socket.write($0.baseAddress!, count) }
        sent.add(count)
    }

    private func sendNumber(_ value: Int) throws {
        buffer.putI32be(0, value)
        try send(4)
    }

    private func need(_ size: Int) {
        if buffer.count < size { buffer = bytes(max(size, min(buffer.count * 2, Self.mostAtOnce))) }
    }

    private func clear(_ size: Int) {
        need(size)
        _ = buffer.withUnsafeMutableBytes { memset($0.baseAddress!, 0, size) }
    }

    // MARK: - Reading files

    private func openFile(_ path: String) throws {
        closeFile()
        let file = path.isEmpty || path == Self.closeRequest ? nil : try attempt(path) { namesOf(path) == nil ? nil : try files.open(path) }
        source = file?.source
        sourcePath = path
        if let file { log("\(address): \(path) (\(ByteSize.format(file.source.size)))") }
        buffer.putI64be(0, file?.source.size ?? -1)
        buffer.putI64be(8, (file?.modified ?? 0) / 1000)
        try send(16)
    }

    private func closeFile() {
        source?.close()
        source = nil
        layout = nil
    }

    /// Sends a part of the open file. The critical form has no answer in front of the data, so the only way to report a problem is to end the connection.
    /// The other form tells how many bytes follow, which are less at the end of the file.
    private func readFile(_ count: Int, _ position: Int, isCritical: Bool) throws -> Bool {
        let available = position < 0 ? -1 : source.map { min(max($0.size - position, 0), count) } ?? -1
        if isCritical && available < count { return false }
        guard let source, available >= 0, isCritical || count <= Self.mostAtOnce else {
            try sendNumber(-1)
            return true
        }
        var head = isCritical ? 0 : 4
        var done = 0
        repeat {
            let part = min(available - done, Self.block)
            need(head + part)
            let isRead: Bool? = try attempt(sourcePath) {
                try source.readFully(position + done, &buffer, offset: head, count: part)
                return true
            }
            if isRead == nil {
                if head == 0 { return false }
                try sendNumber(-1)
                return true
            }
            if head > 0 { buffer.putI32be(0, available) }
            try send(head + part)
            head = 0
            done += part
        } while done < available
        return true
    }

    /// Sends the files of a CD without the checksums that images of CDs contain.
    private func readSectors(_ first: Int, _ count: Int) throws -> Bool {
        guard let source, count * SectorLayout.data <= Self.mostAtOnce else { return false }
        var done = 0
        while done < count {
            let part = min(count - done, Self.block / SectorLayout.data)
            need(part * SectorLayout.data)
            let isRead: Bool? = try attempt(sourcePath) {
                let sectors = try layout ?? SectorLayout.of(source)
                layout = sectors
                try sectors.read(source, first + done, part, &buffer, 0)
                return true
            }
            if isRead == nil { return false }
            try send(part * SectorLayout.data)
            done += part
        }
        return true
    }

    // MARK: - Folders

    /// Two slashes in the path ask for all files of the folder and of its subfolders at once.
    private func openFolder(_ path: String) throws {
        nextListed = 0
        listed = try attempt(path) {
            guard let names = namesOf(path), let entries = try files.tree.list(names) else { return nil }
            if !path.contains("//") { return entries }
            return try entries.flatMap { entry in
                if !entry.isFolder { return [entry.named("/\(entry.name)")] }
                return try (files.tree.list(names + [entry.name]) ?? []).filter { !$0.isFolder }.map { $0.named("/\(entry.name)/\($0.name)") }
            }
        }
        if listed != nil { log("\(address): \(path)") }
        try sendNumber(listed == nil ? -1 : 0)
    }

    /// The whole folder in one answer. The console keeps it in its small memory, so very large folders are cut off.
    private func sendFolder() throws {
        let entries = (listed ?? []).map { (entry: $0, name: $0.name.utf8Bytes) }.filter { $0.name.count < Self.maxName }
        listed = nil
        let count = min(entries.count, Self.mostEntries)
        if count < entries.count { log(t("{0}: The folder has {1} entries. The console sees only the first {2}.", address, entries.count, count)) }
        let size = 8 + count * NetIsoProtocol.entrySize
        clear(size)
        buffer.putI64be(0, count)
        for (i, (entry, name)) in entries.prefix(count).enumerated() {
            let start = 8 + i * NetIsoProtocol.entrySize
            buffer.putI64be(start, entry.size)
            buffer.putI64be(start + 8, entry.modified / 1000)
            buffer[start + 16] = entry.isFolder ? 1 : 0
            buffer.put(start + 17, name)
        }
        try send(size)
    }

    /// The next entry of the open folder. Behind the last one the size is -1.
    private func sendEntry(withTimes: Bool) throws {
        let entry = listed?.at(nextListed)
        nextListed += 1
        let name = entry?.name.utf8Bytes ?? []
        let head = withTimes ? 35 : 11
        clear(head + name.count)
        buffer.putI64be(0, entry?.size ?? -1)
        if withTimes, let entry { for i in 1...3 { buffer.putI64be(i * 8, entry.modified / 1000) } }
        buffer.putU16be(head - 3, name.count)
        buffer[head - 1] = entry?.isFolder == true ? 1 : 0
        buffer.put(head, name)
        if entry == nil { listed = nil }
        try send(head + name.count)
    }

    private func sendStatus(_ path: String) throws {
        let entry = try attempt(path) { try namesOf(path).flatMap { try files.tree.find($0) } }
        clear(33)
        buffer.putI64be(0, entry?.size ?? -1)
        if let entry { for i in 1...3 { buffer.putI64be(i * 8, entry.modified / 1000) } }
        buffer[32] = entry?.isFolder == true ? 1 : 0
        try send(33)
    }

    private func sendSize(_ path: String) throws {
        let size: Int? = try attempt(path) {
            guard let names = namesOf(path), let entry = try files.tree.find(names) else { return nil }
            return entry.isFolder ? try sizeOf(names) : entry.size
        }
        buffer.putI64be(0, size ?? -1)
        try send(8)
    }

    /// Size of all files in a folder as the console sees them. Lists can join several folders, and what the first one hides does not count.
    private func sizeOf(_ folder: [String]) throws -> Int {
        try files.work.throwIfCancelled()
        return try (files.tree.list(folder) ?? []).reduce(0) { try $0 + ($1.isFolder ? sizeOf(folder + [$1.name]) : $1.size) }
    }

    // MARK: - Changes

    private func change(_ path: String, _ work: ([String]) throws -> Bool) throws {
        let isRequest = path == Self.closeRequest
        if !allowsWriting && !isRequest { log(t("{0}: {1} stays as it is, because the console may only read", address, path)) }
        let isDone: Bool? = !allowsWriting || isRequest ? isRequest : try attempt(path) {
            guard let names = namesOf(path), !names.isEmpty else { return false }
            return try work(names)
        }
        if allowsWriting { files.tree.forget() }
        try sendNumber(isDone == true ? 0 : -1)
    }

    /// Names that a drive cannot store are refused, because a changed name would only confuse the console.
    private func folderFor(_ names: [String]) throws -> StorageFolder? {
        guard let name = names.last, FileNames.clean(name) == name else { return nil }
        return try files.tree.find(names.dropLast())?.folders.first
    }

    private func createFile(_ names: [String]) throws -> Bool {
        if try files.tree.find(names)?.isFolder == true { return false }
        guard let folder = try folderFor(names), let name = names.last else { return false }
        written = 0
        pendingPath = "/" + names.joined(separator: "/")
        pending = try folder.create(name)
        return true
    }

    private func deleteFile(_ names: [String]) throws -> Bool {
        guard let file = try files.tree.find(names)?.file else { return false }
        try file.delete()
        return true
    }

    private func createFolder(_ names: [String]) throws -> Bool {
        guard try files.tree.find(names) == nil, let folder = try folderFor(names), let name = names.last else { return false }
        _ = try folder.folder(name)
        return true
    }

    private func deleteFolder(_ names: [String]) throws -> Bool {
        // The folders of the lists belong to the user, also when they are empty.
        guard let folders = try files.tree.find(names)?.folders, folders.count == 1, names.count > 1 || !files.tree.isList(names[0]) else { return false }
        if try !folders[0].list().isEmpty { return false }
        try folders[0].delete()
        return true
    }

    private func writeFile(_ count: Int) throws {
        var left = count
        var isDone = pending != nil
        while left > 0 {
            let part = min(left, Self.block)
            need(part)
            try input.readFully(&buffer, count: part)
            if let pending, isDone {
                let isWritten: Bool? = try attempt(pendingPath) {
                    try pending.target.write(written, buffer, count: part)
                    return true
                }
                isDone = isWritten == true
                written += part
            }
            left -= part
        }
        try sendNumber(isDone ? count : -1)
    }

    /// Gives the written file its final name.
    private func finishWriting() throws {
        guard let file = pending else { return }
        pending = nil
        defer { file.close() }
        _ = try attempt(pendingPath) { try file.commit() }
        files.tree.forget()
    }
}
