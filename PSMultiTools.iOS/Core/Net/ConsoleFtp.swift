import Foundation

/// Address and login of an FTP server on a console.
struct FtpAddress: Hashable {
    var host: String
    var port: Int
    var user = "anonymous"
    var password = "anonymous"
}

/// A file or folder that could not be transferred.
struct FtpFailure: Hashable {
    let path: String
    let reason: String
}

/// What a folder transfer has done.
struct FtpFolderResult: Equatable {
    let files: Int
    let bytes: Int
    let skipped: Int
    let failures: [FtpFailure]
}

/// Lets one job after the other use a connection, in the order in which they have asked. A long transfer asks again for every file, so others get their turn in between.
private final class FtpGate {
    private let condition = NSCondition()
    private var isBusy = false
    private var waiting: [Int] = []
    private var last = 0

    /// Waits until other jobs have finished with the connection. Such a job can take long, so the wait ends when this one is cancelled.
    func locked<R>(_ operation: Operation, _ block: () throws -> R) throws -> R {
        try enter(operation)
        defer { leave() }
        return try block()
    }

    private func enter(_ operation: Operation) throws {
        condition.lock()
        defer { condition.unlock() }
        last += 1
        let ticket = last
        waiting.append(ticket)
        defer { waiting.removeAll { $0 == ticket } }
        while isBusy || waiting[0] != ticket {
            condition.wait(until: Date(timeIntervalSinceNow: 0.1))
            do {
                try operation.throwIfCancelled()
            } catch {
                condition.broadcast()
                throw error
            }
        }
        isBusy = true
    }

    /// False when another job uses the connection.
    func tryEnter() -> Bool {
        condition.lock()
        defer { condition.unlock() }
        if isBusy || !waiting.isEmpty { return false }
        isBusy = true
        return true
    }

    func leave() {
        condition.lock()
        isBusy = false
        condition.broadcast()
        condition.unlock()
    }
}

/// The files that a folder has already. Every folder below it is only read once, because looking for thousands of single files takes long.
private final class PresentFiles {
    private let root: StorageFolder
    private var sizes: [String: [String: Int]] = [:]

    init(_ root: StorageFolder) { self.root = root }

    /// True when the drive takes "a" and "A" as the same name.
    var ignoresCase: Bool {
        let place = (root as? DiskFolder).map { URL(fileURLWithPath: $0.path, isDirectory: true) }
        return (try? place?.resourceValues(forKeys: [.volumeSupportsCaseSensitiveNamesKey]).volumeSupportsCaseSensitiveNames) != true
    }

    /// The size of the file at a path, nil when it is missing.
    func sizeOf(_ path: String) throws -> Int? {
        let folder = path.substringBeforeLast("/", "")
        let name = path.substringAfterLast("/")
        if sizes[folder] == nil {
            var found: [String: Int] = [:]
            for case let file as StorageFile in try (root.at(folder) as? StorageFolder)?.list() ?? [] {
                let size = file.size
                found[file.name] = size
                // No name has a slash, so this only stands for a name that is written in another case.
                found["/" + file.name.lowercased()] = size
            }
            sizes[folder] = found
        }
        return sizes[folder]?[name] ?? sizes[folder]?["/" + name.lowercased()]
    }
}

/// An error of the device. It carries no cause, because that would look like a lost connection and start the transfer again.
private final class LocalError: UserException, @unchecked Sendable {}

/// FTP connection to a console. Plain FTP, passive, UTF-8. Commands of several callers run one after the other.
/// Works with ftpsrv, etaHEN, FTPS5, GoldHEN and webMAN MOD: it only uses commands that all of them know, and it asks for sizes
/// with a folder list, because some of these servers answer SIZE in a wrong format.
final class ConsoleFtp: Closeable, @unchecked Sendable {
    private struct State {
        var control: FtpControl?
        var isClosed = false
    }

    private static let bufferSize = 1 << 18
    private static let mostAttempts = 4
    private static let deepest = 60

    private let address: FtpAddress
    private let gate = FtpGate()
    private let state = Atomic(State())

    private init(_ address: FtpAddress) { self.address = address }

    var host: String { address.host }

    var port: Int { address.port }

    // MARK: Reading

