import Foundation

/// One saved file of a console.
struct BackupFile: Hashable {
    /// The path below the folder of the backup with "/".
    let name: String
    let remotePath: String
    /// Databases are checked and merged with their journal before they go back.
    var isDatabase = false
}

/// Original files of a console, saved in a dated folder before a tool changes them. The folders are kept until the user deletes them.
final class ConsoleBackup: @unchecked Sendable {
    private static let listName = "backup.json"
    private static let maxList = 1 << 20
    private static let time = Pattern("([0-9]{4})-([0-9]{2})-([0-9]{2})T([0-9]{2}):([0-9]{2})(?::([0-9]{2})(\\.[0-9]{1,9})?)?(?:(Z)|([+-])([0-9]{2}):([0-9]{2}))?")

    let folder: StorageFolder
    /// Folder for databases while they are changed.
    let cache: DiskFolder
    let host: String
    /// The tool that made the backup, for example "ps5.notifications".
    let tool: String
    /// What the tool was about to do.
    let reason: String
    let date: Date
    private let saved: Atomic<[BackupFile]>

    init(folder: StorageFolder, cache: DiskFolder, host: String, tool: String, reason: String, date: Date, saved: [BackupFile] = []) {
        self.folder = folder
        self.cache = cache
        self.host = host
        self.tool = tool
        self.reason = reason
        self.date = date
        self.saved = Atomic(saved)
    }

    var files: [BackupFile] { saved.value }

    var title: String { "\(Dates.dateTime(date)), \(reason)" }

    /// Name for a list with the backups of several consoles.
    var label: String { "\(title) (\(host))" }

    /// The saved file, or nil when it was deleted.
    func find(_ name: String) throws -> StorageFile? { try folder.fileAt(FileNames.partsInside(name).joined(separator: "/")) }

    /// Saves a small file, for example a param.json.
    func add(_ name: String, _ remotePath: String, _ data: [UInt8]) throws {
        try FolderWriter(folder).write(name, data)
        try register(name, remotePath, false)
    }

    /// Notes a file that is in the folder already.
    func register(_ name: String, _ remotePath: String, _ isDatabase: Bool) throws {
        try saved.run { files in
            files = files.filter { $0.name != name } + [BackupFile(name: name, remotePath: remotePath, isDatabase: isDatabase)]
            try folder.write(Self.listName, ExactJson.write(toJson(files), indent: "  ").utf8Bytes)
        }
    }

    /// Where a file of the backup is, for messages.
    func placeOf(_ name: String) -> String { "\(folder.location)/\(name)" }

    /// Writes all files back to the console.
    func restore(_ ftp: ConsoleFtp, _ operation: Operation) throws {
        if let missing = try files.first(where: { try find($0.name) == nil }) { throw UserException(t("The backup is incomplete: {0} is missing.", placeOf(missing.name))) }
        for file in files {
            try operation.throwIfCancelled()
            if file.isDatabase {
                try use(ConsoleDatabase.fromBackup(self, file)) { try $0.upload(ftp, operation) }
                continue
            }
            try operation.begin(t("Writing {0}", file.remotePath))
            guard let data = try find(file.name)?.readAll() else { throw FileNotFoundException(file.name) }
            try ftp.write(file.remotePath, data, operation)
            operation.log(t("{0} was restored.", file.remotePath))
        }
    }

    private func toJson(_ files: [BackupFile]) -> Json {
        .object([
            "host": .text(host),
            "tool": .text(tool),
            "reason": .text(reason),
            "date": .text(Self.format("yyyy-MM-dd'T'HH:mm:ss.SSSxxx", date)),
            "files": .list(files.map { .object(["name": .text($0.name), "remotePath": .text($0.remotePath), "isDatabase": .bool($0.isDatabase)]) }),
        ])
    }

