import Foundation

/// Files of the browser app that PS Multi Tools 16 had in its Tools folder.
enum BrowserFiles: CaseIterable, Hashable {
    /// The system app for /system_ex.
    case system
    /// The picture and data of the entry in app.db.
    case app

    private static let maxSize = 32 << 20

    var id: String { self == .system ? "NPXS40169" : "NPXS20102" }

    var label: String { self == .system ? t("Files of the system app (NPXS40169)") : t("Files of the entry in app.db (NPXS20102)") }

    var names: [String] {
        switch self {
        case .system:
            ["license.txt", "manifest.json", "appdb/NPXS40169/icon0.png", "appdb/NPXS40169/ignore_devkit.dat", "appdb/NPXS40169/ignore_testkit.dat", "appdb/NPXS40169/param.json"]
        case .app: ["icon0.png", "param.json"]
        }
    }

    /// The folder with the files: the chosen one itself or its subfolder with the ID.
    func locate(_ chosen: StorageFolder?) -> StorageFolder? {
        guard let chosen, missingIn(chosen) != nil else { return chosen }
        return (try? chosen.find(id)) as? StorageFolder ?? chosen
    }

    /// First file that is missing in a folder, or nil when all are there.
    func missingIn(_ folder: StorageFolder?) -> String? { names.first { (try? folder?.fileAt($0)) == nil } }

    fileprivate func read(_ folder: StorageFolder, _ name: String) throws -> [UInt8] {
        guard let file = try folder.fileAt(name) else { throw missing(name) }
        return try file.readAll(maxSize: Self.maxSize)
    }

    fileprivate func missing(_ name: String) -> UserException { UserException(t("The file {0} is missing. It is part of PS Multi Tools 16. Choose its folder {1}.", name, id)) }
}

/// How the browser gets on the home screen.
enum BrowserMethod: CaseIterable, Hashable {
    case automatic
    case system
    case database

    var label: String {
        switch self {
        case .automatic: t("Automatic")
        case .system: t("As a system app in /system_ex")
        case .database: t("As an entry in app.db")
        }
    }

    var help: String {
        switch self {
        case .automatic: t("Uses /system_ex if the FTP server can make it writable (command MTRW of ftpsrv and FTPS5), otherwise app.db.")
        case .system: t("The FTP server has to support the command MTRW, which makes the system folders writable until the next restart.")
        case .database: t("Adds the browser for all users. Works with the layout of app.db before firmware 4.00 and with the newer one.")
        }
    }
}

/// What the check of the browser page has found.
final class BrowserCheck {
    let message: String
    let isReady: Bool

    init(message: String, isReady: Bool) {
        self.message = message
        self.isReady = isReady
    }
}

/// Puts the web browser of the PS5 on its home screen. Either as a system app in /system_ex, when the FTP server can make this folder writable, or as an entry in
/// app.db. The files of the app come from an earlier version of PS Multi Tools.
final class BrowserInstaller {
    static let toolId = "ps5.browser-app"

    /// Start page of the entry in app.db.
    static let startPage = "https://cthugha.exploit.menu/"
    private static let systemApps = "/system_ex/rnps/apps"

    private let address: FtpAddress
    private let backups: ConsoleBackups
    private let systemFolder: StorageFolder?
    private let appFolder: StorageFolder?

    init(address: FtpAddress, backups: ConsoleBackups, systemFiles: StorageFolder?, appFiles: StorageFolder?) {
        self.address = address
        self.backups = backups
        systemFolder = BrowserFiles.system.locate(systemFiles)
        appFolder = BrowserFiles.app.locate(appFiles)
    }

    private var missingSystem: String? { BrowserFiles.system.missingIn(systemFolder) }

    private var missingApp: String? { BrowserFiles.app.missingIn(appFolder) }

    /// Tells before the installation which file is missing, nil when it can start.
    func problem(_ method: BrowserMethod) -> String? {
        let system = missingSystem
        let app = missingApp
        if method == .database { return app.map { BrowserFiles.app.missing($0).message } }
        return method == .system || app != nil ? system.map { BrowserFiles.system.missing($0).message } : nil
    }