    /// Files and folders of a folder, folders first, sorted by name. Fails when the folder does not exist.
    func list(_ folder: String, _ operation: Operation, withRights: Bool = false) throws -> [FtpEntry] {
        let entries = try run(t("{0} could not be listed.", folder), operation) { try list($0, RemotePath.clean(folder), operation, withRights: withRights) }
        return Self.sorted(entries)
    }

    /// The entry of a path, or nil when it does not exist.
    func find(_ path: String, _ operation: Operation) throws -> FtpEntry? {
        try run(t("{0} could not be checked.", path), operation) { try find($0, RemotePath.clean(path), operation) }
    }

    func exists(_ path: String, _ operation: Operation) throws -> Bool { try find(path, operation) != nil }

    /// A small file in memory, or nil when it does not exist.
    func read(_ path: String, _ operation: Operation, maxSize: Int = 32 << 20) throws -> [UInt8]? {
        let full = RemotePath.clean(path)
        return try run(t("{0} could not be read.", full), operation) { control in
            var data: [UInt8] = []
            do {
                try receive(control, full, 0, operation) { buffer, count in
                    data.append(contentsOf: UnsafeRawBufferPointer(start: buffer, count: count))
                    if data.count > maxSize { throw UserException(t("{0} is larger than {1}.", full, ByteSize.format(maxSize))) }
                }
                return data
            } catch let error as FtpRefusal {
                if !error.isFinal || error.reply.code < 500 { throw error }
                if try error.saysMissing || find(control, full, operation) == nil { return nil }
                throw error
            }
        }
    }

    /// All files and folders below a folder. Folders come before their content.
    func listTree(_ folder: String, _ operation: Operation, filter: (FtpEntry) throws -> Bool = { _ in true }) throws -> [FtpEntry] {
        let root = RemotePath.clean(folder)
        var found: [FtpEntry] = []
        try operation.begin(t("Reading {0}", root))

        func read(_ path: String, _ depth: Int) throws {
            for entry in try list(path, operation) {
                if try !filter(entry) { continue }
                found.append(entry)
                if found.count % 200 == 0 { try operation.begin(Texts.listOf([t("Reading {0}", root), Counts.entries(found.count)])) }
                if !entry.isFolder || entry.isLink { continue }
                // Links that point to a parent folder would never end.
                if depth >= Self.deepest { operation.log(t("{0} is nested too deeply and was left out.", entry.path)) } else { try read(entry.path, depth + 1) }
            }
        }
        try read(root, 0)
        return found
    }

    // MARK: Transfers

    /// Writes a small file directly under its name, so an existing file keeps its owner and permissions. Creates missing folders and checks the size afterwards.
    func write(_ path: String, _ data: [UInt8], _ operation: Operation) throws {
        let full = RemotePath.clean(path)
        try run(t("{0} could not be written.", full), operation) { control in
            try storeWithFolder(control, full, MemorySource(data), operation) { _ in }
            try checkSize(control, full, data.count, Self.isSelf(data), operation)
        }
    }

    /// Downloads one file into a folder. A broken connection is continued where it stopped.
    @discardableResult
    func downloadFile(_ remote: String, _ folder: StorageFolder, _ name: String, _ operation: Operation) throws -> StorageFile {
        guard let entry = try find(remote, operation) else { throw UserException(t("{0} does not exist on the console.", remote)) }
        if entry.isFolder { throw UserException(t("{0} is a folder, not a file.", remote)) }
        try operation.report(0, max(1, entry.size), text: t("Downloading {0}", entry.name))
        try folder.requireSpace(entry.size)
        let file = try download(entry, folder.create(name), TransferStatus(operation: operation, total: entry.size), entry.name)
        try operation.report(1, 1)
        return file
    }

