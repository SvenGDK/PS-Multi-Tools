import Foundation

/// Which files the update blocker changes.
enum BlockedFile: String, CaseIterable, Hashable {
    case appInfo = "appinfo.db"
    case app = "app.db"
    case param = "param.json"

    var fileName: String { rawValue }
}

/// Stops the PS5 from asking for updates of an app: the console gets a very high version number and an address that leads nowhere.
/// The values are in appinfo.db, app.db and the param.json of the app.
enum UpdateBlocker {
    /// Backups are stored under the name of the tool.
    static let toolId = "ps5.app-database"

    static let version = "99.999.999"
    static let address = "http://127.0.0.2"
    static let youtubeId = "PPSA01650"
    static let appInfoPath = "/system_data/priv/mms/appinfo.db"
    static let appPath = "/system_data/priv/mms/app.db"
    private static let journal = "-wal"
    private static let maxParam = 32 << 20
    private static let newValues = [("CONTENT_VERSION", version), ("VERSION_FILE_URI", address)]
    private static let titleId = Pattern("[A-Z]{4}[0-9]{5}")

    /// Title IDs have four letters and five digits.
    static func isTitleId(_ text: String) -> Bool { titleId.matches(text) }

    /// What is wrong with a title ID that the user has typed, nil when it is fine.
    static func checkTitleId(_ text: String) -> String? {
        isTitleId(text.trim().uppercased()) ? nil : t("A title ID has four letters and five digits, for example PPSA01650.")
    }

    /// The two places of the param.json of an app on the console.
    static func paramPaths(_ titleId: String) -> [String] { ["/user/appmeta/\(titleId)/param.json", "/system_data/priv/appmeta/\(titleId)/param.json"] }

    /// What the user has to know before the databases of the console are changed.
    static var warning: String {
        Texts.sentences(
            t("Back up your saved games on the PS5 first: if a database is damaged, the console can delete installed packages and saved games."),
            t("Then close the app, wait until running installations are finished, open the Settings and stay there until the PS5 is restarted.")
        )
    }

    /// Question before the change.
    static func blockQuestion(_ titleId: String, _ host: String) -> String {
        Texts.sentences(t("Updates for {0} will be blocked on the PS5 at {1}.", titleId, host), settingsQuestion)
    }

    /// Question before the originals go back.
    static func restoreQuestion(_ backup: ConsoleBackup, _ host: String) -> String {
        let text = t("The files from the backup \"{0}\" will be written to the PS5 at {1}. Changes that the console has made since then will be lost.", backup.title, host)
        return Texts.sentences(text, settingsQuestion)
    }

    static var settingsQuestion: String { t("Are the Settings open on the PS5 now?") }

    static var restartText: String { t("Restart the PS5 now: press the PS button, choose Power and Restart PS5.") }

    // MARK: On the console

    /// Blocks the updates of a title on the console.
    static func block(_ address: FtpAddress, _ titleId: String, _ files: Set<BlockedFile>, _ backups: ConsoleBackups, _ operation: Operation) throws -> BackedUpChange {
        if files.isEmpty { throw UserException(t("Choose at least one file to change.")) }
        let backup = try use(ConsoleFtp.connect(address, operation)) { try blockOnConsole($0, address.host, titleId, files, backups, operation) }
        return BackedUpChange(message: Texts.sentences(t("Updates for {0} are blocked.", titleId), restartText), backup: backup)
    }

    /// Writes the original files of a backup to the console and returns a message for the user.
    static func restore(_ address: FtpAddress, _ backup: ConsoleBackup, _ operation: Operation) throws -> String {
        try use(ConsoleFtp.connect(address, operation)) { try backup.restore($0, operation) }
        return Texts.sentences(t("The original files are back on the PS5."), restartText)
    }

