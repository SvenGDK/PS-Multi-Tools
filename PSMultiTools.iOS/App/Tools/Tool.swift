import SwiftUI

/// Headings on the tools page, in their order.
enum ToolGroup: CaseIterable, Identifiable, Sendable {
    case connection, packages, discImages, editors, files, sound, drives, system

    var id: Self { self }

    var label: String {
        switch self {
        case .connection: t("Console connection")
        case .packages: t("Packages")
        case .discImages: t("Disc images")
        case .editors: t("Editors")
        case .files: t("Files")
        case .sound: t("Sound and pictures")
        case .drives: t("Drives and memory cards")
        case .system: t("System files")
        }
    }
}

/// Describes a tool: where it is listed, how it is found and how its page is created. The IDs are the ones of the desktop program.
struct ToolInfo: Identifiable {
    let id: String
    private let title: String
    private let description: String
    let icon: AppIcon
    let group: ToolGroup
    let consoles: [ConsoleId]
    /// More words for the search.
    let keywords: String
    /// Files that the tool can open. It is offered when the user opens such a file.
    let accepts: Set<FileKind>
    let create: @MainActor (ToolInfo) -> Tool

    /// - Parameters:
    ///   - title: Marked text.
    ///   - description: Marked text: one sentence that says what the tool does.
    init(_ id: String, _ title: String, _ description: String, _ icon: AppIcon, _ group: ToolGroup, _ consoles: [ConsoleId], keywords: String = "", accepts: Set<FileKind> = [], create: @escaping @MainActor (ToolInfo) -> Tool) {
        self.id = id
        self.title = title
        self.description = description
        self.icon = icon
        self.group = group
        self.consoles = consoles
        self.keywords = keywords
        self.accepts = accepts
        self.create = create
    }

    var name: String { t(title) }

    var summary: String { t(description) }

    var consolesText: String { Texts.listOf(consoles.map(\.label)) }
}

/// All tools of the app.
@MainActor
final class ToolRegistry {
    /// The kinds of files that a tool can open, for worker threads.
    nonisolated static let accepted = Atomic<Set<FileKind>>([])

    let all: [ToolInfo]
    private var pages: [String: Tool] = [:]

    init(_ all: [ToolInfo]) {
        precondition(Set(all.map(\.id)).count == all.count, "Two tools have the same ID.")
        self.all = all
        Self.accepted.value = all.reduce(into: []) { $0.formUnion($1.accepts) }
    }

    func find(_ id: String) -> ToolInfo? { all.first { $0.id == id } }

    func of(_ console: ConsoleId) -> [ToolInfo] { all.filter { $0.consoles.contains(console) } }

    func accepting(_ kind: FileKind) -> [ToolInfo] { all.filter { $0.accepts.contains(kind) } }

    /// The object behind the page of a tool.
    func page(_ info: ToolInfo) -> Tool {
        if let page = pages[info.id] { return page }
        let page = info.create(info)
        pages[info.id] = page
        return page
    }
}

/// A tool with its state and page. There is one object for each tool, it is created with the first visit and stays until the app ends.
/// So inputs, results and running jobs survive when the user leaves the page, folds the device or turns it.
///
/// Subclasses are `@Observable`, too, override ``page`` and keep everything that the user types in their own properties.
@MainActor @Observable
class Tool {
    @ObservationIgnored let info: ToolInfo
    @ObservationIgnored let log = JobLog()

    /// The last job, also when it has ended.
    private(set) var job: Job?

    /// True from the start of a job until the page has its result and has done its own part. So nobody sees one without the other.
    private(set) var isBusy = false

    /// Outcome of the last job, or an error without a job.
    var result: ToolResult?

    init(_ info: ToolInfo) { self.info = info }

    /// The page of the tool, mostly a ``ToolPage``.
    var page: AnyView { AnyView(EmptyView()) }

    /// The second page, which lies above the first one as long as ``hasDetail`` is true.
    var detail: AnyView { AnyView(EmptyView()) }

    var hasDetail: Bool { false }

    /// The user has gone back from the second page.
    func closeDetail() {}

    /// False, with a message for the user, while a job of this tool is running.
    func isFree() -> Bool {
        if isBusy { AppHost.shared.toast(t("The page is still busy. Wait until the job is finished.")) }
        return !isBusy
    }

    /// Takes over files that the user has opened or shared with the app.
    func open(_ files: [StorageEntry]) {}

    /// The pages of this tool that the user sees. When an open page comes to the front again, iOS shows the new one before it removes the old one.
    @ObservationIgnored private var visiblePages: Set<UUID> = []

    final func pageAppeared(_ key: UUID) {
        visiblePages.insert(key)
        onShown()
    }

    final func pageDisappeared(_ key: UUID) {
        if visiblePages.remove(key) != nil && visiblePages.isEmpty { onHidden() }
    }