    /// Downloads the content of a folder. All files are tried. Files that failed end up in the result when `keepGoing` is set, otherwise an error names them at the end.
    /// Links are left out.
    /// - Parameters:
    ///   - skipComplete: Leaves out files that exist already with the same size, to continue an earlier download.
    ///   - filter: Returns false for files and folders to leave out.
    @discardableResult
    func downloadFolder(
        _ remote: String, _ target: StorageFolder, _ operation: Operation, keepGoing: Bool = false, skipComplete: Bool = false,
        filter: (FtpEntry) throws -> Bool = { _ in true }
    ) throws -> FtpFolderResult {
        let root = RemotePath.clean(remote)
        let entries = try listTree(root, operation, filter: filter)
        for link in entries where link.isLink { operation.log(t("{0} is a link and was left out.", link.path)) }
        let files = entries.filter { !$0.isFolder && !$0.isLink }
        let present = PresentFiles(target)
        let wanted = try files.map { try FileNames.partsInside(RemotePath.relative(root, $0.path)).joined(separator: "/") }
        let paths = FileNames.distinct(wanted, ignoresCase: present.ignoresCase)
        let isComplete = try zip(files, paths).map { try skipComplete && present.sizeOf($1) == $0.size }
        try target.requireSpace(zip(files, isComplete).reduce(0) { $0 + ($1.1 ? 0 : $1.0.size) })
        let writer = FolderWriter(target)
        for folder in entries where folder.isFolder {
            try operation.throwIfCancelled()
            try writer.folder(RemotePath.relative(root, folder.path))
        }

        let status = TransferStatus(operation: operation, total: files.reduce(0) { $0 + $1.size })
        var failures: [FtpFailure] = []
        var copied = 0
        var count = 0
        var skipped = 0
        for (i, file) in files.enumerated() {
            try operation.throwIfCancelled()
            if isComplete[i] {
                skipped += 1
                try status.skip(file.size)
                continue
            }
            let folder = try writer.folder(paths[i].substringBeforeLast("/", ""))
            let before = status.done
            do {
                try download(file, Self.saving { try folder.create(paths[i].substringAfterLast("/")) }, status, t("{0} ({1} of {2})", file.name, i + 1, files.count))
                count += 1
                copied += file.size
            } catch let error as UserException {
                if try !isAlive(operation) { throw error }
                failures.append(FtpFailure(path: file.path, reason: error.message))
                operation.log(Texts.titled(file.path, error.message))
            }
            status.done = before + file.size
        }
        if !failures.isEmpty && !keepGoing {
            let text = t(failures.count, "{0} of {1} files could not be downloaded.", "{0} of {1} files could not be downloaded.", failures.count, files.count)
            throw UserException(Self.summary(failures, text))
        }
        try operation.report(1, 1)
        return FtpFolderResult(files: count, bytes: copied, skipped: skipped, failures: failures)
    }

    /// Uploads one file. While it runs the data is in "name.part", so an existing file is only replaced by a complete one. Creates missing folders.
    func uploadFile(_ source: RandomSource, _ remote: String, _ operation: Operation) throws {
        let path = RemotePath.clean(remote)
        let name = RemotePath.nameOf(path)
        try operation.report(0, max(1, source.size), text: t("Uploading {0}", name))
        try upload(source, path, TransferStatus(operation: operation, total: source.size), name)
        try operation.report(1, 1)
    }

    /// Uploads the content of a folder into a folder on the console, which is created when it is missing. Existing files are replaced.
    @discardableResult
    func uploadFolder(_ local: StorageFolder, _ remote: String, _ operation: Operation, keepGoing: Bool = false) throws -> FtpFolderResult {
        let root = RemotePath.clean(remote)
        try operation.begin(t("Reading {0}", local.name))
        let entries = try local.walk(operation)
        try createFolder(root, operation)
        for (path, entry) in entries where entry is StorageFolder { try createFolder(RemotePath.combine(root, path), operation) }
        let files = entries.compactMap { path, entry in (entry as? StorageFile).map { (target: RemotePath.combine(root, path), file: $0, size: $0.size) } }

        let status = TransferStatus(operation: operation, total: files.reduce(0) { $0 + $1.size })
        var failures: [FtpFailure] = []
        var copied = 0
        for (i, item) in files.enumerated() {
            try operation.throwIfCancelled()
            let before = status.done
            do {
                let source: RandomSource
                do {
                    source = try item.file.open()
                } catch let error as IOException {
                    throw UserException(t("{0} could not be read. {1}", item.file.name, describe(error)), cause: error)
                }
                defer { source.close() }
                try upload(source, item.target, status, t("{0} ({1} of {2})", item.file.name, i + 1, files.count))
                copied += item.size
            } catch let error as UserException {
                if try !isAlive(operation) { throw error }
                failures.append(FtpFailure(path: item.target, reason: error.message))
                operation.log(Texts.titled(item.target, error.message))
            }
            status.done = before + item.size
        }
        if !failures.isEmpty && !keepGoing {
            let text = t(failures.count, "{0} of {1} files could not be uploaded.", "{0} of {1} files could not be uploaded.", failures.count, files.count)
            throw UserException(Self.summary(failures, text))
        }
        try operation.report(1, 1)
        return FtpFolderResult(files: files.count - failures.count, bytes: copied, skipped: 0, failures: failures)
    }

