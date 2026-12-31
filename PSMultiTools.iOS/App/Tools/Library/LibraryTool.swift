import Darwin
import SwiftUI

/// The backups of all consoles in the folders that the user has chosen.
@MainActor @Observable
final class LibraryTool: Tool {
    /// What the page says about a file or folder that cannot be read.
    struct Skipped: Identifiable {
        let id: String
        let path: String
        let reason: String
    }

    /// What the page shows.
    struct Shown {
        /// False until the folders are read for the first time.
        var isComplete = false
        var consoles: [(id: ConsoleId, count: Int)] = []
        var total = 0
        var filters: [LibraryFilter] = []
        var entries: [LibraryEntry] = []
    }

    /// Everything that was found, by its place, and the folders of the list that contain it. A folder can be a part of another one.
    private struct Found<T> {
        private var items: [String: (folders: Set<String>, value: T)] = [:]

        var isEmpty: Bool { items.isEmpty }

        var values: [T] { items.values.map(\.value) }

        subscript(_ key: String) -> T? { items[key]?.value }

        mutating func add(_ key: String, _ folder: String, _ value: T) { items[key] = ((items[key]?.folders ?? []).union([folder]), value) }

        mutating func change(_ key: String, _ value: T) { items[key]?.value = value }

        /// Takes away what is only in this folder.
        mutating func leave(_ folder: String) {
            for (key, item) in items where item.folders.contains(folder) { items[key] = item.folders.count == 1 ? nil : (item.folders.subtracting([folder]), item.value) }
        }
    }

    private static let orderKey = "library.order"

    @ObservationIgnored private let scanner: LibraryScanner
    @ObservationIgnored private let dataCenter = PsxDataCenter(folder: DiskFolder(AppFolders.caches.appendingPathComponent("games").path))
    @ObservationIgnored let covers: CoverLoader

    @ObservationIgnored private var items = Found<LibraryEntry>()
    @ObservationIgnored private var problems = Found<Skipped>()
    private(set) var shown = Shown()
    private(set) var skipped: [Skipped] = []
    /// Why a folder of the list cannot be read now, by its address.
    private(set) var missing: [String: String] = [:]

    private(set) var console: ConsoleId?
    private(set) var filter = LibraryList.all
    private(set) var search = ""
    private(set) var order: LibraryOrder
    /// The backup with its details on the page.
    private(set) var selected: LibraryEntry?

    /// Only the newest calculation is shown.
    @ObservationIgnored private var calculation = 0
    @ObservationIgnored private var hasRead = false
    /// The folders are read to their end.
    @ObservationIgnored private var isComplete = false
    /// Another tool may have changed files of the library.
    @ObservationIgnored private var isOld = false
    @ObservationIgnored private var details: Operation?

    override init(_ info: ToolInfo) {
        scanner = LibraryScanner(foundIds: FoundIds(folder: DiskFolder(AppFolders.support.appendingPathComponent("library").path)))
        covers = CoverLoader(scanner, DiskFolder(AppFolders.caches.appendingPathComponent("covers").path))
        order = AppHost.shared.settings.value(Self.orderKey).flatMap(LibraryOrder.init) ?? .title
        super.init(info)
    }

    override var page: AnyView { AnyView(LibraryPage(tool: self)) }

    override func onShown() {
        if isBusy || folders.isEmpty { return }
        if !hasRead || isOld { return readAgain() }
        // The user may have connected the drive in the meantime.
        let gone = folders.filter { missing[$0.address] != nil }
        if !gone.isEmpty { launch { await self.read(gone, replaces: false) } }
    }

    /// Shows the backups of one console, or of all with nil.
    func show(_ console: ConsoleId?) {
        self.console = console
        filter = LibraryList.all
        refresh()
    }

    func choose(_ filter: String) {
        self.filter = filter
        refresh()
    }

    func find(_ text: String) {
        if text == search { return }
        search = text
        refresh()
    }

    func sort(_ order: LibraryOrder) {
        self.order = order
        AppHost.shared.settings.setValue(Self.orderKey, order.rawValue)
        refresh()
    }

    // Folders

    var folders: [LibraryFolder] { AppHost.shared.settings.current.libraryFolders }