    /// Changes the files on the console. All files are downloaded and changed on this device first, so nothing is uploaded when one of them cannot be changed.
    /// - Returns: The original files.
    private static func blockOnConsole(
        _ ftp: ConsoleFtp, _ host: String, _ titleId: String, _ files: Set<BlockedFile>, _ backups: ConsoleBackups, _ operation: Operation
    ) throws -> ConsoleBackup {
        let backup = try backups.create(host, toolId, t("updates of {0} blocked", titleId))
        var databases: [ConsoleDatabase] = []
        defer { databases.forEach { $0.close() } }
        if files.contains(.appInfo) {
            databases.append(try ConsoleDatabase.download(ftp, appInfoPath, backup, operation.part(0, 0.2)))
            try databases[databases.count - 1].change { try changeAppInfo($0, titleId, operation.log) }
        }
        if files.contains(.app) {
            databases.append(try ConsoleDatabase.download(ftp, appPath, backup, operation.part(0.2, 0.4)))
            try databases[databases.count - 1].change { try changeApp($0, titleId, operation.log) }
        }
        var texts: [(path: String, data: [UInt8])] = []
        if files.contains(.param) {
            for path in paramPaths(titleId) {
                guard let original = try ftp.read(path, operation) else {
                    operation.log(t("{0} does not exist and is left out.", path))
                    continue
                }
                try backup.add(path.hasPrefix("/user/") ? "user/param.json" : "system_data/param.json", path, original)
                texts.append((path, try changeParam(original)))
            }
            if texts.isEmpty { throw UserException(t("The console has no param.json for {0}. Check the title ID.", titleId)) }
        }

        try operation.begin(t("Writing the files to the console"))
        for (path, data) in texts {
            try ftp.write(path, data, operation)
            operation.log(t("{0} was changed.", path))
        }
        for database in databases { try database.upload(ftp, operation) }
        return backup
    }

    // MARK: In a folder

    /// Changes the files in a folder of this device. Missing files are left out. The originals are copied into a dated folder first.
    /// - Parameter cache: Folder for the databases while they are changed.
    /// - Returns: A message for the user.
    static func blockInFolder(_ folder: StorageFolder, _ titleId: String, _ files: Set<BlockedFile>, _ cache: DiskFolder, _ operation: Operation) throws -> String {
        if files.isEmpty { throw UserException(t("Choose at least one file to change.")) }
        var entries: [String: StorageFile] = [:]
        for case let file as StorageFile in try folder.list() { entries[file.name.lowercased()] = file }
        var found: [(kind: BlockedFile, file: StorageFile)] = []
        for kind in BlockedFile.allCases where files.contains(kind) {
            if let file = entries[kind.fileName] { found.append((kind, file)) } else { operation.log(t("{0} is not in the folder and is left out.", kind.fileName)) }
        }
        if found.isEmpty { throw UserException(t("There is no appinfo.db, app.db or param.json in {0}.", folder.location)) }

        let backup = try folder.folder(folder.uniqueName("Backup " + dateText(), isFolder: true))
        for (kind, file) in found {
            for original in [file, entries[kind.fileName + journal]].compactMap({ $0 }) { try ConsoleDatabase.copy(original, backup, original.name) }
        }
        operation.log(t("The original files are in {0}.", backup.location))

        for (kind, file) in found {
            try operation.begin(t("Changing {0}", file.name))
            if kind == .param {
                try file.replace(changeParam(file.readAll(maxSize: maxParam)))
                operation.log(t("param.json was changed."))
            } else {
                try changeCopy(folder, file, entries, cache) { database in
                    if kind == .app { try changeApp(database, titleId, operation.log) } else { try changeAppInfo(database, titleId, operation.log) }
                }
            }
        }
        return t("Updates for {0} are blocked in the files. The originals are in {1}.", titleId, backup.name)
    }

    /// The current time in the form of the names of backups.
    private static func dateText() -> String {
        let format = DateFormatter()
        format.calendar = Calendar(identifier: .gregorian)
        format.locale = Locale(identifier: "en_US_POSIX")
        format.dateFormat = "yyyy-MM-dd HH-mm-ss"
        return format.string(from: Date())
    }

    /// Changes a database in the cache and writes it back. The journal is part of the new file, so the old one goes away.
    private static func changeCopy(
        _ folder: StorageFolder, _ file: StorageFile, _ entries: [String: StorageFile], _ cache: DiskFolder, _ change: (SqlDatabase) throws -> Void
    ) throws {
        let work = try ConsoleDatabase.newFolder(cache)
        defer { quietly { try work.delete() } }
        let name = file.name.lowercased()
        let oldJournal = entries[name + journal]
        try ConsoleDatabase.copy(file, work, file.name)
        if let oldJournal { try ConsoleDatabase.copy(oldJournal, work, file.name + journal) }
        let copy = work.path + "/" + file.name
        try ConsoleDatabase.merge(copy)
        try ConsoleDatabase.change(copy, change)
        try ConsoleDatabase.copy(DiskFile(copy), folder, file.name)
        try oldJournal?.delete()
        try entries[name + "-shm"]?.delete()
    }

    // MARK: Changing the values