    // MARK: Changes

    /// Creates a folder with all missing parents. An existing folder is fine.
    func createFolder(_ path: String, _ operation: Operation) throws {
        try run(t("The folder {0} could not be created.", path), operation) { try createFolder($0, RemotePath.clean(path), operation) }
    }

    /// Renames or moves a file or folder. An existing file with the new name is replaced.
    func rename(_ from: String, _ to: String, _ operation: Operation) throws {
        let source = RemotePath.clean(from)
        let target = RemotePath.clean(to)
        let isDone: (FtpControl) throws -> Bool = { [self] in try find($0, source, operation) == nil && find($0, target, operation) != nil }
        try change(t("{0} could not be renamed.", from), operation, isDone) { try rename($0, source, target, operation) }
    }

    func deleteFile(_ path: String, _ operation: Operation) throws {
        let full = RemotePath.clean(path)
        try change(t("{0} could not be deleted.", path), operation, { try find($0, full, operation) == nil }) { try $0.command("DELE \(full)") }
    }

    /// Deletes a folder with everything in it. Links are removed, the files behind them stay.
    func deleteFolder(_ path: String, _ operation: Operation) throws {
        let root = RemotePath.clean(path)
        if root == "/" { throw UserException(t("The root folder of the console cannot be deleted.")) }
        try operation.begin(t("Deleting {0}", RemotePath.nameOf(root)))
        var count = 0

        func delete(_ folder: String, _ depth: Int) throws {
            // The servers list a link to a folder like a real folder. DELE removes such a link and fails for a folder with content, so nothing behind a link is touched.
            var isGone = false
            func isMissing(_ control: FtpControl) throws -> Bool {
                isGone = try find(control, folder, operation) == nil
                return isGone
            }
            try change(t("{0} could not be deleted.", folder), operation, isMissing) { isGone = try $0.attempt("DELE \(folder)") }
            if isGone { return }
            if depth > Self.deepest { throw UserException(t("{0} is nested too deeply.", folder)) }
            for entry in try list(folder, operation) {
                if entry.isFolder {
                    try delete(entry.path, depth + 1)
                    continue
                }
                try deleteFile(entry.path, operation)
                count += 1
                if count % 10 == 0 { try operation.begin(t(count, "Deleting {0}, {1} file deleted", "Deleting {0}, {1} files deleted", RemotePath.nameOf(root), count)) }
            }
            try change(t("{0} could not be deleted.", folder), operation, { try find($0, folder, operation) == nil }) { try $0.command("RMD \(folder)") }
        }
        try delete(root, 0)
    }

    /// Sends a raw command such as "SITE CHMOD 755 /data/x" and returns the text of the answer. Fails when the console refuses it.
    @discardableResult
    func sendCommand(_ command: String, _ operation: Operation) throws -> String {
        try run(t("The console refused the command {0}.", command.substringBefore(" ")), operation) { try $0.command(command, timeout: FtpControl.slowTime).text }
    }

    /// Sends a raw command. The first value tells whether the console accepted it.
    @discardableResult
    func tryCommand(_ command: String, _ operation: Operation) throws -> (isAccepted: Bool, text: String) {
        try run(t("The command failed."), operation) {
            let reply = try $0.execute(command, timeout: FtpControl.slowTime)
            return (reply.isSuccess, reply.text)
        }
    }

    // MARK: The connection

    /// Connects and logs in.
    static func connect(_ address: FtpAddress, _ operation: Operation) throws -> ConsoleFtp {
        var address = address
        address.host = address.host.trim()
        let connection = ConsoleFtp(address)
        try connection.gate.locked(operation) { _ = try connection.open(operation) }
        return connection
    }