    /// Question before the installation.
    var question: String { Texts.sentences(t("System files of the PS5 at {0} will be changed.", address.host), UpdateBlocker.settingsQuestion) }

    /// Installs the browser. An empty start page stands for the usual one. The backup is nil when only /system_ex was changed.
    func install(_ method: BrowserMethod, _ startPage: String, _ operation: Operation) throws -> (message: String, backup: ConsoleBackup?) {
        let page = startPage.trim()
        if !page.isEmpty && !Web.isAddress(page) { throw UserException(t("Enter an address that starts with http:// or https://.")) }
        if let problem = problem(method) { throw UserException(problem) }
        return try use(ConsoleFtp.connect(address, operation)) { ftp in
            if method == .system || (method == .automatic && missingSystem == nil) {
                if try makeSystemWritable(ftp, operation) {
                    try installToSystem(ftp, page, operation)
                    return (t("The web browser is installed. If it does not appear on the home screen, restart the PS5."), nil)
                }
                if method == .system { throw UserException(t("The FTP server cannot make /system_ex writable. Use the ftpsrv payload, or add the browser to app.db.")) }
                if let name = missingApp { throw BrowserFiles.app.missing(name) }
            }
            let backup = try installToDatabase(ftp, page, operation)
            return (Texts.sentences(t("The web browser was added to the home screen of all users."), UpdateBlocker.restartText), backup)
        }
    }

    /// Looks what is possible without changing anything.
    func check(_ operation: Operation) throws -> BrowserCheck {
        try use(ConsoleFtp.connect(address, operation)) { ftp in
            operation.log(t("Connected to {0}:{1}.", address.host, address.port))
            let hasDatabase = try ftp.exists(UpdateBlocker.appPath, operation)
            let hasSystem = try ftp.exists(Self.systemApps, operation)
            let isInstalled = try ftp.exists("\(Self.systemApps)/\(BrowserFiles.system.id)/manifest.json", operation)
            operation.log(hasDatabase ? t("app.db is there.") : t("The FTP server has no access to app.db."))
            operation.log(hasSystem ? t("/system_ex is there.") : t("The FTP server has no access to /system_ex."))
            let system = missingSystem
            let app = missingApp
            operation.log(system.map { t("Missing: {0}", $0) } ?? t("The files of the system app are complete: {0}", systemFolder?.location))
            operation.log(app.map { t("Missing: {0}", $0) } ?? t("The files of the entry are complete: {0}", appFolder?.location))
            if isInstalled { return BrowserCheck(message: t("The system app is already installed. Installing it again replaces its files."), isReady: true) }
            if (hasSystem && system == nil) || (hasDatabase && app == nil) { return BrowserCheck(message: t("The web browser can be installed."), isReady: true) }
            return BrowserCheck(message: t("The web browser cannot be installed yet. The log shows what is missing."), isReady: false)
        }
    }

    /// Asks the FTP server to make /system_ex writable. ftpsrv and FTPS5 know the command.
    private func makeSystemWritable(_ ftp: ConsoleFtp, _ operation: Operation) throws -> Bool {
        let (isAccepted, answer) = try ftp.tryCommand("MTRW", operation)
        operation.log(isAccepted ? t("/system_ex is writable.") : t("/system_ex cannot be made writable: {0}", answer))
        return isAccepted
    }

    /// Copies the system app. ``makeSystemWritable(_:_:)`` has to be called first.
    private func installToSystem(_ ftp: ConsoleFtp, _ startPage: String, _ operation: Operation) throws {
        guard let folder = systemFolder else { return }
        let kind = BrowserFiles.system
        for (i, name) in kind.names.enumerated() {
            try operation.report(i, kind.names.count, text: t("Uploading {0}", name.substringAfterLast("/")))
            var data = try kind.read(folder, name)
            if !startPage.isEmpty && name.hasSuffix("param.json") { data = try Self.withStartPage(data, startPage) }
            let target = "\(Self.systemApps)/\(kind.id)/\(name)"
            try ftp.write(target, data, operation)
            operation.log(target)
        }
        try operation.report(1, 1)
    }

