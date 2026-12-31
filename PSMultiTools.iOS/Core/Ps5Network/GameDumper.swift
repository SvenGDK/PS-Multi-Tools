import Foundation

/// What can be copied from a PS5.
enum DumpSource: CaseIterable, Hashable {
    case gameAndMetadata, game, metadata, disc, folder, programs, libraries

    var label: String {
        switch self {
        case .gameAndMetadata: t("Running game with its metadata")
        case .game: t("Running game")
        case .metadata: t("Only the metadata of the running game")
        case .disc: t("Game disc")
        case .folder: t("Custom folder")
        case .programs: t("Decrypted programs of the running game")
        case .libraries: t("System libraries")
        }
    }

    var help: String {
        switch self {
        case .gameAndMetadata: t("The game has to be open on the PS5. It is found automatically. Trophies, pictures and data of the console are copied into sce_sys.")
        case .game: t("The game has to be open on the PS5. It is found automatically.")
        case .metadata: t("Trophies, pictures and data that the console keeps for the game, in the folder sce_sys.")
        case .disc: t("Everything below /mnt/disc.")
        case .folder: t("Any folder of the PS5 with all its subfolders.")
        case .programs: t("Needs a SELF dumper payload that sends its archive over the network. Saved as self-dump.tar.")
        case .libraries:
            t("All .sprx, .sbin and .self files of /system/common/lib and /system/priv/lib. The ftpsrv payload decrypts them. If the console crashes, start again: complete files are left out.")
        }
    }

    /// True when the user can choose whether files that are complete are left out.
    var canContinue: Bool { self != .metadata && self != .programs && self != .libraries }
}

/// A copy from a PS5 to this device.
struct DumpJob {
    let source: DumpSource
    let address: FtpAddress
    /// Folder on the console for ``DumpSource/folder``.
    let folder: String
    /// The folder that the user has chosen. Nil creates a new one below "Dumps" in `output`.
    let target: StorageFolder?
    /// The folder of the app for results.
    let output: StorageFolder
    /// Continues a copy that was interrupted. Files with the same size are not copied again.
    let skipsComplete: Bool
    /// Port of the SELF dumper payload for ``DumpSource/programs``.
    let programPort: Int

    init(source: DumpSource, address: FtpAddress, folder: String = "/data", target: StorageFolder? = nil, output: StorageFolder, skipsComplete: Bool = false,
         programPort: Int = GameDumper.programPort) {
        self.source = source
        self.address = address
        self.folder = folder
        self.target = target
        self.output = output
        self.skipsComplete = skipsComplete
        self.programPort = programPort
    }

    private var isContinued: Bool { skipsComplete && source.canContinue }

    /// Question before ``run(_:)``, nil when no file can be replaced.
    func question() throws -> String? {
        guard let target, !isContinued, source != .libraries, try !target.list().isEmpty else { return nil }
        return t("{0} already contains files. Files with the same name are replaced.", target.location)
    }

    /// Copies everything. The folder or file with the result is in ``Outcome/files``.
    func run(_ operation: Operation) throws -> Outcome {
        if source == .programs {
            let (file, isComplete) = try GameDumper.receivePrograms(address.host, targetFor("Programs"), operation, port: programPort)
            let size = ByteSize.format(file.size)
            if isComplete { return Outcome(message: t("{0} was saved ({1}).", file.name, size), files: [file]) }
            let text = t("The connection was lost before the archive was complete. The received part was saved as {0} ({1}).", file.name, size)
            return Outcome(message: text, state: .warning, files: [file])
        }
        return try use(ConsoleFtp.connect(address, operation)) { ftp in
            let to: StorageFolder
            let result: DumpResult
            switch source {
            case .game, .gameAndMetadata, .metadata:
                let game = try GameDumper.findRunningGame(ftp, operation)
                to = try targetFor(game.folder)
                result = source == .metadata
                    ? try GameDumper.dumpMetadata(ftp, game, to, operation) : try GameDumper.dumpGame(ftp, game, to, source == .gameAndMetadata, skipsComplete, operation)
            case .disc:
                to = try targetFor("Disc")
                result = try GameDumper.dumpDisc(ftp, to, skipsComplete, operation)
            case .folder:
                let remote = RemotePath.clean(folder.trim())
                to = try targetFor(RemotePath.nameOf(remote).nilIfEmpty ?? "PS5")
                result = try GameDumper.dumpFolder(ftp, remote, to, skipsComplete, operation)
            case .libraries, .programs:
                to = try targetFor("System libraries", isNew: false)
                result = try SystemLibraries.download(ftp, to, operation)
            }
            var outcome = result.toOutcome()
            outcome.files = [to]
            return outcome
        }
    }

