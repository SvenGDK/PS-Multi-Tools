import SwiftUI

private let toolId = "ps5.websrv"

/// Manages the homebrew of the payload websrv: list, settings, icons, ROMs and media files.
@MainActor @Observable
final class HomebrewTool: Ps5FilesTool {
    /// The parts of an open homebrew.
    enum Part: CaseIterable {
        case settings, roms, media

        var content: HomebrewContent? {
            switch self {
            case .settings: nil
            case .roms: .roms
            case .media: .media
            }
        }

        var label: String {
            switch self {
            case .settings: t("Settings")
            case .roms: t("ROMs")
            case .media: t("Media files")
            }
        }
    }

    /// The files of the open part. The list is nil until the console has sent the first one.
    final class Listing {
        let folder: String
        let files: [FtpEntry]?
        let error: String?

        init(_ folder: String, files: [FtpEntry]? = nil, error: String? = nil) {
            self.folder = folder
            self.files = files
            self.error = error
        }
    }

    let console = ConsoleState(.ps5)
    let backups = ConsoleBackupList(toolId)
    @ObservationIgnored private let manager = HomebrewManager()
    @ObservationIgnored private(set) lazy var pictures = RomPictures(manager)
    @ObservationIgnored private var following: Closeable?

    /// What the page shows. While the app reads the list once more, the old one stays visible.
    private(set) var state = HomebrewState()
    /// The console of the list. All tools share the address field, so it can name another one by now.
    private(set) var connected: ConsoleAddress?
    @ObservationIgnored private var isReadingAgain = false

    /// Folder of the open homebrew on the console, nil for the list.
    private(set) var opened: String?
    private(set) var part = Part.settings
    private(set) var listing: Listing?
    /// Path of the file whose row is open.
    private(set) var openFile: String?
    var filter = ""
    /// Path of the file whose row shows the progress of the running job. Nil when it stands at the top of the page.
    private(set) var jobFile: String?
    /// Why the last job of the open file has failed.
    private(set) var fileProblem: String?
    /// Changed values by the folder of their homebrew. They stay until the user saves or undoes them.
    private(set) var drafts: [String: [ScriptField: String]] = [:]
    /// True when the page has two columns. The page that is on the screen tells it, because a covered one does not notice when the user unfolds the device.
    var isWide = false

    override var page: AnyView { AnyView(HomebrewPage(tool: self)) }
    override var detail: AnyView { AnyView(HomebrewDetailsPage(tool: self)) }
    override var hasDetail: Bool { !isWide && entry != nil }

    override init(_ info: ToolInfo) {
        super.init(info)
        following = manager.state.follow { [weak self] _ in self?.takeState() }
    }

    override func onShown() { launch { [self] in await backups.refresh() } }

    private func takeState() {
        let next = manager.state.value
        if isReadingAgain {
            guard let entries = next.entries else { return }
            // Names and icons arrive one after the other. Until then the old ones stay on the page.
            let old = state.entries ?? []
            state = HomebrewState(text: next.text, entries: entries.map { entry in entry.script == nil && entry.icon == nil ? old.first { $0.item == entry.item } ?? entry : entry })
            return
        }
        state = next
        // Without a list there is nothing to go back to.
        if !next.isConnected { opened = nil }
    }

    /// The open homebrew.
    var entry: HomebrewEntry? { state.entries?.first { $0.item.path == opened } }

    // MARK: Connection

    func connect() {
        launch { [self] in
            guard isFree(), let address = addressOf(console, isHidden: state.isConnected) else { return }
            if address.host != connected?.host {
                // The changes belong to the console of the old list.
                let count = drafts.values.reduce(0) { $0 + $1.count }
                let question = t(count, "{0} change on this page will be lost.", "{0} changes on this page will be lost.", count)
                if count > 0, await !AppHost.shared.dialogs.confirm(t("Connect"), question, t("Connect"), isDangerous: true) { return }
                drafts = [:]
                opened = nil
                state = HomebrewState()
            }
            await read(address, isPulled: false)
        }
    }

    /// Reads the list of the same console again.
    func refresh() async {
        guard isFree(), let connected else { return }
        await read(connected, isPulled: true)
    }

    private func read(_ address: ConsoleAddress, isPulled: Bool) async {
        connected = address
        isReadingAgain = state.isConnected
        let manager = manager
        await read(t("Connecting"), isPulled: isPulled) { try manager.connect(address.ftp, $0) }
        isReadingAgain = false
        takeState()
        if let entries = state.entries { drafts = drafts.filter { path, _ in entries.contains { $0.item.path == path } } }
        listing = nil
        part = .settings
        pictures.clear()
    }