    /// Adds the entry to app.db for all users and copies the picture. Returns the backup of app.db.
    private func installToDatabase(_ ftp: ConsoleFtp, _ startPage: String, _ operation: Operation) throws -> ConsoleBackup {
        let kind = BrowserFiles.app
        guard let folder = appFolder else { throw kind.missing(kind.names[0]) }
        let files = try kind.names.map { (path: "/data/apps/\(kind.id)/\($0)", data: try kind.read(folder, $0)) }
        let backup = try backups.create(address.host, Self.toolId, t("web browser added"))
        try use(ConsoleDatabase.download(ftp, UpdateBlocker.appPath, backup, operation)) { database in
            try database.change { try Self.addRows($0, startPage.isEmpty ? Self.startPage : startPage, operation.log) }
            // The picture goes first: an entry without picture would show an empty tile.
            for (path, data) in files {
                try ftp.write(path, data, operation)
                operation.log(path)
            }
            try database.upload(ftp, operation)
        }
        return backup
    }

    /// What the user has to know before app.db is changed.
    static var warning: String {
        Texts.sentences(
            t("Back up your saved games on the PS5 before app.db is changed, because a damaged database can make the console delete installed packages and saved games."),
            t("Then open the Settings and stay there until the PS5 is restarted.")
        )
    }

    /// Question before the original app.db goes back.
    static func restoreQuestion(_ backup: ConsoleBackup, _ host: String) -> String {
        let text = t(
            "The app.db from the backup \"{0}\" will be written to the PS5 at {1}. Apps that were installed since then will disappear from the home screen until the database is rebuilt.",
            backup.title, host
        )
        return Texts.sentences(text, UpdateBlocker.settingsQuestion)
    }

    /// Writes the original app.db to the console and returns a message for the user.
    static func restore(_ address: FtpAddress, _ backup: ConsoleBackup, _ operation: Operation) throws -> String {
        try use(ConsoleFtp.connect(address, operation)) { try backup.restore($0, operation) }
        return Texts.sentences(t("The original app.db is back on the PS5."), UpdateBlocker.restartText)
    }

    static func withStartPage(_ param: [UInt8], _ startPage: String) throws -> [UInt8] {
        let text = param.starts(with: [0xEF, 0xBB, 0xBF]) ? param.text(3) : param.text()
        guard var root = (try? ExactJson.parse(text, "param.json"))?.object else { throw FormatException(t("The param.json of the browser has an unknown format.")) }
        root["deeplinkUri"] = .text(startPage)
        return Array(ExactJson.write(.object(root), indent: "  ").utf8)
    }

    /// Adds the rows of the browser to app.db. Nothing is written when the database has an unknown layout.
    static func addRows(_ database: SqlDatabase, _ startPage: String, _ log: (String) -> Void) throws { try BrowserRows.add(database, startPage, log) }
}

/// The rows of the browser in app.db. Only the meaning of the rows of two firmware generations is known, so the number of columns has to match.
private enum BrowserRows {
    private static let id = BrowserFiles.app.id
    private static let title = "Internet browser"
    private static let concept = "cid:local:NPXS20102"
    private static let contentId = "IV9999-NPXS20102_00-XXXXXXXXXXXXXXXX"
    private static let hub = "pshome:gamehub?titleId=NPXS20102"
    private static let appFolder = "/system_ex/app/NPXS20102"
    private static let settings = "pssettings:play?mode=settings&function=update"
    private static let icon = "/user/data/apps/NPXS20102/icon0.png?ts=315532800"
    private static let oldDate = "1994-12-03 00:00:00.110"
    private static let promoteDate = "2022-06-15 09:58:16.693"
    private static let iconDate = "2022-10-12 13:16:03.571"
    private static let accessDate = "2022-06-15 10:00:35.132"
    private static let changeDate = "2022-10-03 09:08:36.703"