    /// Lets the user choose a folder and reads it. Returns false when the page has nothing new to show.
    /// - Parameter old: A folder that is gone. The new one takes its place in the list.
    @discardableResult
    func addFolder(insteadOf old: LibraryFolder? = nil) async -> Bool {
        guard let folder = await AppHost.shared.pickers.folder() as? DiskFolder, !isBusy else { return false }
        let known = folders.filter { $0 != old }
        let found: Result<String?, Error> = await inBackground {
            Result {
                // iOS gives a folder another bookmark each time, so the places are compared.
                let path = AppFolders.clean(folder.path)
                if known.contains(where: { (try? Bookmarks.folder($0.address)).map { AppFolders.clean($0.path) } == path }) { return nil }
                return try Bookmarks.save(URL(fileURLWithPath: folder.path, isDirectory: true))
            }
        }
        guard let address = try? found.get() else {
            guard case let .failure(error) = found else { return false }
            showError(error)
            return true
        }
        let added = LibraryFolder(address: address, name: folder.location)
        // A folder that has the same name as one that is gone is the same one.
        let replaced = old ?? known.first { missing[$0.address] != nil && $0.name == added.name }
        if let replaced { forget(replaced) }
        AppHost.shared.settings.update { settings in
            if let place = settings.libraryFolders.firstIndex(where: { $0 == replaced }) { settings.libraryFolders[place] = added } else { settings.libraryFolders.append(added) }
        }
        hasRead = true
        launch { await self.read([added], replaces: false) }
        return true
    }

    func removeFolder(_ folder: LibraryFolder) {
        AppHost.shared.settings.update { $0.libraryFolders.removeAll { $0 == folder } }
        forget(folder)
        refresh()
    }

    private func forget(_ folder: LibraryFolder) {
        items.leave(folder.address)
        problems.leave(folder.address)
        missing[folder.address] = nil
        if let selected, items[selected.key] == nil { select(nil) }
    }

    func readAgain() { launch { await self.readAll() } }

    func readAll() async {
        if isBusy { return }
        hasRead = true
        isOld = false
        covers.reset()
        await read(folders, replaces: true)
    }

    /// The titles of PS1 and PS2 games come from lists that the user can add later.
    func readNewTitles() {
        if hasRead && !isBusy && items.values.contains(where: \.isNamedByFile) { readAgain() }
    }

