import SwiftUI

/// Downloads files of the list and extracts archives, at most three at the same time.
@MainActor @Observable
final class DownloadCenter {
    nonisolated static let id = "downloads"
    private nonisolated static let folder = "Downloads"
    private nonisolated static let mostLookedAt = 200
    private nonisolated static let mostOffered = 6

    @ObservationIgnored private let turns = Turns(3)
    private var jobs: [String: Job] = [:]
    @ObservationIgnored private var entries: [ObjectIdentifier: DownloadEntry] = [:]

    private func key(_ entry: DownloadEntry) -> String { "\(entry.console.rawValue) \(entry.category) \(entry.title) \(entry.version)" }

    /// The last job of an entry, nil when there was none.
    func jobOf(_ entry: DownloadEntry) -> Job? { jobs[key(entry)] }

    func entryOf(_ job: Job) -> DownloadEntry? { entries[ObjectIdentifier(job)] }

    func start(_ entry: DownloadEntry) {
        let turns = turns, host = AppHost.shared, server = host.downloadServer
        run(entry, t(entry.title), .download) { operation in
            try turns.take(operation) { try Self.download(entry, server, host.resolver, host.output, host.dialogs, operation) }
        }
    }

    /// Removes the result of a finished job from the list.
    func close(_ entry: DownloadEntry) {
        if jobs[key(entry)]?.isActive == false { jobs[key(entry)] = nil }
    }

    private func run(_ entry: DownloadEntry, _ title: String, _ icon: AppIcon, _ work: @escaping (Operation) throws -> ToolResult) {
        if jobs[key(entry)]?.isActive == true { return }
        Notifications.ask()
        let job = AppHost.shared.jobs.start(Self.id, title, icon, .work, JobLog(), onEnd: { [weak self] job in
            if job.state == .cancelled { self?.close(entry) }
            AppHost.shared.onJobEnd(job)
        }, work: work)
        jobs[key(entry)] = job
        entries[ObjectIdentifier(job)] = entry
    }

    private nonisolated static func download(_ entry: DownloadEntry, _ server: String?, _ resolver: DownloadResolver, _ output: OutputFolder, _ dialogs: Dialogs, _ operation: Operation) throws -> ToolResult {
        try operation.begin(t("Connecting"))
        let found = try resolver.resolve(entry, server, operation: operation)
        let download = FileDownload()
        let remote = try download.probe(found.url, operation: operation)
        let folder = try output.open().folder(folder)
        let wanted = FileNames.clean(found.fileName ?? remote.fileName)
        guard let name = try dialogs.ask(operation, { await $0.nameFor(folder, wanted) }) else { throw CancellationException() }
        let file = try download.download(found.url, folder, name, operation, sha256: found.sha256)
        var actions: [ResultAction] = []
        if ArchiveExtractor.isArchive(name) { actions.append(ResultAction(label: t("Extract"), icon: .fileArchive) { AppHost.shared.downloads.extract(entry, file, folder) }) }
        if hasTool(file) { actions.append(openAction(t("Open with"), file)) }
        return ToolResult(t("{0} was downloaded.", found.titleOf(entry)), files: [file], actions: actions)
    }

    private nonisolated static func openAction(_ label: String, _ file: StorageFile) -> ResultAction { ResultAction(label: label, icon: .wrench) { FileOpener.open([file]) } }

    private nonisolated static func hasTool(_ file: StorageFile) -> Bool {
        let kind = FileInspector.identify(file)
        return ToolRegistry.accepted.value.contains(kind)
    }

    /// Extracts an archive into a new folder with its name, next to it.
    private func extract(_ entry: DownloadEntry, _ archive: StorageFile, _ folder: StorageFolder) {
        run(entry, t("Extract {0}", archive.name), .fileArchive) { operation in
            let target = try folder.folder(folder.uniqueName(ArchiveExtractor.folderName(archive.name), isFolder: true))
            let count: Int
            do {
                count = try ArchiveExtractor.extract(archive, target, operation)
            } catch {
                quietly { try target.delete() }
                throw error
            }
            // Payloads, packages and other files that a tool of the app can use are one tap away.
            let usable = try target.walk(operation).compactMap { $0.entry as? StorageFile }.prefix(Self.mostLookedAt).filter(Self.hasTool).prefix(Self.mostOffered)
            return ToolResult(t(count, "{0} file was extracted.", "{0} files were extracted.", count), files: [target], actions: usable.map { Self.openAction($0.name, $0) })
        }
    }
}