    /// The page is visible now.
    func onShown() {}

    /// The page is not visible any more. Jobs go on.
    func onHidden() {}

    /// Runs steps that wait for jobs or answers of the user. An error outside of a job belongs on the page, too.
    func launch(_ block: @escaping @MainActor () async throws -> Void) {
        Task { @MainActor in
            do {
                try await block()
            } catch is CancellationException {
            } catch {
                AppLog.error(info.id, "Error outside of a job", error)
                showError(error)
            }
        }
    }

    /// Runs a job and waits for its end. The page shows progress, log, result and errors. Only one job of a tool runs at a time.
    /// - Parameter work: Runs on a worker thread and may block. It must not read properties of the tool, so copy them before.
    /// - Returns: The result, or nil when the job has failed, was cancelled or another one is running.
    @discardableResult
    func perform(_ title: String, kind: JobKind = .work, keepLog: Bool = false, work: @escaping (Operation) throws -> ToolResult?) async -> ToolResult? {
        if isBusy { return nil }
        if !keepLog { log.clear() }
        result = nil
        if kind == .console, await !NetworkPermission.isAllowed() {
            result = ToolResult(describe(LocalNetworkException()), state: .bad)
            return nil
        }
        if isBusy { return nil }
        if kind != .short { Notifications.ask() }
        let ended: Job = await withCheckedContinuation { next in
            isBusy = true
            job = AppHost.shared.jobs.start(info.id, title, info.icon, kind, log, onEnd: { next.resume(returning: $0) }, work: work)
        }
        // The caller goes on without a pause, so what it changes appears together with the result.
        isBusy = false
        result = ended.result
        if kind != .short { AppHost.shared.onJobEnd(ended) }
        return ended.state == .done ? ended.result ?? ToolResult("") : nil
    }

    /// Runs a short job that gives a value, for example reading a file. Nil when it has failed or was cancelled. Then the page shows the reason.
    func load<T>(_ title: String, kind: JobKind = .short, work: @escaping (Operation) throws -> T) async -> T? {
        let value = Atomic<T?>(nil)
        let end = await perform(title, kind: kind) {
            value.value = try work($0)
            return nil
        }
        return end == nil ? nil : value.value
    }

    func cancel() {
        if let job { AppHost.shared.jobs.cancel(job) }
    }

    func showError(_ error: Error) { result = ToolResult(describe(error), state: .bad) }

    /// True when there is a progress, a result or a log to show.
    var hasPanel: Bool { (isBusy && job?.isShown == true) || result?.isEmpty == false || hasLog }

    /// False for a log that only repeats the result. It says nothing new.
    var hasLog: Bool {
        guard log.lines.count == 1 else { return !log.isEmpty }
        let line = log.lines[0].text
        return line != t("Canceled.") && line != t("Error: {0}", result?.message ?? "")
    }
}

/// Names and picture of a console.
struct ConsoleInfo: Identifiable {
    let id: ConsoleId
    let name: String
    let fullName: String
    private let text: String
    /// File name of the picture.
    let picture: String

    var description: String { t(text) }

    static let all = [
        ConsoleInfo(id: .ps5, name: "PS5", fullName: "PlayStation 5", text: mark("Backups, packages, payloads and console tools"), picture: "ps5"),
        ConsoleInfo(id: .ps4, name: "PS4", fullName: "PlayStation 4", text: mark("Packages, payloads and homebrew"), picture: "ps4"),
        ConsoleInfo(id: .ps3, name: "PS3", fullName: "PlayStation 3", text: mark("Backups, ISO and package tools, webMAN MOD"), picture: "ps3"),
        ConsoleInfo(id: .ps2, name: "PS2", fullName: "PlayStation 2", text: mark("Backups, disc image tools, memory cards and homebrew"), picture: "ps2"),
        ConsoleInfo(id: .ps1, name: "PS1", fullName: "PlayStation", text: mark("Backups, disc image tools and homebrew"), picture: "ps1"),
        ConsoleInfo(id: .psp, name: "PSP", fullName: "PlayStation Portable", text: mark("Backups, CSO and PBP tools, homebrew"), picture: "psp"),
        ConsoleInfo(id: .vita, name: "PS Vita", fullName: "PlayStation Vita", text: mark("Backups, packages and homebrew"), picture: "psv"),
        ConsoleInfo(id: .psx, name: "PSX DVR", fullName: "PSX (DESR)", text: mark("Install games and homebrew on the internal drive"), picture: "psx"),
    ]

    static func of(_ id: ConsoleId) -> ConsoleInfo { all.first { $0.id == id }! }

    /// The consoles that the app connects to.
    static let connected: [ConsoleId] = [.ps5, .ps4, .ps3]
}