    /// The chosen folder, or one below "Dumps".
    private func targetFor(_ name: String, isNew: Bool = true) throws -> StorageFolder {
        if let target { return target }
        let dumps = try output.folder("Dumps")
        let clean = FileNames.clean(name)
        return try dumps.folder(isNew && !isContinued ? dumps.uniqueName(clean, isFolder: true) : clean)
    }
}

/// The mounted folder of a running game, for example "PPSA01650-app0", and its title ID.
struct RunningGame: Hashable {
    let folder: String
    let titleId: String
}

/// Copies games, discs and folders from a PS5 over FTP. The console shows a running game decrypted, so the game has to be open.
enum GameDumper {
    static let mountFolder = "/mnt/sandbox/pfsmnt"
    static let discFolder = "/mnt/disc"
    static let programPort = 9023
    private static let archive = "self-dump.tar"
    private static let longestPause = 180_000
    private static let trophyId = Pattern("NPWR[0-9]{5}_[0-9]{2}")

    static func findRunningGame(_ ftp: ConsoleFtp, _ operation: Operation) throws -> RunningGame {
        let games = try ftp.list(mountFolder, operation).filter { $0.isFolder && $0.name.hasSuffix("app0") }.map(\.name)
        guard let game = games.first else { throw UserException(t("No running game was found. Start the game on the PS5 and leave it open.")) }
        operation.log(t("Running game: {0}", game))
        if games.count > 1 {
            operation.log(t("Also mounted: {0}. To dump one of them, enter {1}/{2} as the custom folder.", Texts.listOf(Array(games.dropFirst())), mountFolder, games[1]))
        }
        return RunningGame(folder: game, titleId: game.substringBefore("-"))
    }

    /// Copies a running game, and its trophies, pictures and data with `withMetadata`.
    static func dumpGame(_ ftp: ConsoleFtp, _ game: RunningGame, _ target: StorageFolder, _ withMetadata: Bool, _ skipsComplete: Bool, _ operation: Operation) throws -> DumpResult {
        let part = withMetadata ? operation.part(0, 0.97) : operation
        let result = DumpResult() + (try ftp.downloadFolder("\(mountFolder)/\(game.folder)", target, part, keepGoing: true, skipComplete: skipsComplete))
        if !withMetadata { return result }
        do {
            let more = try dumpMetadata(ftp, game, target, operation.part(0.97, 1))
            return DumpResult(
                files: result.files + more.files, bytes: result.bytes + more.bytes, skipped: result.skipped + more.skipped, failures: result.failures + more.failures,
                notes: result.notes + more.notes)
        } catch let error as UserException {
            return result.withNote(t("The metadata could not be copied. {0}", error.message))
        }
    }

    /// Copies only the data that the console keeps for a game into the folder "sce_sys".
    static func dumpMetadata(_ ftp: ConsoleFtp, _ game: RunningGame, _ target: StorageFolder, _ operation: Operation) throws -> DumpResult {
        let titleId = game.titleId
        let systemFolder = "/system_data/priv/appmeta/\(titleId)"
        let folders = try ["/user/appmeta/\(titleId)", systemFolder].filter { try ftp.exists($0, operation) }
        if folders.isEmpty { throw UserException(t("The console has no metadata for {0}.", titleId)) }

        let writer = FolderWriter(target)
        var result = DumpResult()

        // The names with 00 are the ones a package needs. A file of the game itself is not replaced.
        func save(_ remote: String, _ folder: String, _ name: String, _ otherName: String) throws {
            guard let entry = try ftp.find(remote, operation), !entry.isFolder else { return }
            let local = try writer.folder("sce_sys/\(folder)")
            let file = try ftp.downloadFile(remote, local, local.find(name) == nil ? name : otherName, operation)
            result.files += 1
            result.bytes += file.size
        }

        for id in findTrophyIds(try ftp.read("\(systemFolder)/trophy2/npbind.dat", operation)) {
            operation.log(t("Trophy ID: {0}", id))
            try save("/user/np_uds/nobackup/conf/\(id)/uds.ucp", "uds", "uds00.ucp", "uds.ucp")
            try save("/user/trophy2/nobackup/conf/\(id)/TROPHY.UCP", "trophy2", "trophy00.ucp", "TROPHY.UCP")
        }
        for folder in folders { result += try ftp.downloadFolder(folder, writer.folder("sce_sys"), operation, keepGoing: true) }
        return result
    }