    /// Reads the list of a folder. Nil when it is not a backup or damaged.
    fileprivate static func read(_ folder: StorageFolder, _ cache: DiskFolder) throws -> ConsoleBackup? {
        guard let list = try folder.fileAt(listName), list.size <= maxList, let root = JsonText.objectOf(try list.readAll(maxSize: maxList).text()),
              let date = dateOf(root.text("date")) else { return nil }
        let files = root.list("files").compactMap(\.object).filter { !$0.text("name").isEmpty && !$0.text("remotePath").isEmpty }
        return ConsoleBackup(
            folder: folder, cache: cache, host: root.text("host"), tool: root.text("tool"), reason: root.text("reason"), date: date,
            saved: files.map { BackupFile(name: $0.text("name"), remotePath: $0.text("remotePath"), isDatabase: $0.text("isDatabase") == "true") })
    }

    /// Reads "2026-02-03T04:05:06.789+01:00". A time without its zone is the one of this device.
    private static func dateOf(_ text: String) -> Date? {
        guard let match = time.matchEntire(text) else { return nil }
        let numbers = match.groups.map { Int($0) ?? 0 }
        var calendar = Calendar(identifier: .gregorian)
        if match.hasGroup[8] || match.hasGroup[9] {
            guard let zone = TimeZone(secondsFromGMT: (match[9] == "-" ? -60 : 60) * (numbers[10] * 60 + numbers[11])) else { return nil }
            calendar.timeZone = zone
        }
        let day = DateComponents(year: numbers[1], month: numbers[2], day: numbers[3])
        var parts = day
        parts.hour = numbers[4]
        parts.minute = numbers[5]
        parts.second = numbers[6]
        // The calendar would make a day of March from the 30th of February.
        guard numbers[4] < 24, numbers[5] < 60, numbers[6] < 60, let date = calendar.date(from: parts),
              calendar.dateComponents([.year, .month, .day], from: date) == day else { return nil }
        return date.addingTimeInterval(Double("0" + match[7]) ?? 0)
    }

    fileprivate static func format(_ pattern: String, _ date: Date) -> String {
        let format = DateFormatter()
        format.locale = Locale(identifier: "en_US_POSIX")
        format.calendar = Calendar(identifier: .gregorian)
        format.dateFormat = pattern
        return format.string(from: date)
    }
}

/// All backups of the app. They have the same form as those of the desktop program: "PS5 192.168.1.20/2026-02-03 04-05-06/backup.json".
final class ConsoleBackups: @unchecked Sendable {
    /// Folder for databases while they are changed.
    let cache: DiskFolder
    private let root: (Bool) throws -> StorageFolder?

    /// - Parameter root: Gives the folder for the backups. It has to stay when the user clears the cache. With false a missing folder is not created, the answer is nil
    ///   then.
    init(cache: DiskFolder, root: @escaping (_ isNeeded: Bool) throws -> StorageFolder?) {
        self.cache = cache
        self.root = root
    }

    convenience init(root: StorageFolder, cache: DiskFolder) { self.init(cache: cache) { _ in root } }

    /// Creates a new, empty backup.
    func create(_ host: String, _ tool: String, _ reason: String) throws -> ConsoleBackup {
        let now = Date()
        guard let root = try root(true) else { throw FileNotFoundException() }
        let parent = try root.folder("PS5 " + FileNames.clean(host, fallback: "console"))
        let folder = try parent.folder(parent.uniqueName(ConsoleBackup.format("yyyy-MM-dd HH-mm-ss", now), isFolder: true))
        return ConsoleBackup(folder: folder, cache: cache, host: host, tool: tool, reason: reason, date: now)
    }

    /// All backups of a tool, newest first.
    func list(_ tool: String) -> [ConsoleBackup] {
        guard let folder = try? root(false) else { return [] }
        let all = foldersIn(folder).flatMap(foldersIn).compactMap { try? ConsoleBackup.read($0, cache) }
        return all.filter { $0.tool == tool && !$0.files.isEmpty }.sortedBy { -$0.date.timeIntervalSince1970 }
    }

    private func foldersIn(_ folder: StorageFolder) -> [StorageFolder] { ((try? folder.list()) ?? []).compactMap { $0 as? StorageFolder } }

    /// Explanation below a list of backups.
    static func helpFor(_ backups: [ConsoleBackup]) -> String {
        backups.isEmpty ? t("There is no backup yet. One is made before every change.") : t("The original files from before the change.")
    }
}

/// What a change on the console has done, in words for the user, and the original files from before.
struct BackedUpChange {
    let message: String
    let backup: ConsoleBackup
}
