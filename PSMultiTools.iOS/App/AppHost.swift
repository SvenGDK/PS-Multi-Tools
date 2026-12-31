import SwiftUI

/// Everything that exists once in the app.
@MainActor @Observable
final class AppHost {
    static let shared = AppHost()

    nonisolated static let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0"
    private static let sender = "ps5.pkg-sender"
    private static let library = "library"

    @ObservationIgnored let settings: SettingsStore
    @ObservationIgnored let output: OutputFolder
    @ObservationIgnored let jobs = JobCenter()
    @ObservationIgnored let downloads = DownloadCenter()
    @ObservationIgnored let navigator = Navigator()
    @ObservationIgnored let dialogs = Dialogs()
    @ObservationIgnored let pickers = Pickers()
    @ObservationIgnored let toasts = Toasts()
    /// Lists of game titles that the user has given to the app.
    @ObservationIgnored let dataFiles = DataFiles()
    @ObservationIgnored let tools: ToolRegistry
    /// Finds the newest files of the projects in the list.
    @ObservationIgnored let resolver = DownloadResolver()
    /// Payloads from the release pages of their projects.
    @ObservationIgnored private(set) lazy var payloads = PayloadStore(root: DiskFolder(AppFolders.caches.appendingPathComponent("Payloads").path), source: GitHubReleases(resolver: resolver))
    /// Original files of consoles from before a change, in the folder Backups of the output folder.
    @ObservationIgnored private(set) lazy var backups = ConsoleBackups(cache: TemporaryFiles.folder) { [output] isNeeded in
        isNeeded ? try output.open().folder("Backups") : try output.find()?.find("Backups") as? StorageFolder
    }

    private(set) var catalog = try! DownloadCatalog(downloads: "[]")
    private(set) var guides = try! GuideCatalog(guides: "[]")

    /// Changes with the language. The whole user interface is drawn again then.
    private(set) var textVersion = 0
    /// The root view reports the appearance of the system.
    var isSystemDark = true
    /// True while the user sees the app.
    var isVisible = false

    var palette: Palette { settings.current.theme.palette(isSystemDark: isSystemDark) }

    /// Address of the server for files without an official source, nil when neither the settings nor this version have one.
    var downloadServer: String? { catalog.mirrorOr(settings.current.downloadServer) }

    private init() {
        try? FileManager.default.createDirectory(at: AppFolders.support, withIntermediateDirectories: true)
        settings = SettingsStore(AppFolders.support)
        output = OutputFolder(settings)
        tools = ToolRegistry(allTools())
    }

    /// Called once at the start of the app.
    func start() {
        AppLog.start()
        ShownPaths.change.value = AppFolders.shown
        Web.userAgent = "PSMultiTools/" + Self.version
        InstallFiles.load.value = { try AppFiles.data("install/" + $0) }
        DiscFiles.load.value = { try AppFiles.data("discs/" + $0) }
        BuilderFiles.load.value = { try AppFiles.data("builder/" + $0) }
        PatchFiles.load.value = { try? AppFiles.data("patches/" + $0) }
        Languages.apply(settings)
        do {
            catalog = try DownloadCatalog(downloads: AppFiles.text("data/downloads.json") ?? "[]", mirror: AppFiles.text("data/mirror.txt"))
            guides = try GuideCatalog(guides: AppFiles.text("data/guides.json") ?? "[]")
        } catch {
            AppLog.error("app", "The lists of the app are damaged", error)
        }
        DispatchQueue.global().async { TemporaryFiles.clear() }
        Task { await dataFiles.load() }
        if settings.current.checksForUpdates { Updates.shared.check(isSilent: true) }
    }

    /// Called when the language of the app or of the system may have changed.
    func refreshLanguage() {
        let before = Texts.current
        Languages.apply(settings)
        if Texts.current != before { onLanguageChanged() }
    }

    func onLanguageChanged() {
        textVersion += 1
        navigator.restart()
        AppIconMenu.update()
    }

    /// Opens the page of a tool, with files when there are some.
    func openTool(_ id: String, _ files: [StorageEntry] = []) {
        if id == DownloadCenter.id {
            navigator.open(.downloads)
            return
        }
        guard let info = tools.find(id) else { return }
        let tool = tools.page(info)
        settings.update { $0.recentTools = Array(([id] + $0.recentTools.filter { $0 != id }).prefix(8)) }
        navigator.open(.tool(id))
        if !files.isEmpty { tool.open(files) }
    }

    /// Opens the page that has started a job.
    func openJob(_ job: Job) {
        if let entry = downloads.entryOf(job) { DownloadsState.shared.show(entry) }
        openTool(job.toolId)
    }

    /// Opens the library with the backups of one console.
    func openLibrary(_ console: ConsoleId) {
        openTool(Self.library)
        (tools.find(Self.library).map(tools.page) as? LibraryTool)?.show(console)
    }

    /// Adds a package from the internet to the list of the sender.
    func openLink(_ address: String) {
        openTool(Self.sender)
        (tools.find(Self.sender).map(tools.page) as? SenderTool)?.openAddress(address)
    }

    /// Tells the user about the end of a job when its page is not visible.
    func onJobEnd(_ job: Job) {
        let page = job.toolId == DownloadCenter.id ? Page.downloads : .tool(job.toolId)
        guard job.state != .cancelled, !(isVisible && navigator.current == page), let message = job.result?.message, !message.isEmpty else { return }
        if isVisible { toast(message, t("Show")) { self.openJob(job) } } else { Notifications.result(job) }
    }

    /// Shows a short message at the bottom of the screen.
    func toast(_ message: String, _ action: String? = nil, onAction: @escaping @MainActor () -> Void = {}) { toasts.show(message, action, onAction) }
}