    /// Connects to the first FTP server that answers: the port of the settings, then the usual ports 2121 (ftpsrv, GoldHEN) and 1337 (etaHEN, FTPS5).
    static func connectToAny(_ address: FtpAddress, _ operation: Operation) throws -> ConsoleFtp {
        let target = try Connections.resolve(address.host)
        try Connections.requirePermission.value?()
        let ports = [address.port, 2121, 1337].filter(HostNames.isValidPort).distinct()
        // All ports are asked at once. As soon as the first one of the list answers, the others do not matter.
        let answers = ports.map { port in
            let isDone = CountDown()
            let isOpen = Atomic(false)
            startThread("FTP port") {
                isOpen.value = Connections.isOpen(target, port, 3000)
                isDone.countDown()
            }
            return (port: port, isDone: isDone, isOpen: isOpen)
        }
        for answer in answers {
            try operation.watch(answer.isDone) { $0.wait() }
            try operation.throwIfCancelled()
            if !answer.isOpen.value { continue }
            var found = address
            found.port = answer.port
            return try connect(found, operation)
        }
        throw UserException(t(
            "No FTP server answers at {0}, ports {1}. Start the FTP payload on the console and check the address.", address.host.trim(), Texts.listOf(ports.map { String($0) })
        ))
    }

    /// Tells a lost connection from an error with one file. Tries to connect again first.
    func isAlive(_ operation: Operation) throws -> Bool {
        do {
            try run("", operation) { try $0.attempt("NOOP") }
            return true
        } catch is UserException {
            return false
        }
    }

    func close() {
        let old = state.run { state in
            state.isClosed = true
            defer { state.control = nil }
            return state.control
        }
        guard let old else { return }
        // A job that still uses the connection ends with an error.
        if gate.tryEnter() {
            // A console that was switched off must not hold up the page.
            quietly { _ = try old.execute("QUIT", timeout: 800) }
            gate.leave()
        }
        old.close()
    }

    private func open(_ operation: Operation) throws -> FtpControl {
        drop()
        do {
            let fresh = FtpControl(socket: try operation.connect(host, port, timeout: 5000))
            let isClosed = state.run { state in
                if !state.isClosed { state.control = fresh }
                return state.isClosed
            }
            if isClosed { throw SocketException("The connection is closed.") }
            try operation.watch(fresh) { try $0.login(address.user.isEmpty ? "anonymous" : address.user, address.password) }
            return fresh
        } catch let error as IOException {
            drop()
            try operation.throwIfCancelled()
            throw UserException(t("No connection to {0}:{1}. Start the FTP payload on the console and check the address.", host, port), cause: error)
        } catch {
            drop()
            throw error
        }
    }

    private func drop() {
        let old = state.run { state in
            defer { state.control = nil }
            return state.control
        }
        old?.close()
    }

    private var lostText: String { t("The connection to {0}:{1} was lost.", host, port) }

    /// Runs one command. Lost connections are opened again and the command is repeated once. After every other error than a refusal by the server
    /// the connection is dropped, because answers of the interrupted command may still be on the way.
    @discardableResult
    private func run<R>(_ failure: String, _ operation: Operation, repeats: Bool = true, _ command: (FtpControl) throws -> R) throws -> R {
        try gate.locked(operation) {
            var attempt = 1
            while true {
                let state = state.value
                if state.isClosed { throw UserException(lostText) }
                let control = try state.control ?? open(operation)
                do {
                    return try operation.watch(control, command)
                } catch let error as IOException {
                    if let refusal = error as? FtpRefusal, refusal.isFinal {
                        throw UserException(Texts.sentences(failure, t("The console answered: {0}", "\(refusal.reply.code) \(refusal.reply.text)".trim())), cause: refusal)
                    }
                    drop()
                    if !repeats || attempt > 1 { throw UserException(Texts.sentences(failure, lostText), cause: error) }
                } catch {
                    drop()
                    throw error
                }
                attempt += 1
            }
        }
    }

    /// Runs a command that changes something. A connection is often lost while the answer is on its way, so before the command is repeated
    /// `isDone` checks whether the console has done it already.
    private func change<R>(_ failure: String, _ operation: Operation, _ isDone: (FtpControl) throws -> Bool, _ command: (FtpControl) throws -> R) throws {
        var isRepeated = false
        try run(failure, operation) { control in
            let skip = try isRepeated && isDone(control)
            isRepeated = true
            if !skip { _ = try command(control) }
        }
    }

    // MARK: Lists

