import Foundation

/// Changes an SQLite file that the running console has open. The file and its journal are downloaded and saved in a dated backup that is never changed.
/// The work happens in a copy, which is checked before and after. The upload is tried under a temporary name first, then the existing file is overwritten in
/// place, so it keeps its owner and permissions, and read back. When it differs, the original is written back.
///
/// What FTP cannot prevent: everything the console writes to the file between the download and its restart can be lost or mixed with the new data.
final class ConsoleDatabase: Closeable {
    private static let originals = "original"
    private static let journal = "-wal"
    private static let sharedMemory = "-shm"
    private static let attempts = 3
    private static let blockSize = 1 << 18
    /// Moves all changes of the journal into the file itself.
    private static let mergeJournal = "PRAGMA wal_checkpoint(TRUNCATE)"

    private let remotePath: String
    private let folder: DiskFolder
    private let backup: ConsoleBackup
    /// The files on the console when they were downloaded, nil for a backup.
    private let before: [FtpEntry]?
    private let name: String
    private let original: DiskFile

    /// Path of the copy that is changed.
    let workFile: String

    private init(_ remotePath: String, _ folder: DiskFolder, _ backup: ConsoleBackup, _ before: [FtpEntry]?) {
        self.remotePath = remotePath
        self.folder = folder
        self.backup = backup
        self.before = before
        name = RemotePath.nameOf(remotePath)
        original = DiskFile(folder.path + "/" + Self.originals + "/" + name)
        workFile = folder.path + "/" + name
    }

    /// Runs changes in one transaction. When the block fails, nothing is changed.
    func change(_ block: (SqlDatabase) throws -> Void) throws { try Self.change(workFile, block) }

    /// Reads from the copy.
    func read<R>(_ block: (SqlDatabase) throws -> R) throws -> R { try Self.read(workFile, block) }

    /// Writes the copy to the console. Stops before the first change when the console has changed its file since the download.
    func upload(_ ftp: ConsoleFtp, _ operation: Operation) throws {
        let temporary = remotePath + ".psmt"
        let changed = DiskFile(workFile)
        let data = try changed.readAll()
        let now = try Self.filesOf(ftp, remotePath, operation)
        if let before, Self.statesOf(now) != Self.statesOf(before) {
            throw UserException(t("The console has changed {0} since the download. Nothing was uploaded. Open the Settings on the console, stay there and try again.", name))
        }

        // The trial proves that the connection holds and the disk has space before the file in use is touched.
        try operation.begin(t("Testing the upload of {0}", name))
        do {
            defer { Self.remove(ftp, temporary, operation) }
            try ftp.write(temporary, data, operation)
            try compare(ftp, temporary, changed, operation)
        }
        try operation.throwIfCancelled()

        try operation.begin(t("Writing {0}", name))
        // From here on a cancelled job would leave a half written file, so it cannot be cancelled any more.
        let safe = Operation()
        do {
            try ftp.write(remotePath, data, safe)
            try compare(ftp, remotePath, changed, safe)
        } catch {
            throw now.isEmpty ? error : writeBack(ftp, operation, error)
        }
        // The journal belongs to the old file. The console would write its pages over the new one.
        for file in now where file.name != name { try ftp.deleteFile(file.path, safe) }
        operation.log(t("{0} was written to the console and checked.", name))
    }

    /// Deletes the copies in the cache. The backup stays.
    func close() { quietly { try folder.delete() } }

    /// After a failed write the untouched original goes back to the console.
    private func writeBack(_ ftp: ConsoleFtp, _ operation: Operation, _ error: Error) -> UserException {
        operation.log(Texts.sentences(describe(error), t("The original is being restored.")))
        let safe = Operation()
        do {
            try ftp.write(remotePath, original.readAll(), safe)
            try compare(ftp, remotePath, original, safe)
            return UserException(Texts.sentences(t("{0} could not be written.", name), describe(error), t("The original is back on the console.")), cause: error)
        } catch let second {
            operation.log(describe(second))
        }
        let advice = t("Do not restart the console. Check the connection and choose \"Restore a backup\". The original is {0}.", backup.placeOf(name))
        return UserException(Texts.sentences(t("{0} could not be written, and the original could not be restored.", name), describe(error), advice), cause: error)
    }

    /// Reads a file of the console and compares it with the one that was sent.
    private func compare(_ ftp: ConsoleFtp, _ path: String, _ expected: DiskFile, _ operation: Operation) throws {
        let checks = DiskFolder(folder.path + "/check")
        defer { quietly { try checks.delete() } }
        let read = try ftp.downloadFile(path, checks, name, operation)
        if try !Self.isEqual(read, expected) { throw UserException(t("{0} arrived with errors.", RemotePath.nameOf(path))) }
    }