    /// appinfo.db: one row per value. The title must be there already, otherwise the title ID is wrong.
    static func changeAppInfo(_ database: SqlDatabase, _ titleId: String, _ log: (String) -> Void) throws {
        for (key, value) in newValues {
            let statement = "SELECT COUNT(*), CAST(MAX(val) AS TEXT) FROM tbl_appinfo WHERE titleId = ? AND key = ?"
            let (rows, old) = try database.query(statement, titleId, key) { ($0.int(0) ?? 0, $0.text(1)) }[0]
            if rows == 0 { throw UserException(t("appinfo.db has no {0} for {1}. Check the title ID and that the app is installed.", key, titleId)) }
            log(old.map { t("appinfo.db: {0} was {1}.", key, $0) } ?? t("appinfo.db: {0} had no value.", key))
            let changed = try database.execute("UPDATE tbl_appinfo SET val = ? WHERE titleId = ? AND key = ?", value, titleId, key)
            if changed != rows { throw UserException(t("appinfo.db: {0} instead of {1} rows would change. Nothing was written.", changed, rows)) }
            log(t(changed, "appinfo.db: {0} is now {1} ({2} row).", "appinfo.db: {0} is now {1} ({2} rows).", key, value, changed))
        }
    }

    /// app.db: the values are inside of a JSON text in one row.
    static func changeApp(_ database: SqlDatabase, _ titleId: String, _ log: (String) -> Void) throws {
        let all = try database.query("SELECT rowid, typeof(AppInfoJson), CAST(AppInfoJson AS TEXT) FROM tbl_contentinfo WHERE titleId = ?", titleId) { row in
            (id: row.int(0), isBlob: row.text(1) == "blob", json: row.text(2))
        }
        let rows = all.filter { $0.json != nil }
        if rows.isEmpty { throw UserException(t("app.db has no app information for {0}. Check the title ID and that the app is installed.", titleId)) }
        for row in rows {
            let changed = try changeAppInfoJson(row.json!)
            let value: Any = row.isBlob ? Array(changed.utf8) : changed
            if try database.execute("UPDATE tbl_contentinfo SET AppInfoJson = ? WHERE rowid = ?", value, row.id) != 1 {
                throw UserException(t("app.db could not be changed. Nothing was written."))
            }
        }
        log(t(rows.count, "app.db: version {0} and address {1} were set ({2} row).", "app.db: version {0} and address {1} were set ({2} rows).", version, address, rows.count))
    }

    /// Two layouts exist: a flat object with the keys, or a "field_list" with one object per value, sorted by key, where "size" is the length of the text.
    static func changeAppInfoJson(_ json: String) throws -> String {
        guard var root = try ExactJson.parse(json, "app.db").object else { throw unknownFormat() }
        guard var fields = root["field_list"]?.list else {
            for (key, value) in newValues { root[key] = .text(value) }
            return ExactJson.write(.object(root))
        }
        for (key, value) in newValues {
            let known = try fields.firstIndex { try keyOf($0) == key }
            var field = known.flatMap { fields[$0].object } ?? JsonObject()
            field["data"] = .text(value)
            field["key"] = .text(key)
            field["size"] = .number(value.utf16.count)
            field["type"] = .number(2)
            if let known { fields[known] = .object(field) } else { fields.insert(.object(field), at: try fields.firstIndex { try (keyOf($0) ?? "") >= key } ?? fields.count) }
        }
        root["field_list"] = .list(fields)
        return ExactJson.write(.object(root))
    }

    private static func keyOf(_ field: Json) throws -> String? {
        guard let field = field.object else { throw unknownFormat() }
        return field["key"]?.asText
    }

    private static func unknownFormat() -> FormatException { FormatException(t("The app information in app.db has an unknown format.")) }

    /// param.json: only the two values change, everything else stays, also fields this app does not know.
    static func changeParam(_ data: [UInt8]) throws -> [UInt8] {
        let start = data.starts(with: [0xEF, 0xBB, 0xBF]) ? 3 : 0
        let text = Array(data[start..<max(start, (data.lastIndex { $0 != 0 } ?? -1) + 1)])
        guard var root = try ExactJson.parse(text.text(), "param.json").object else { throw FormatException(t("param.json has an unknown format.")) }
        root["contentVersion"] = .text(version)
        root["versionFileUri"] = .text(address)
        guard let lineEnd = text.firstIndex(of: 10) else { return Array(ExactJson.write(.object(root)).utf8) }
        // The indentation of the first member shows the style of the file.
        let blanks = text[(lineEnd + 1)...].prefix { $0 == 32 || $0 == 9 }
        let indent = String(repeating: blanks.first == 9 ? "\t" : " ", count: min(max(blanks.count, 1), 8))
        let newLine = lineEnd > 0 && text[lineEnd - 1] == 13 ? "\r\n" : "\n"
        return Array((ExactJson.write(.object(root), indent: indent, newLine: newLine) + (text.last == 10 ? newLine : "")).utf8)
    }
}