    private static func sorted(_ entries: [FtpEntry]) -> [FtpEntry] {
        let keys = entries.map { Array($0.name.lowercased().utf16) }
        return entries.indices.sorted { a, b in
            if entries[a].isFolder != entries[b].isFolder { return entries[a].isFolder }
            if keys[a] == keys[b] { return a < b }
            return keys[a].lexicographicallyPrecedes(keys[b])
        }.map { entries[$0] }
    }

    private func list(_ control: FtpControl, _ folder: String, _ operation: Operation, withRights: Bool = false) throws -> [FtpEntry] {
        // ftpsrv 0.23 ignores the folder in "MLSD folder" and lists the current one. Changing the current folder first works with all servers.
        try control.command("CWD \(folder)")
        guard control.hasMlsd else { return try listWithRights(control, folder, operation) }
        let entries: [FtpEntry]
        do {
            entries = try readList(control, "MLSD", operation).compactMap { FtpList.parseMlsd(folder, $0) }
        } catch let error as FtpRefusal where [500, 501, 502, 504].contains(error.reply.code) {
            return try listWithRights(control, folder, operation)
        }
        if !withRights || entries.contains(where: { $0.mode != nil }) || entries.isEmpty { return entries }
        // ftpsrv sends exact times with MLSD, but permissions and owners only with LIST, which has no years.
        let rights = Dictionary(try listWithRights(control, folder, operation).map { (Array($0.name.utf8), $0) }, uniquingKeysWith: { $1 })
        return entries.map { entry in
            guard let other = rights[Array(entry.name.utf8)] else { return entry }
            var entry = entry
            entry.mode = other.mode
            entry.owner = other.owner
            return entry
        }
    }

    private func listWithRights(_ control: FtpControl, _ folder: String, _ operation: Operation) throws -> [FtpEntry] {
        let now = currentTime
        return try readList(control, "LIST", operation).compactMap { FtpList.parseUnix(folder, $0, now: now) }
    }

    private func readList(_ control: FtpControl, _ command: String, _ operation: Operation) throws -> [String] {
        var text: [UInt8] = []
        try transfer(control, command, operation) { data in
            var buffer = bytes(1 << 14)
            while true {
                let read = try data.input.read(&buffer)
                if read < 0 { break }
                text += buffer[0..<read]
            }
        }
        return text.split(separator: 10).map { line in String(decoding: line.last == 13 ? line.dropLast() : line, as: UTF8.self) }.filter { !$0.isEmpty }
    }

    /// Compares the bytes. Swift takes two names as equal when they only differ in how an accent is written, but the file systems of the consoles do not.
    private static func isSame(_ a: String, _ b: String) -> Bool { a.utf8.elementsEqual(b.utf8) }

    private func find(_ control: FtpControl, _ path: String, _ operation: Operation) throws -> FtpEntry? {
        if path == "/" { return FtpEntry(path: "/", name: "/", isFolder: true) }
        do {
            return try list(control, RemotePath.folderOf(path), operation).first { Self.isSame($0.path, path) }
        } catch let error as FtpRefusal where error.isFinal {
            return nil
        }
    }

    // MARK: Commands with several steps

    private func createFolder(_ control: FtpControl, _ path: String, _ operation: Operation) throws {
        if path == "/" { return }
        do {
            try control.command("MKD \(path)")
            return
        } catch let error as FtpRefusal {
            if !error.isFinal { throw error }
            if let existing = try find(control, path, operation) {
                if existing.isFolder || existing.isLink { return }
                throw UserException(t("{0} is a file, not a folder.", path))
            }
            let parent = RemotePath.folderOf(path)
            if try find(control, parent, operation) != nil { throw error }
            try createFolder(control, parent, operation)
        }
        try control.command("MKD \(path)")
    }

    private func rename(_ connection: FtpControl, _ from: String, _ to: String, _ operation: Operation) throws {
        try connection.command("RNFR \(from)")
        if try connection.attempt("RNTO \(to)") { return }
        // Some file systems do not replace an existing file while they rename. FTPS5 also sends a second answer after the error, so a new connection is needed.
        try operation.watch(open(operation)) { control in
            let target = try find(control, to, operation)
            let source = try find(control, from, operation)
            if target?.isFolder != false || source?.isFolder != false {
                throw UserException(t("{0} could not be renamed to {1}. The console refused it.", from, RemotePath.nameOf(to)))
            }
            try control.command("DELE \(to)")
            try control.command("RNFR \(from)")
            try control.command("RNTO \(to)")
        }
    }