    /// Takes over the changes that are still in the journal and checks the copy.
    private func prepare() throws -> ConsoleDatabase {
        try Self.copy(original, folder, name)
        let journal = DiskFile(original.path + Self.journal)
        if Self.exists(journal.path) { try Self.copy(journal, folder, name + Self.journal) }
        try Self.merge(workFile)
        return self
    }

    // MARK: Opening

    /// Downloads the database with its journal files, saves them in the backup and checks them. Several databases can share one backup.
    static func download(_ ftp: ConsoleFtp, _ remotePath: String, _ backup: ConsoleBackup, _ operation: Operation) throws -> ConsoleDatabase {
        let name = RemotePath.nameOf(remotePath)
        let folder = try newFolder(backup.cache)
        do {
            let downloads = DiskFolder(folder.path + "/" + originals)
            let files = try downloadStable(ftp, remotePath, downloads, operation)
            for file in files { try save(DiskFile(downloads.path + "/" + file.name), backup.folder) }
            try backup.register(name, remotePath, true)
            operation.log(t("The original was saved in {0} ({1}).", backup.folder.location, Texts.listOf(files.map(\.name))))
            return try ConsoleDatabase(remotePath, folder, backup, files).prepare()
        } catch {
            quietly { try folder.delete() }
            throw error
        }
    }

    /// Downloads a database for reading only. Nil when the console does not have it.
    static func readFrom<R>(_ ftp: ConsoleFtp, _ remotePath: String, _ cache: DiskFolder, _ operation: Operation, _ block: (SqlDatabase) throws -> R) throws -> R? {
        let folder = try newFolder(cache)
        defer { quietly { try folder.delete() } }
        let name = RemotePath.nameOf(remotePath)
        for ending in ["", journal] where try ftp.exists(remotePath + ending, operation) {
            _ = try ftp.downloadFile(remotePath + ending, folder, name + ending, operation)
        }
        let file = folder.path + "/" + name
        return exists(file) ? try read(file, block) : nil
    }

    /// Opens a backup, to write it back to the console.
    static func fromBackup(_ backup: ConsoleBackup, _ file: BackupFile) throws -> ConsoleDatabase {
        let folder = try newFolder(backup.cache)
        do {
            let name = RemotePath.nameOf(file.remotePath)
            let target = DiskFolder(folder.path + "/" + originals)
            for ending in ["", journal] {
                if let saved = try backup.find(file.name + ending) {
                    try copy(saved, target, name + ending)
                } else if ending.isEmpty {
                    throw UserException(t("The backup {0} does not exist.", backup.placeOf(file.name)))
                }
            }
            return try ConsoleDatabase(file.remotePath, folder, backup, nil).prepare()
        } catch {
            quietly { try folder.delete() }
            throw error
        }
    }

    // MARK: Files on this device

    /// Changes a database on this device: one transaction, checks before and after, no open file at the end.
    static func change(_ file: String, _ block: (SqlDatabase) throws -> Void) throws {
        try open(file) { database in
            try check(database, file)
            try database.transaction { try block(database) }
            try database.execute(mergeJournal)
            try check(database, file)
        }
    }

    /// Reads from a database on this device.
    static func read<R>(_ file: String, _ block: (SqlDatabase) throws -> R) throws -> R { try open(file, block) }

    /// Takes over the changes that are still in the journal. After that the file is complete without it.
    static func merge(_ file: String) throws {
        try open(file) { database in
            try check(database, file)
            try database.execute(mergeJournal)
        }
        if DiskFile(file + journal).size > 0 { throw UserException(t("The journal of {0} could not be merged.", DiskFile(file).name)) }
    }

    /// A new folder for files that nobody needs later.
    static func newFolder(_ cache: DiskFolder) throws -> DiskFolder {
        let name = "database-" + UUID().uuidString
        _ = try cache.folder(name)
        return DiskFolder(cache.path + "/" + name)
    }

    /// Copies a file into a folder.
    @discardableResult
    static func copy(_ file: StorageFile, _ folder: StorageFolder, _ name: String) throws -> StorageFile {
        try folder.write(name) { output in try use(file.open()) { try $0.copyTo(output, Operation()) } }
    }

