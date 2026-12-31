import Foundation

/// A value of homebrew.js that can be edited.
enum ScriptField: CaseIterable, Hashable {
    case name
    case description
    case program
    case arguments
    case environment
    case romFolder
    case mediaFolder

    var label: String {
        switch self {
        case .name: t("Name")
        case .description: t("Description")
        case .program: t("Program")
        case .arguments: t("Arguments")
        case .environment: t("Environment variables")
        case .romFolder: t("ROM folder")
        case .mediaFolder: t("Media folder")
        }
    }

    /// Explanation, "" when none is needed.
    var help: String {
        switch self {
        case .name, .description: ""
        case .program, .romFolder, .mediaFolder: t("Path inside the homebrew folder.")
        case .arguments: t("JavaScript strings with commas between them, for example '-fullscreen', '-joy'.")
        case .environment: t("JavaScript object, for example {HOME: '/data'}.")
        }
    }

    /// True for paths and JavaScript.
    var isCode: Bool { self != .name && self != .description }

    fileprivate func read(_ script: HomebrewScript) -> String? {
        switch self {
        case .name: script.name
        case .description: script.description
        case .program: script.payload
        case .arguments: script.arguments
        case .environment: script.environment
        case .romFolder: script.romFolder
        case .mediaFolder: script.mediaFolder
        }
    }

    fileprivate func write(_ script: HomebrewScript, _ value: String) throws {
        switch self {
        case .name: script.name = value
        case .description: script.description = value
        case .program: script.payload = value
        case .arguments: try script.setArguments(value)
        case .environment: try script.setEnvironment(value)
        case .romFolder: script.romFolder = value
        case .mediaFolder: script.mediaFolder = value
        }
    }

    /// True for a path that has nothing in front of it in the script.
    fileprivate func isComplete(_ script: HomebrewScript) -> Bool {
        switch self {
        case .program: script.isPayloadComplete
        case .romFolder: script.isRomFolderComplete
        case .mediaFolder: script.isMediaFolderComplete
        default: false
        }
    }
}

/// The two kinds of files that a homebrew can have in an own folder.
enum HomebrewContent: CaseIterable, Hashable {
    case roms
    case media

    /// The value of the script with the folder.
    var source: ScriptField { self == .roms ? .romFolder : .mediaFolder }
}

/// A homebrew in the list. The picture is a PNG file.
final class HomebrewEntry {
    let item: HomebrewItem
    let script: HomebrewScript?
    let icon: [UInt8]?
    let name: String

    /// The values that the script has as text. Others are calculated by the script and cannot be edited. Empty for a folder that only has an eboot.elf.
    let values: [ScriptField: String]
    /// Starts the homebrew. Nil when only the page of websrv can do that.
    let command: HomebrewCommand?

    init(item: HomebrewItem, script: HomebrewScript?, icon: [UInt8]?) {
        self.item = item
        self.script = script
        self.icon = icon
        var values: [ScriptField: String] = [:]
        if let script { for field in ScriptField.allCases { values[field] = field.read(script) } }
        self.values = values
        name = values[.name]?.nilIfEmpty ?? item.folderName
        command = HomebrewCommand.of(item, script)
    }

    /// Explanation of a value, "" when none is needed. The one for paths only fits those in the folder of the homebrew.
    /// - Parameter text: What the field has at the moment, also when it is not saved yet.
    func helpOf(_ field: ScriptField, _ text: String) -> String {
        Homebrew.isOwnPlace(text.trim(), script.map(field.isComplete) ?? false) ? "" : field.help
    }

    /// Ending that pictures of ROMs need: ".png" or ".jpg".
    var pictureExtension: String { script?.pictureExtension ?? ".jpg" }

    /// Folder of the ROMs or media files on the console, nil when the homebrew has none.
    func folderOf(_ content: HomebrewContent) -> String? {
        values[content.source]?.nilIfEmpty.map { Homebrew.contentFolder(item, $0, script.map(content.source.isComplete) ?? false) }
    }
}

/// What the page of the homebrew shows.
struct HomebrewState {
    var text = ""
    /// Nil while no console is connected.
    var entries: [HomebrewEntry]?

    var isConnected: Bool { entries != nil }
}