    // MARK: Data connections

    /// Reads a file from an offset to its end and passes each block on.
    private func receive(_ control: FtpControl, _ path: String, _ offset: Int, _ operation: Operation, _ onData: (UnsafeRawPointer, Int) throws -> Void) throws {
        // ftpsrv decrypts system files before it answers.
        try transfer(control, "RETR \(path)", operation, offset: offset) { data in
            let buffer = UnsafeMutableRawPointer.allocate(byteCount: Self.bufferSize, alignment: 16)
            defer { buffer.deallocate() }
            while true {
                let read = try data.read(buffer, Self.bufferSize)
                if read < 0 { break }
                try onData(buffer, read)
            }
        }
    }

    private func store(_ control: FtpControl, _ path: String, _ source: RandomSource, _ offset: Int, _ operation: Operation, _ onData: (Int) throws -> Void) throws {
        try transfer(control, (offset > 0 ? "APPE " : "STOR ") + path, operation) { data in
            // A console with a slow drive can take its time before it accepts more data.
            data.timeout = 0
            let buffer = UnsafeMutableRawPointer.allocate(byteCount: Self.bufferSize, alignment: 16)
            defer { buffer.deallocate() }
            var position = offset
            while position < source.size {
                let read: Int
                do {
                    read = try source.read(position, buffer, Self.bufferSize)
                } catch let error as IOException {
                    throw LocalError(Texts.sentences(t("The file could not be read."), describe(error)))
                }
                if read <= 0 { break }
                try data.write(buffer, read)
                position += read
                try onData(read)
            }
        }
    }

    /// Opens a data connection, moves the data and reads the final answer.
    private func transfer(_ control: FtpControl, _ command: String, _ operation: Operation, offset: Int = 0, _ move: (TcpSocket) throws -> Void) throws {
        try FtpControl.checkText(command)
        let data = try control.openData(operation)
        data.timeout = FtpControl.dataTime
        var isOpen = false
        do {
            try operation.guarded(data) { data in
                if offset > 0 { try control.command("REST \(offset)") }
                let reply = try control.execute(command, timeout: FtpControl.slowTime)
                if !(100...299).contains(reply.code) { throw FtpRefusal(reply: reply) }
                isOpen = true
                try move(data)
                // Some servers only notice the end of an upload when the connection is closed.
                data.close()
                if reply.code >= 200 { return }
                let end = try control.readReply(FtpControl.slowTime)
                if !end.isSuccess { throw FtpRefusal(reply: end) }
            }
        } catch let error as IOException {
            if !isOpen || error is FtpRefusal { throw error }
            try operation.throwIfCancelled()
            // The console often gives a reason, for example that its disk is full.
            if let late = try? control.readReply(FtpControl.brokenTime), late.code >= 400 { throw FtpRefusal(reply: late) }
            throw error
        }
    }

    /// Stores a file and creates its folder when the first attempt is refused.
    private func storeWithFolder(_ control: FtpControl, _ path: String, _ source: RandomSource, _ operation: Operation, _ onData: (Int) throws -> Void) throws {
        var isStarted = false
        do {
            return try store(control, path, source, 0, operation) {
                isStarted = true
                try onData($0)
            }
        } catch let error as FtpRefusal {
            if !error.isFinal || isStarted { throw error }
            let folder = RemotePath.folderOf(path)
            if try find(control, folder, operation) != nil { throw error }
            try createFolder(control, folder, operation)
        }
        try store(control, path, source, 0, operation, onData)
    }

    private func checkSize(_ control: FtpControl, _ path: String, _ size: Int, _ isSelf: Bool, _ operation: Operation) throws {
        // ftpsrv lists signed programs with the size of the program inside.
        if isSelf { return }
        guard let entry = try find(control, path, operation) else { throw UserException(t("{0} is missing after the upload.", path)) }
        if entry.size != size { throw UserException(t("Only {0} of {1} bytes of {2} arrived. Check the free space on the console.", entry.size, size, entry.name)) }
    }

    /// True when a lost connection was the reason, so another attempt can help.
    private static func canRepeat(_ error: UserException, _ offset: Int) -> Bool {
        guard let cause = error.cause as? IOException else { return false }
        return (cause as? FtpRefusal)?.isFinal != true || offset > 0
    }