    static func add(_ database: SqlDatabase, _ startPage: String, _ log: (String) -> Void) throws {
        let tables = try database.query("SELECT name FROM sqlite_master WHERE type = 'table' ORDER BY name") { $0.text(0) ?? "" }
        let icons = tables.filter { $0.hasPrefix("tbl_iconinfo") }
        if !tables.contains("tbl_contentinfo") || !tables.contains("tbl_conceptmetadata") || icons.isEmpty {
            throw UserException(t("app.db has an unknown layout. Nothing was changed."))
        }

        try insert(database, "tbl_contentinfo", [contentRow(startPage)])
        try insert(database, "tbl_conceptmetadata", [conceptRow()])
        for table in icons { try insert(database, table, [iconRow(false), iconRow(true)]) }
        for table in tables where table.hasPrefix("tbl_concepticoninfo") { try insert(database, table, [conceptIconRow(false), conceptIconRow(true)]) }
        // Only the browser itself is noted. The order of the home screen and the entries of other titles stay as they are.
        for table in tables where table.hasPrefix("tbl_info") { try insert(database, table, [["nsx_content_flag_" + id, #"{"deleted":false,"pushed":true}"#]]) }
        log(t(icons.count, "app.db: the browser was added for {0} user.", "app.db: the browser was added for {0} users.", icons.count))
    }

    /// - Parameter layouts: The same row for every known number of columns.
    private static func insert(_ database: SqlDatabase, _ table: String, _ layouts: [[Any?]]) throws {
        let quoted = NotificationDatabase.quote(table)
        let columns = try database.query("PRAGMA table_info(\(quoted))") { _ in }.count
        guard let row = layouts.first(where: { $0.count == columns }) else {
            let known = Texts.anyOf(layouts.map { String($0.count) })
            throw UserException(t("The firmware of this console uses a different layout of app.db: {0} has {1} columns instead of {2}. Nothing was changed.", table, columns, known))
        }
        let places = row.map { _ in "?" }.joined(separator: ", ")
        if try database.execute("INSERT OR REPLACE INTO \(quoted) VALUES (\(places))", values: row) != 1 {
            throw UserException(t("The browser could not be added to {0}. Nothing was changed.", table))
        }
    }

    private static func empty(_ count: Int) -> [Any?] { [Any?](repeating: nil, count: count) }

    /// 58 values.
    private static func contentRow(_ startPage: String) -> [Any?] {
        var row: [Any?] = [id, contentId, title, appFolder, oldDate, 0, 2, nil, 100, 0, 22, 146, 0, nil, 0, 0, promoteDate, oldDate, "game"]
        row += empty(8)
        row += [0, 0, changeDate, 0, 1, 67_108_864, nil, 0, 0, 0, concept, startPage, hub, 0, 0, nil, icon, nil, nil, 0, nil, 0, 196_611, nil, nil, 4, 0, 0, nil, 0] as [Any?]
        row.append(appInformation())
        return row
    }

    /// 32 values.
    private static func conceptRow() -> [Any?] {
        let row: [Any?] = [concept, id, title, appFolder + "/sce_sys", accessDate, 847, 5, 0, 0, 146, 0, 1, 1, 2, 66_049, settings, hub, icon]
        return row + empty(14)
    }

    /// 72 values before firmware 4.00, 77 since then.
    private static func iconRow(_ isNew: Bool) -> [Any?] {
        var row: [Any?] = [id, title]
        if isNew { row += [concept, 0] as [Any?] }
        row += [iconDate, 847, nil, nil, nil, nil, oldDate, oldDate] as [Any?]
        if isNew { row.append(2) }
        row += [146, 1, 0, 0, settings, hub, 0, 0, 0, 0, 0, 4_295_163_907, contentId] as [Any?]
        return row + empty(isNew ? 51 : 49)
    }

    /// 53 values before firmware 4.00, 54 since then.
    private static func conceptIconRow(_ isNew: Bool) -> [Any?] {
        var row: [Any?] = [concept, 1, 0, title, iconDate, 847, nil, nil, 0, nil, oldDate, id, title, 0, nil, iconDate, 2194, 1, 1, 0, 0, 1, 0, nil, promoteDate, oldDate]
        row += [0, settings, hub, appFolder, icon, nil, nil, 1, 0, nil, nil, nil, nil, 0] as [Any?]
        if isNew { row.append(0) }
        row.append("0")
        return row + empty(12)
    }

    /// Numbers have type 0 and size 8, texts type 2 and their length.
    private static func field(_ key: String, _ data: Json, _ size: Int, _ type: Int) -> Json {
        .object(["data": data, "key": .text(key), "size": .number(size), "type": .number(type)])
    }

    private static func number(_ key: String, _ value: Int = 0) -> Json { field(key, .number(value), 8, 0) }

    private static func text(_ key: String, _ value: String) -> Json { field(key, .text(value), value.count, 2) }

    /// The column AppInfoJson: one object per value, sorted by key.
    private static func appInformation() -> String {
        let fields: [Json] = [
            number("#_access_index", 22), number("#_contents_status"), text("#_install_time", oldDate), text("#_last_access_time", accessDate), text("#_mtime", changeDate),
            text("#_promote_time", promoteDate), number("#_size"), number("#exit_type"), number("APP_TYPE"), number("ATTRIBUTE"), number("ATTRIBUTE2"), number("ATTRIBUTE3"),
            number("ATTRIBUTE_EXE"), number("ATTRIBUTE_INTERNAL"), number("CATEGORY_TYPE", 67_108_864), number("CONTENT_BADGE_TYPE"), text("CONTENT_ID", contentId),
            number("DISPLAYLOCATION", 146), number("DISP_LOCATION_1"), number("DISP_LOCATION_2"), number("DOWNLOAD_DATA_SIZE"), text("HUBAPP_URI", hub), number("MASS_SIZE"),
            text("METADATA_ID", "prior:shellapp"), number("NOTICE_SCREEN_VERSION"), number("PARENTAL_LEVEL"), number("PUBTOOL_VERSION"), number("SERVICE_LAUNCH_BUTTON_KEY_CODE"),
            text("TITLE", title), text("TITLE_01", title), text("TITLE_ID", id), number("USER_DEFINED_PARAM_1"), number("USER_DEFINED_PARAM_2"), number("USER_DEFINED_PARAM_3"),
            number("USER_DEFINED_PARAM_4"), number("_app_format_type", 1), number("_contents_ext_type"), number("_contents_location", 2), number("_current_slot"),
            number("_disable_live_detail"), number("_external_hdd_app_status"), number("_hdd_location"), number("_install_status"), number("_install_sub_status", 1),
            number("_install_version", 289_074_801_081_843_713), text("_local_concept_id", concept), number("_m2_device_id"), text("_metadata_path", appFolder + "/sce_sys"),
            number("_not_install_sub_status"), text("_org_path", appFolder), number("_path_changeinfo_info"), number("_path_icon0_info", -8_070_450_532_247_928_832),
            number("_path_icon0_info_time_stamp", 315_532_800), number("_path_info"), number("_path_info_2"), number("_path_pic0_info"), number("_path_pic0_info_time_stamp"),
            number("_path_pic1_info"), number("_path_pic1_info_time_stamp"), number("_path_promotion0_info"), number("_primary_title_sort", 196_611), number("_ps_platform"),
            number("_size_other_hdd"), number("_sort_priority", 6), number("_uninstallable"), number("_view_category"), number("sync_index", 195),
        ]
        let root: JsonObject = [
            "field_list": .list(fields), "mimeType": .number(0), "mimeTypeFormatVersion": .number(0), "parserId": .number(0), "promoterFormatVersion": .number(0),
        ]
        return ExactJson.write(.object(root))
    }
}