    /// The console of the list. Without a list it is the one of the address field.
    private func currentAddress() -> ConsoleAddress? { state.isConnected ? connected : addressOf(console, isHidden: false) }

    // MARK: Pages

    func open(_ entry: HomebrewEntry) {
        if opened == entry.item.path { return }
        forgetResult()
        opened = entry.item.path
        part = .settings
        listing = nil
        openFile = nil
    }

    func closeEntry() {
        forgetResult()
        opened = nil
        openFile = nil
    }

    override func closeDetail() { closeEntry() }

    /// The parts that a homebrew has. The app cannot list a folder whose name only the script knows.
    func partsOf(_ entry: HomebrewEntry) -> [Part] {
        Part.allCases.filter { part in
            guard let content = part.content else { return true }
            return entry.folderOf(content).map { !Self.isCalculated($0) } ?? false
        }
    }

    func choose(_ next: Part, _ entry: HomebrewEntry) {
        part = next
        openFile = nil
        filter = ""
        if let content = next.content { launch { [self] in await loadFiles(entry, content) } }
    }

    func loadFiles(_ entry: HomebrewEntry, _ content: HomebrewContent) async {
        guard let folder = entry.folderOf(content) else { return }
        // The old list stays visible until the new one is there.
        let current = Listing(folder, files: listing?.folder == folder ? listing?.files : nil)
        listing = current
        let manager = manager
        let found: Listing
        do {
            found = Listing(folder, files: try await inBackgroundThrowing { try manager.files(entry, content, Operation()) })
        } catch {
            found = Listing(folder, error: describe(error))
        }
        // The user can be on another part already.
        if listing === current { listing = found }
    }

    func toggle(_ file: FtpEntry) {
        openFile = openFile == file.path ? nil : file.path
        fileProblem = nil
    }

    // MARK: Values of the script

    func edit(_ entry: HomebrewEntry, _ field: ScriptField, _ text: String) {
        var values = drafts[entry.item.path] ?? [:]
        values[field] = text == entry.values[field] ? nil : text
        drafts[entry.item.path] = values.isEmpty ? nil : values
    }

    /// The changed value of a field, nil while it is the one of the script.
    func draftOf(_ entry: HomebrewEntry, _ field: ScriptField) -> String? { drafts[entry.item.path]?[field] }

    func undoAll(_ entry: HomebrewEntry) { drafts[entry.item.path] = nil }

    /// What is wrong with the code in a field. An open bracket would break the whole script.
    static func problemOf(_ field: ScriptField, _ text: String) -> String? {
        let script = HomebrewScript.parse("const ARGS = [];\nconst ENVVARS = {};")
        do {
            if field == .arguments { try script.setArguments(text) }
            if field == .environment { try script.setEnvironment(text) }
            return nil
        } catch {
            return describe(error)
        }
    }

    private func confirmReplacement(_ title: String, _ path: String, _ host: String, _ action: String) async -> Bool {
        await AppHost.shared.dialogs.confirm(title, t("This replaces {0} on the PS5 at {1}. The app saves the original on this device first.", path, host), action)
    }

    /// Saves a file of the console in a new backup before it changes. Nothing happens when the console does not have it.
    private nonisolated static func keepOriginal(_ address: FtpAddress, _ path: String, _ name: String, _ reason: String, _ store: ConsoleBackups, _ operation: Operation) throws {
        guard let original = try operation.guarded(ConsoleFtp.connectToAny(address, operation), { try $0.read(path, operation) }) else { return }
        try store.create(address.host, toolId, reason).add(name, path, original)
    }

    func save(_ entry: HomebrewEntry) {
        launch { [self] in
            guard let address = connected?.ftp else { return }
            let changes = drafts[entry.item.path] ?? [:]
            if changes.contains(where: { Self.problemOf($0.key, $0.value) != nil }) { return }
            if await !confirmReplacement(t("Save homebrew.js"), entry.item.scriptPath, address.host, t("Save")) { return }
            let manager = manager, store = AppHost.shared.backups, values = entry.values.merging(changes) { $1 }
            let isSaved = await perform(t("Save homebrew.js"), kind: .console) { operation in
                try Self.keepOriginal(address, entry.item.scriptPath, Homebrew.scriptName, t("homebrew.js of {0} changed", entry.name), store, operation)
                return ToolResult(try manager.save(entry, values, operation))
            } != nil
            if isSaved { drafts[entry.item.path] = nil }
            await backups.refresh()
        }
    }