    /// Reads folders.
    /// - Parameter replaces: What was found before stays visible until everything is read again. New entries are added at once.
    private func read(_ chosen: [LibraryFolder], replaces: Bool) async {
        await TitleLists.wait()
        if isBusy { return }
        let found = Atomic<[(String, LibraryEntry)]>([]), unreadable = Atomic<[(String, SkippedBackup)]>([]), gone = Atomic<[(String, String)]>([])
        let isLive = !replaces || items.isEmpty
        var next = Found<LibraryEntry>()
        for folder in chosen { missing[folder.address] = nil }
        if replaces {
            problems = Found()
            missing = [:]
            skipped = []
        }

        func take() {
            for (folder, item) in unreadable.takeAll() { problems.add(item.entry.identity, folder, Skipped(id: item.entry.identity, path: item.path, reason: item.reason)) }
            for (folder, reason) in gone.takeAll() { missing[folder] = reason }
            let new = found.takeAll()
            if isLive { for (folder, entry) in new { items.add(entry.key, folder, entry) } } else { for (folder, entry) in new { next.add(entry.key, folder, entry) } }
            if (isLive && !new.isEmpty) || problems.values.count != skipped.count { refresh() }
        }

        let collector = Task {
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(300))
                if !Task.isCancelled { take() }
            }
        }
        let scanner = scanner, consoles = Set(ConsoleId.allCases)
        let hasEnded = await load(t("Reading folders")) { operation in
            for (i, place) in chosen.enumerated() {
                let part = operation.part(Double(i) / Double(chosen.count), Double(i + 1) / Double(chosen.count))
                do {
                    try scanner.scan(Self.open(place), consoles, part) { entry in
                        found.run { $0.append((place.address, entry)) }
                    } _: { item in
                        unreadable.run { $0.append((place.address, item)) }
                    }
                } catch {
                    if error is CancellationException { throw error }
                    // One folder that is gone must not stop the others.
                    try operation.throwIfCancelled()
                    gone.run { $0.append((place.address, describe(error))) }
                }
            }
            return true
        } == true
        collector.cancel()
        isComplete = true
        take()
        // Stopping is no news for the user. An error is.
        if !hasEnded && job?.operation.isCancelled == true { result = nil }
        if !isLive && hasEnded {
            items = next
            // The open details follow the backup, or close when it is gone.
            if let selected { select(items[selected.key]) }
        }
        refresh()
    }

    private nonisolated static func open(_ place: LibraryFolder) throws -> StorageFolder {
        let folder = try Bookmarks.folder(place.address)
        // iOS can know the place of a folder whose drive is not connected.
        if Darwin.access(folder.path, F_OK) != 0 { throw UserException(t("The folder is not available. Connect its drive or choose it again.")) }
        return folder
    }

    /// Calculates what the page shows. Sorting a large library takes too long for the main thread.
    private func refresh() {
        skipped = problems.values.sortedBy { $0.path }
        calculation += 1
        let number = calculation
        let all = items.values, isComplete = isComplete, console = console, filter = filter, search = search, order = order
        launch {
            let next = await inBackground { () -> Shown in
                var counts: [ConsoleId: Int] = [:]
                for entry in all { counts[entry.console, default: 0] += 1 }
                let consoles = ConsoleId.allCases.compactMap { id in counts[id].map { (id: id, count: $0) } }
                // The order of entries with the same title must not change from one calculation to the next.
                let list = LibraryList(entries: (console == nil ? all : all.filter { $0.console == console }).sortedBy { $0.key })
                let entries = list.find(filter: filter, search: search, order: order)
                return Shown(isComplete: isComplete, consoles: consoles, total: all.count, filters: list.filters, entries: entries)
            }
            if number == self.calculation { self.shown = next }
        }
    }

    // One backup

    func select(_ entry: LibraryEntry?) {
        if entry === selected && entry != nil { return }
        details?.cancel()
        details = nil
        selected = entry
        guard let entry else { return }
        let operation = Operation()
        details = operation
        launch { await self.complete(entry, operation) }
    }

    /// Finds out what takes too long for the list: the size of a folder and what the internet knows about a game.
    private func complete(_ entry: LibraryEntry, _ operation: Operation) async {
        let isClassic = entry.console == .ps1 || entry.console == .ps2
        let asksInternet = AppHost.shared.settings.current.loadsCovers && isClassic && !entry.id.isEmpty && entry.data == nil
        if !asksInternet && !(entry.isFolder && entry.size == 0) { return }
        let dataCenter = dataCenter, scanner = scanner
        // The details without this value are still right. A cancelled search ends here, too.
        let next = await inBackground { try? asksInternet ? dataCenter.describe(entry, operation: operation) : scanner.measure(entry, operation) }
        if let next, next !== entry, !operation.isCancelled { replace(entry, next) }
    }

    private func replace(_ entry: LibraryEntry, _ next: LibraryEntry) {
        if items[entry.key] == nil { return }
        items.change(entry.key, next)
        if selected === entry { selected = next }
        refresh()
    }

    /// The other tools that can do something with a backup.
    func toolsFor(_ entry: LibraryEntry) -> [ToolInfo] { AppHost.shared.tools.accepting(entry.kind) }

    func open(_ tool: ToolInfo, _ entry: LibraryEntry) {
        isOld = true
        AppHost.shared.openTool(tool.id, entry.files.isEmpty ? [entry.entry] : entry.files)
    }

    /// Reads the complete image, because some discs have no ID at the usual place.
    func searchId(_ entry: LibraryEntry) {
        guard isFree() else { return }
        let scanner = scanner
        launch {
            guard let next = await self.load(t("Search for the ID of {0}", entry.title), kind: .work, work: { try scanner.searchId(entry, $0) }) else { return }
            self.replace(entry, next)
            self.result = ToolResult(t("{0} has the ID {1}.", entry.entry.name, next.id))
        }
    }

    func showWebPage(_ entry: LibraryEntry) {
        let dataCenter = dataCenter
        launch {
            let page = await inBackground { try? dataCenter.findPage(entry.console, entry.id, entry.title) }
            if let page = page ?? nil { FileActions.browse(page) } else { AppHost.shared.toast(t("psxdatacenter.com has no page for {0}.", entry.id)) }
        }
    }
}

private extension Atomic {
    /// The elements that came since the last call.
    func takeAll<Element>() -> [Element] where T == [Element] {
        run {
            defer { $0 = [] }
            return $0
        }
    }
}