/// Manages the homebrew of the payload websrv: list, settings, icons, ROMs and media files. The connection stays open until `close` is called.
final class HomebrewManager: Closeable, @unchecked Sendable {
    private static let maxScript = 4 << 20
    private static let maxIcon = 16 << 20
    private let connection = Atomic<ConsoleFtp?>(nil)
    let state = StateValue(HomebrewState())

    /// Connects and reads the list. The entries appear at once, their names and icons one after the other.
    func connect(_ address: FtpAddress, _ operation: Operation) throws {
        close()
        state.value = HomebrewState(text: t("Connecting"))
        do {
            let ftp = try ConsoleFtp.connectToAny(address, operation)
            connection.value = ftp
            let items = try Homebrew.list(ftp, operation)
            state.value = HomebrewState(text: t("Connected to {0}:{1}", ftp.host, ftp.port), entries: items.map { HomebrewEntry(item: $0, script: nil, icon: nil) })
            for item in items {
                do {
                    replace(try read(ftp, item, operation))
                } catch let error as UserException {
                    // One unreadable file does not matter, a lost connection does.
                    if try !ftp.isAlive(operation) { throw error }
                }
            }
        } catch {
            if !state.value.isConnected { state.value = HomebrewState() }
            throw error
        }
    }

    /// Question before a homebrew is copied that the console has already. Nil when it is new.
    func updateQuestion(_ folder: StorageFolder) -> String? {
        let path = RemotePath.combine(Homebrew.mainFolder, folder.name)
        guard let entries = state.value.entries, entries.contains(where: { $0.item.path == path }) else { return nil }
        return t("{0} is already on the PS5. Its files are replaced. Other files in the folder are kept.", folder.name)
    }

    /// Copies a homebrew folder to the console and returns a message for the user.
    func install(_ folder: StorageFolder, _ operation: Operation) throws -> String {
        let isUpdate = updateQuestion(folder) != nil
        let ftp = try connected()
        let item = try Homebrew.install(ftp, folder, operation)
        let entry = try read(ftp, item, operation)
        change { [entry] + $0.filter { $0.item.path != item.path } }
        return isUpdate ? t("{0} was updated.", folder.name) : t("{0} was installed.", folder.name)
    }

    func deleteQuestion(_ entry: HomebrewEntry) -> String { t("{0} will be deleted from the PS5 with all its files, including ROMs and saved games.", entry.item.path) }

    func delete(_ entry: HomebrewEntry, _ operation: Operation) throws -> String {
        try connected().deleteFolder(entry.item.path, operation)
        change { $0.filter { $0.item.path != entry.item.path } }
        return t("{0} was deleted.", entry.name)
    }

    /// Saves a file of the console in a new backup before it changes: as it is now, not as the list shows it. Nothing happens when the console has no such file.
    /// - Parameters:
    ///   - tool: The tool that the backup belongs to.
    ///   - reason: What is about to change, for the list of the backups.
    func keepOriginal(_ path: String, _ tool: String, _ reason: String, _ backups: ConsoleBackups, _ operation: Operation) throws {
        let ftp = try connected()
        guard let original = try ftp.read(path, operation) else { return }
        try backups.create(ftp.host, tool, reason).add(RemotePath.nameOf(path), path, original)
    }

    /// Writes changed values into homebrew.js and returns a message for the user.
    func save(_ entry: HomebrewEntry, _ values: [ScriptField: String], _ operation: Operation) throws -> String {
        guard let before = entry.script?.toBytes() else { throw UserException(t("Not in this script")) }
        let script = HomebrewScript.parse(before)
        for field in ScriptField.allCases where entry.values[field] != nil {
            if let value = values[field] { try field.write(script, value.trim()) }
        }
        let data = script.toBytes()
        if data == before { return t("Nothing has changed.") }
        try connected().write(entry.item.scriptPath, data, operation)
        let fresh = HomebrewEntry(item: entry.item, script: script, icon: entry.icon)
        replace(fresh)
        return t("{0}: homebrew.js was saved.", fresh.name)
    }