    func replaceIcon(_ entry: HomebrewEntry) { launch { [self] in if let picture = try await ChosenPicture.ask(t("Replace icon")) { await replaceIcon(entry, picture) } } }

    func replaceIcon(_ entry: HomebrewEntry, _ picture: ChosenPicture) async {
        guard let address = connected?.ftp else { return }
        if await !confirmReplacement(t("Replace icon"), entry.item.iconPath, address.host, t("Replace")) { return }
        let manager = manager, store = AppHost.shared.backups
        await perform(t("Replace icon"), kind: .console) { operation in
            let png = try HomebrewPictures.convert(picture.read(), HomebrewPictures.icon, isPng: true)
            try Self.keepOriginal(address, entry.item.iconPath, "icon0.png", t("icon of {0} replaced", entry.name), store, operation)
            return ToolResult(try manager.replaceIcon(entry, png, operation))
        }
        await backups.refresh()
    }

    func restore() {
        launch { [self] in
            guard let address = currentAddress()?.ftp, let backup = await backups.choose() else { return }
            let question = t(
                "The files from the backup \"{0}\" will be written to the PS5 at {1}. Changes that the console has made since then will be lost.", backup.title, address.host
            )
            if await !AppHost.shared.dialogs.confirm(t("Restore the backup"), question, t("Restore"), isDangerous: true) { return }
            let isConnected = state.isConnected, manager = manager
            isReadingAgain = isConnected
            await perform(t(mark("name of a running job", "Restore a backup")), kind: .console) { operation in
                // Without `guarded`: after "Cancel" the connection still has to remove the unfinished file.
                try use(ConsoleFtp.connectToAny(address, operation)) { try backup.restore($0, operation) }
                // The page shows the restored values.
                if isConnected { try manager.connect(address, operation) }
                return ToolResult(t("The original files are back on the PS5."))
            }
            isReadingAgain = false
            takeState()
            pictures.clear()
        }
    }

    // MARK: The homebrew itself

    func install() { launch { [self] in if let folder = await AppHost.shared.pickers.folder() { await install(folder) } } }

    /// Copies a homebrew folder to the console.
    func install(_ folder: StorageFolder) async {
        let problem: String?
        do { problem = try await inBackgroundThrowing { try Homebrew.checkFolder(folder) } } catch { problem = describe(error) }
        if let problem {
            refuse(problem)
            return
        }
        let update = manager.updateQuestion(folder), dialogs = AppHost.shared.dialogs
        let isAllowed = if let update {
            await dialogs.confirm(t("Update the homebrew"), update, t(mark("button", "Update")))
        } else {
            await dialogs.confirm(t("Install {0}", folder.name), t("This copies the folder to {0} on the PS5.", Homebrew.mainFolder), t("Install"))
        }
        if !isAllowed { return }
        let manager = manager
        if await perform(t("Install {0}", folder.name), kind: .console, work: { ToolResult(try manager.install(folder, $0)) }) == nil { return }
        takeState()
        // The user can be on another page by now.
        if AppHost.shared.navigator.current != .tool(toolId) { return }
        opened = RemotePath.combine(Homebrew.mainFolder, folder.name)
        part = .settings
    }

    func delete(_ entry: HomebrewEntry) {
        launch { [self] in
            if await !AppHost.shared.dialogs.confirm(t("Delete the homebrew"), manager.deleteQuestion(entry), t("Delete"), isDangerous: true) { return }
            let manager = manager
            if await perform(t("Delete {0}", entry.name), kind: .console, work: { ToolResult(try manager.delete(entry, $0)) }) == nil { return }
            drafts[entry.item.path] = nil
            if opened == entry.item.path { opened = nil }
        }
    }

    // MARK: ROMs and media files

    func upload(_ entry: HomebrewEntry, _ content: HomebrewContent) { launch { [self] in await upload(entry, content, AppHost.shared.pickers.files()) } }

    func upload(_ entry: HomebrewEntry, _ content: HomebrewContent, _ files: [StorageFile]) async {
        guard !files.isEmpty, let folder = entry.folderOf(content) else { return }
        let dialogs = AppHost.shared.dialogs
        let isAllowed: Bool
        if let replaced = manager.replaceQuestion(entry, content, listing?.files ?? [], files) {
            isAllowed = await dialogs.confirm(t("Replace files"), replaced, t("Replace"))
        } else {
            let size = ByteSize.format(files.reduce(0) { $0 + $1.size })
            let question = t(files.count, "This copies {0} file ({1}) to {2} on the PS5.", "This copies {0} files ({1}) to {2} on the PS5.", files.count, size, folder)
            isAllowed = await dialogs.confirm(t("Add files"), question, t("Add files"))
        }
        if !isAllowed { return }
        let manager = manager
        await perform(t(mark("name of a running job", "Upload files")), kind: .console) { ToolResult(try manager.upload(entry, content, files, $0)) }
        // Also after a failure, because some of the files can be there. The new ones can be pictures of ROMs.
        pictures.clear()
        if opened == entry.item.path && part.content == content { await loadFiles(entry, content) }
    }