    @discardableResult
    private func download(_ file: FtpEntry, _ output: PendingFile, _ status: TransferStatus, _ label: String) throws -> StorageFile {
        defer { output.close() }
        let operation = status.operation
        let start = status.done
        var position = 0
        var attempt = 1
        while true {
            let before = position
            status.done = start + before
            do {
                try run(t("{0} could not be downloaded.", file.name), operation, repeats: false) { control in
                    try receive(control, file.path, before, operation) { buffer, count in
                        try Self.saving { try output.target.write(position, buffer, count) }
                        position += count
                        try status.add(count, label)
                    }
                }
                break
            } catch let error as UserException {
                if attempt >= Self.mostAttempts || !Self.canRepeat(error, before) { throw error }
                // FTPS5 does not know REST and refuses to continue, so the file starts again.
                if (error.cause as? FtpRefusal)?.isFinal == true { position = 0 } else if position > before { attempt = 1 }
                try operation.sleep(400 * attempt)
                attempt += 1
            }
        }
        try Self.saving { try output.target.truncate(position) }
        // Files that change and system files that are decrypted while they are sent have another size than the list says.
        if position != file.size && file.size > 0 { operation.log(t("{0}: {1} bytes received, {2} bytes listed.", file.path, position, file.size)) }
        return try Self.saving { try output.commit() }
    }

    private func upload(_ source: RandomSource, _ remote: String, _ status: TransferStatus, _ label: String) throws {
        let operation = status.operation
        let isSelf: Bool
        do {
            isSelf = Self.isSelf(try source.readUpTo(0, 4))
        } catch let error as IOException {
            throw LocalError(Texts.sentences(t("The file could not be read."), describe(error)))
        }
        let name = RemotePath.nameOf(remote)
        let part = RemotePath.combine(RemotePath.folderOf(remote), (name.utf8.count <= 245 ? name : String(DispatchTime.now().uptimeNanoseconds, radix: 36)) + ".part")
        let start = status.done
        do {
            var offset = 0
            var attempt = 1
            while true {
                let before = offset
                var sent = before
                status.done = start + before
                do {
                    try run(t("{0} could not be uploaded.", name), operation, repeats: false) { control in
                        func count(_ bytes: Int) throws {
                            sent += bytes
                            try status.add(bytes, label)
                        }
                        if before > 0 { try store(control, part, source, before, operation, count) } else { try storeWithFolder(control, part, source, operation, count) }
                        try checkSize(control, part, source.size, isSelf, operation)
                    }
                    break
                } catch let error as UserException {
                    if attempt >= Self.mostAttempts || !Self.canRepeat(error, before) { throw error }
                    try operation.sleep(400 * attempt)
                    // What the console has stored is kept. Servers without APPE start again.
                    let restarts = isSelf || (error.cause as? FtpRefusal)?.isFinal == true
                    let stored = restarts ? 0 : try find(part, operation)?.size ?? 0
                    offset = stored > 0 && stored <= sent ? stored : 0
                    attempt = offset > before ? 2 : attempt + 1
                }
            }
            try rename(part, remote, operation)
        } catch {
            removeQuietly(part)
            throw error
        }
    }

    /// Deletes a partial file after an error or a cancelled upload. A console that hangs must not hold up the page.
    private func removeQuietly(_ path: String) {
        let operation = Operation()
        let limit = DispatchWorkItem { operation.cancel() }
        DispatchQueue.global().asyncAfter(deadline: .now() + 6, execute: limit)
        quietly { try run("", operation, repeats: false) { try $0.attempt("DELE \(path)") } }
        limit.cancel()
    }

    private static func summary(_ failures: [FtpFailure], _ text: String) -> String {
        Texts.sentences(text, Texts.firstOf(failures.map(\.path), most: 6) + ".", failures.first?.reason)
    }

    private static func saving<R>(_ block: () throws -> R) throws -> R {
        do {
            return try block()
        } catch let error as IOException {
            throw LocalError(Texts.sentences(t("The file could not be saved."), describe(error)))
        }
    }

    /// True for the beginning of a signed program.
    static func isSelf(_ head: [UInt8]) -> Bool { head.count >= 4 && (head.u32be(0) == 0x4F15_3D1D || head.u32be(0) == 0x5414_F5EE) }
}