    /// Replaces the icon and returns a message for the user. The picture has to be a PNG file.
    func replaceIcon(_ entry: HomebrewEntry, _ png: [UInt8], _ operation: Operation) throws -> String {
        try connected().write(entry.item.iconPath, png, operation)
        replace(HomebrewEntry(item: entry.item, script: entry.script, icon: png))
        return t("The icon of {0} was replaced.", entry.name)
    }

    /// The ROMs or media files of a homebrew.
    func files(_ entry: HomebrewEntry, _ content: HomebrewContent, _ operation: Operation) throws -> [FtpEntry] {
        guard let folder = entry.folderOf(content) else { return [] }
        return try Homebrew.listContent(connected(), folder, content == .roms, operation)
    }

    /// Question before files are copied that the console has already. Nil when all are new.
    func replaceQuestion(_ entry: HomebrewEntry, _ content: HomebrewContent, _ existing: [FtpEntry], _ files: [StorageFile]) -> String? {
        guard let folder = entry.folderOf(content) else { return nil }
        let paths = Set(existing.map(\.path))
        let names = files.map(\.name).filter { paths.contains(RemotePath.combine(folder, $0)) }
        return names.isEmpty ? nil : t("Already on the console: {0}. Files with the same name are replaced.", Texts.firstOf(names, most: 6))
    }

    /// Copies ROMs or media files to the console and returns a message for the user.
    func upload(_ entry: HomebrewEntry, _ content: HomebrewContent, _ files: [StorageFile], _ operation: Operation) throws -> String {
        let ftp = try connected()
        guard let folder = entry.folderOf(content) else { throw UserException(t("Not in this script")) }
        for (i, file) in files.enumerated() {
            let part = operation.part(Double(i) / Double(files.count), Double(i + 1) / Double(files.count))
            try use(file.open()) { try ftp.uploadFile($0, RemotePath.combine(folder, file.name), part) }
        }
        if files.count == 1 { return t("{0} was uploaded to the console.", files[0].name) }
        return t(files.count, "{0} file was uploaded to the console.", "{0} files were uploaded to the console.", files.count)
    }

    func deleteQuestion(_ file: FtpEntry, _ content: HomebrewContent) -> String {
        content == .roms ? t("{0} will be deleted from the PS5 together with its picture.", file.path) : t("{0} will be deleted from the PS5.", file.path)
    }

    func delete(_ file: FtpEntry, _ content: HomebrewContent, _ operation: Operation) throws {
        let ftp = try connected()
        if content == .roms { try Homebrew.deleteRom(ftp, file.path, operation) } else { try ftp.deleteFile(file.path, operation) }
    }

    /// The picture of a ROM, nil when it has none.
    func picture(_ entry: HomebrewEntry, _ rom: FtpEntry, _ operation: Operation) throws -> [UInt8]? {
        try Homebrew.readPicture(connected(), rom.path, entry.pictureExtension, operation)
    }

    /// Replaces the picture of a ROM. The data needs the format of ``HomebrewEntry/pictureExtension``.
    func replacePicture(_ entry: HomebrewEntry, _ rom: FtpEntry, _ picture: [UInt8], _ operation: Operation) throws {
        try connected().write(Homebrew.picturePath(rom.path, entry.pictureExtension), picture, operation)
    }

    func close() {
        let old = connection.run { current in
            defer { current = nil }
            return current
        }
        state.value = HomebrewState()
        old?.close()
    }

    private func connected() throws -> ConsoleFtp {
        guard let ftp = connection.value else { throw UserException(t("Connect to the PS5 first.")) }
        return ftp
    }

    private func change(_ block: ([HomebrewEntry]) -> [HomebrewEntry]) { state.update { HomebrewState(text: $0.text, entries: $0.entries.map(block)) } }

    private func replace(_ entry: HomebrewEntry) { change { $0.map { $0.item.path == entry.item.path ? entry : $0 } } }

    /// Loads the values and the icon of a homebrew.
    private func read(_ ftp: ConsoleFtp, _ item: HomebrewItem, _ operation: Operation) throws -> HomebrewEntry {
        let script = item.hasScript ? try ftp.read(item.scriptPath, operation, maxSize: Self.maxScript).map { HomebrewScript.parse($0) } : nil
        return HomebrewEntry(item: item, script: script, icon: try ftp.read(item.iconPath, operation, maxSize: Self.maxIcon))
    }
}