    /// Runs a job for the open file. Its row shows the progress and the problem, so the list keeps its place.
    private func performFor(_ file: FtpEntry, _ title: String, _ work: @escaping (Operation) throws -> ToolResult) async -> Bool {
        if !isFree() { return false }
        jobFile = file.path
        fileProblem = nil
        let isDone = await perform(title, kind: .console, work: work) != nil
        jobFile = nil
        let isFailure = !isDone && job?.state != .cancelled
        // The user can be elsewhere by now. Then the problem stays at the top of the page.
        if isFailure && openFile != file.path { return false }
        if isFailure { fileProblem = result?.message } else if let result { AppHost.shared.toast(result.message) }
        forgetResult()
        return isDone
    }

    func deleteFile(_ content: HomebrewContent, _ file: FtpEntry) {
        launch { [self] in
            if await !AppHost.shared.dialogs.confirm(t("Delete the file"), manager.deleteQuestion(file, content), t("Delete"), isDangerous: true) { return }
            let manager = manager
            let isDeleted = await performFor(file, t("Delete {0}", file.name)) {
                try manager.delete(file, content, $0)
                return ToolResult(t("{0} was deleted.", file.name))
            }
            if isDeleted, let old = listing { listing = Listing(old.folder, files: old.files?.filter { $0.path != file.path }, error: old.error) }
        }
    }

    func replacePicture(_ entry: HomebrewEntry, _ rom: FtpEntry) {
        let title = titleFor(rom)
        launch { [self] in if let picture = try await ChosenPicture.ask(title) { await replacePicture(entry, rom, picture) } }
    }

    private func titleFor(_ rom: FtpEntry) -> String { pictures.cached(rom) == nil ? t("Add picture") : t("Replace picture") }

    func replacePicture(_ entry: HomebrewEntry, _ rom: FtpEntry, _ picture: ChosenPicture) async {
        guard let address = connected?.ftp else { return }
        let title = titleFor(rom), isNew = pictures.cached(rom) == nil
        let backupText = isNew ? nil : t("The app saves the old picture on this device first.")
        let question = Texts.sentences(t("{0} will be the picture of {1} on the PS5.", picture.name, rom.name), backupText)
        if await !AppHost.shared.dialogs.confirm(title, question, t("Save")) { return }
        let manager = manager, store = AppHost.shared.backups
        _ = await performFor(rom, title) { operation in
            let data = try HomebrewPictures.convert(picture.read(), HomebrewPictures.rom, isPng: entry.pictureExtension == ".png")
            let path = Homebrew.picturePath(rom.path, entry.pictureExtension)
            try Self.keepOriginal(address, path, RemotePath.nameOf(path), t("picture of {0} replaced", rom.name), store, operation)
            try manager.replacePicture(entry, rom, data, operation)
            return ToolResult(t("The PS5 has the new picture of {0}.", rom.name))
        }
        // Also after a failure, because the console can have the new picture already.
        pictures.forget(rom)
        await backups.refresh()
    }

    // MARK: Starting

    /// Opens a page of websrv in the browser of this device.
    func browse(_ path: String) {
        launch { [self] in
            guard isFree(), let address = currentAddress() else { return }
            if await !NetworkPermission.isAllowed() {
                refuse(describe(LocalNetworkException()))
                return
            }
            let host = address.host
            if let page = await load(t("Open websrv"), work: { _ in try WebSrv.pageAddress(host, path) }) { FileActions.browse(page) }
        }
    }

    func start(_ entry: HomebrewEntry, _ command: HomebrewCommand) {
        launch { [self] in
            guard let host = connected?.host else { return }
            let title = t("Start {0}", entry.name)
            if !command.isBackground, await !AppHost.shared.dialogs.confirm(title, t("A running game ends without saving."), t("Start")) { return }
            await perform(title, kind: .console) {
                try WebSrv.start(host, command, $0)
                return ToolResult(t("{0} is starting on the console.", entry.name))
            }
        }
    }

    /// True for a text with variables, for example "${window.workingDir}/media". Only the script knows its value.
    private static func isCalculated(_ value: String) -> Bool { value.contains("${") }
}