    /// Downloads all files of a database until none of them has changed in the meantime.
    private static func downloadStable(_ ftp: ConsoleFtp, _ remotePath: String, _ folder: DiskFolder, _ operation: Operation) throws -> [FtpEntry] {
        let name = RemotePath.nameOf(remotePath)
        for attempt in 1...attempts {
            let files = try filesOf(ftp, remotePath, operation)
            if files.isEmpty { throw UserException(t("{0} does not exist on the console.", remotePath)) }
            for file in files { _ = try ftp.downloadFile(file.path, folder, file.name, operation) }
            let states = statesOf(files)
            if try statesOf(filesOf(ftp, remotePath, operation)) == states && states.allSatisfy({ DiskFile(folder.path + "/" + $0.name).size == $0.size }) { return files }
            try folder.delete()
            if attempt < attempts {
                operation.log(t("{0} changed during the download. Downloading it again.", name))
                try operation.sleep(1000)
            }
        }
        throw UserException(t("The console changes {0} all the time. Open the Settings on the console, stay there and try again.", name))
    }

    /// Copies a file into the backup and makes sure that it arrived there.
    private static func save(_ file: DiskFile, _ target: StorageFolder) throws {
        if try !isEqual(copy(file, target, file.name), file) { throw UserException(Texts.titled(file.name, t("The file could not be saved."))) }
    }

    private static func isEqual(_ first: StorageFile, _ second: StorageFile) throws -> Bool {
        try use(first.open()) { a in
            try use(second.open()) { b in
                if a.size != b.size { return false }
                for position in stride(from: 0, to: a.size, by: blockSize) where try a.readUpTo(position, blockSize) != b.readUpTo(position, blockSize) { return false }
                return true
            }
        }
    }

    /// The database and its journal files on the console. Empty when it does not have the database.
    private static func filesOf(_ ftp: ConsoleFtp, _ remotePath: String, _ operation: Operation) throws -> [FtpEntry] {
        let name = RemotePath.nameOf(remotePath)
        let all = try ftp.list(RemotePath.folderOf(remotePath), operation).filter { !$0.isFolder }
        if !all.contains(where: { $0.name == name }) { return [] }
        return all.filter { [name, name + journal, name + sharedMemory].contains($0.name) }.sortedBy(\.name)
    }

    private struct FileState: Equatable {
        let name: String
        let size: Int
        let modified: Int
    }

    /// What shows whether the console has written something. The shared memory file changes with every access and has no data of its own.
    private static func statesOf(_ files: [FtpEntry]) -> [FileState] {
        files.filter { !$0.name.hasSuffix(sharedMemory) }.map { FileState(name: $0.name, size: $0.size, modified: $0.modified) }
    }

    /// Deletes the test file, also after a cancel. An error is no reason to report a failure.
    private static func remove(_ ftp: ConsoleFtp, _ path: String, _ operation: Operation) {
        let own = Operation()
        do {
            if try ftp.exists(path, own) { try ftp.deleteFile(path, own) }
        } catch {
            operation.log(t("The test file {0} could not be deleted: {1}", path, describe(error)))
        }
    }

    private static func exists(_ path: String) -> Bool { FileManager.default.fileExists(atPath: path) }

    private static func open<R>(_ file: String, _ work: (SqlDatabase) throws -> R) throws -> R {
        let name = DiskFile(file).name
        if !exists(file) { throw UserException(t("The file {0} does not exist.", name)) }
        // SQLite of Apple keeps an empty journal for the next time.
        defer {
            if DiskFile(file + journal).size == 0 { for ending in [journal, sharedMemory] { unlink(file + ending) } }
        }
        do {
            return try use(SqlDatabase(file)) { database in
                // On systems of Apple the triggers of a file react to the changes of other triggers and to replaced rows. The console and the other versions of this
                // program do not work that way.
                try database.execute("PRAGMA recursive_triggers = OFF")
                return try work(database)
            }
        } catch let error as SqlException {
            throw UserException(Texts.titled(name, explain(error)), cause: error)
        }
    }

    private static func explain(_ error: SqlException) -> String {
        switch error.code {
        case 5, 6: t("The file is in use by another program.")
        case 8: t("The file is write-protected.")
        case 11: t("The database is damaged.")
        case 26: t("This is not an SQLite database.")
        default: error.message
        }
    }

    private static func check(_ database: SqlDatabase, _ file: String) throws {
        let problems = try database.problems()
        if !problems.isEmpty { throw UserException(t("{0} is damaged: {1}", DiskFile(file).name, problems.joined(separator: "; "))) }
    }
}