    static func dumpDisc(_ ftp: ConsoleFtp, _ target: StorageFolder, _ skipsComplete: Bool, _ operation: Operation) throws -> DumpResult {
        if try ftp.list(discFolder, operation).isEmpty { throw UserException(t("There is no disc in the drive of the PS5.")) }
        return DumpResult() + (try ftp.downloadFolder(discFolder, target, operation, keepGoing: true, skipComplete: skipsComplete))
    }

    static func dumpFolder(_ ftp: ConsoleFtp, _ remote: String, _ target: StorageFolder, _ skipsComplete: Bool, _ operation: Operation) throws -> DumpResult {
        if try ftp.list(remote, operation).isEmpty { throw UserException(t("The folder {0} is empty.", remote)) }
        return DumpResult() + (try ftp.downloadFolder(remote, target, operation, keepGoing: true, skipComplete: skipsComplete))
    }

    /// Saves the TAR archive that a SELF dumper payload sends. When the connection breaks, the received part is kept under another name.
    /// - Returns: The file and whether it is complete.
    static func receivePrograms(_ host: String, _ folder: StorageFolder, _ operation: Operation, port: Int = programPort) throws -> (file: StorageFile, isComplete: Bool) {
        let name = host.trim()
        try operation.begin(t("Connecting to {0}:{1}", name, port))
        let socket: TcpSocket
        do {
            socket = try operation.connect(name, port)
        } catch let error as IOException {
            try operation.throwIfCancelled()
            throw UserException(t("No connection to {0}:{1}. Send a SELF dumper payload to the PS5 first.", name, port), cause: error)
        }
        return try operation.guarded(socket) { socket in
            socket.timeout = longestPause
            // An archive of an earlier dump is only replaced by a complete one.
            let pending = try folder.create(folder.uniqueName("self-dump (incomplete).tar"))
            defer { pending.close() }
            try operation.begin(t("Waiting for the first data"))
            let output = TargetOutput(pending.target)
            var buffer = bytes(1 << 18)
            var isBroken = false
            var total = 0
            var lastTotal = 0
            var lastTime = uptime
            while true {
                let read: Int
                do {
                    read = try buffer.withUnsafeMutableBytes { try socket.read($0.baseAddress!, $0.count) }
                } catch is IOException {
                    try operation.throwIfCancelled()
                    isBroken = true
                    break
                }
                if read < 0 { break }
                try output.write(buffer, 0, read)
                total += read
                let time = uptime - lastTime
                if time < 500 { continue }
                try operation.begin(t("{0} received, {1}", ByteSize.format(total), ByteSize.formatSpeed(Double(total - lastTotal) * 1000 / Double(time))))
                lastTime += time
                lastTotal = total
            }
            try output.flush()
            if total == 0 { throw UserException(t("The payload on the PS5 ended the connection without data. Start it again.")) }
            // A TAR archive ends with two empty blocks, so an archive with this end is complete in any case.
            let isComplete = try !isBroken || endsWithZeros(pending.target)
            let file = try pending.commit()
            if !isComplete { return (file, false) }
            try folder.find(archive)?.delete()
            return (try file.rename(archive) as? StorageFile ?? file, true)
        }
    }

    /// The trophy IDs such as NPWR12345_00 in a npbind.dat.
    static func findTrophyIds(_ data: [UInt8]?) -> [String] { trophyId.findAll(data?.text(encoding: .isoLatin1) ?? "").map(\.value).distinct() }

    private static func endsWithZeros(_ file: RandomSource) throws -> Bool { try file.size >= 1024 && file.readAt(file.size - 1024, 1024).allSatisfy { $0 == 0 } }
}
