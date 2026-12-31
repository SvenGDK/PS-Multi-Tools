import SwiftUI

/// A folder of a console that many people need.
struct FtpPlace: Identifiable {
    let path: String
    private let text: String

    init(_ path: String, _ text: String) {
        self.path = path
        self.text = text
    }

    var id: String { path }

    var name: String { t(text) }
}

/// What has to run on a console before it shows its files, and the folders that most people look for.
struct FtpServer {
    private let program: String
    let places: [FtpPlace]

    var name: String { t(program) }

    private static let ps3 = FtpServer(program: mark("webMAN MOD, multiMAN or another FTP server"), places: [
        FtpPlace("/dev_hdd0", mark("Internal drive")),
        FtpPlace("/dev_hdd0/game", mark("Installed games")),
        FtpPlace("/dev_hdd0/GAMES", mark("Game folders")),
        FtpPlace("/dev_hdd0/PS3ISO", mark("Disc images")),
        FtpPlace("/dev_hdd0/packages", mark("Packages")),
        FtpPlace("/dev_hdd0/home", mark("Users and save data")),
        FtpPlace("/dev_usb000", mark("USB drive")),
    ])
    private static let ps4 = FtpServer(program: mark("GoldHEN or an FTP payload"), places: [
        FtpPlace("/data", mark("Data of homebrew")),
        FtpPlace("/data/GoldHEN", "GoldHEN"),
        FtpPlace("/data/pkg", mark("Packages")),
        FtpPlace("/user/app", mark("Installed games")),
        FtpPlace("/user/patch", mark("Installed updates")),
        FtpPlace("/user/addcont", mark("Installed add-ons")),
        FtpPlace("/user/home", mark("Users and save data")),
        FtpPlace("/mnt/usb0", mark("USB drive")),
    ])
    private static let ps5 = FtpServer(program: mark("etaHEN or an FTP payload"), places: [
        FtpPlace("/data", mark("Data of homebrew")),
        FtpPlace("/data/homebrew", mark("Homebrew and games")),
        FtpPlace("/data/etaHEN", "etaHEN"),
        FtpPlace("/user/app", mark("Installed games")),
        FtpPlace("/user/appmeta", mark("Pictures of installed games")),
        FtpPlace("/mnt/usb0", mark("USB drive")),
        FtpPlace("/mnt/ext0", mark("Extended storage")),
        FtpPlace("/mnt/ext1", mark("M.2 drive")),
    ])

    static func of(_ console: ConsoleId) -> FtpServer {
        switch console {
        case .ps3: ps3
        case .ps4: ps4
        default: ps5
        }
    }
}

/// The folders of a console that the user wants to find again.
@MainActor
struct FtpFavorites {
    private let key: String

    init(_ console: ConsoleId) { key = "ftp.favorites.\(console.rawValue)" }

    var paths: [String] { AppHost.shared.settings.value(key).flatMap { try? JsonText.parse($0).list }?.compactMap(\.asText) ?? [] }

    func has(_ path: String) -> Bool { paths.contains { ExactPath($0) == ExactPath(path) } }

    func set(_ path: String, isFavorite: Bool) {
        let others = paths.filter { ExactPath($0) != ExactPath(path) }
        let next = isFavorite ? others + [path] : others
        AppHost.shared.settings.setValue(key, next.isEmpty ? nil : Json.list(next.map { .text($0) }).written)
    }
}

/// A path of the console that is compared byte by byte. Swift takes two names as equal when they only differ in how an accent is written, but the file systems
/// of the consoles do not.
struct ExactPath: Hashable {
    private let text: String

    init(_ text: String) {
        var text = text
        // iOS stores its own texts in another way, for example the names of chosen files. In this form, the same path always has the same hash value.
        text.makeContiguousUTF8()
        self.text = text
    }

    static func == (a: ExactPath, b: ExactPath) -> Bool { a.text.utf8.elementsEqual(b.text.utf8) }

    func hash(into hasher: inout Hasher) { _ = text.utf8.withContiguousStorageIfAvailable { hasher.combine(bytes: UnsafeRawBufferPointer($0)) } }
}

extension FtpEntry {
    var key: ExactPath { ExactPath(path) }

    /// Time of the last change in words, "" when the server does not tell it.
    @MainActor
    var date: String { modified <= 0 ? "" : FileDates.of(modified) }

    /// "755", nil when the server does not tell it.
    var rights: String? { mode.map { String($0).padStart(3, "0") } }
}

/// The texts for times. A long list shows many of them while it moves, and most files of a folder have the same one, so the last texts stay in memory.
@MainActor
enum FileDates {
    private static var language = Language.english
    private static var texts: [Int: String] = [:]

    /// - Parameter time: Milliseconds since 1970.
    static func of(_ time: Int) -> String {
        if language != Texts.current || texts.count > 5000 {
            language = Texts.current
            texts = [:]
        }
        let minute = time / 60_000
        if let text = texts[minute] { return text }
        let text = Dates.dateTime(minute * 60_000)
        texts[minute] = text
        return text
    }
}

/// The order of a list. Folders always come first.
enum FtpOrder: String, CaseIterable {
    case name = "Name", size = "Size", modified = "Modified", type = "Type"

    var label: String {
        switch self {
        case .name: t("Name")
        case .size: t("Size")
        case .modified: t("Modified")
        case .type: t("Type")
        }
    }
}

struct FtpSorting: Equatable {
    var order = FtpOrder.name
    var isDescending = false

    init(_ order: FtpOrder = .name, isDescending: Bool = false) {
        self.order = order
        self.isDescending = isDescending
    }

    /// Reads the text of the settings: the name of the order, with "-" in front when it is turned around.
    init(saved: String?) {
        let order = saved.flatMap { FtpOrder(rawValue: $0.removePrefix("-")) }
        self.init(order ?? .name, isDescending: order != nil && saved?.hasPrefix("-") == true)
    }

    var saved: String { (isDescending ? "-" : "") + order.rawValue }

    /// The first tap shows the largest and the newest files on top, the second one turns the order around.
    func next(_ order: FtpOrder) -> FtpSorting { order == self.order ? FtpSorting(order, isDescending: !isDescending) : FtpSorting(order, isDescending: order == .size || order == .modified) }

    func sort(_ entries: [FtpEntry]) -> [FtpEntry] {
        // Some servers list an entry twice.
        let all = entries.distinctBy(\.key)
        let names = all.map { $0.name.lowercased() }
        let endings = order == .type ? all.map { FileNames.ending($0.name) } : []
        func compare<T: Comparable>(_ a: T, _ b: T) -> Int { a == b ? 0 : a < b ? -1 : 1 }
        func value(_ a: Int, _ b: Int) -> Int {
            switch order {
            case .name: compare(names[a], names[b])
            case .size: compare(all[a].size, all[b].size)
            case .modified: compare(all[a].modified, all[b].modified)
            case .type: compare(endings[a], endings[b])
            }
        }
        let places: [Int] = all.indices.sorted { a, b in
            if all[a].isFolder != all[b].isFolder { return all[a].isFolder }
            let byValue = value(a, b)
            if byValue != 0 { return (byValue < 0) != isDescending }
            let byName = compare(names[a], names[b])
            return byName == 0 ? a < b : byName < 0
        }
        return places.map { all[$0] }
    }
}

/// A place in the list: the first visible row, and how much of it is hidden behind the upper edge.
struct FtpListPlace {
    let first: ExactPath
    let hidden: CGFloat
}

/// Where the list goes when it gets new entries.
enum FtpListTarget {
    /// It stays where it is.
    case same
    case top
    case place(FtpListPlace)
    /// The row becomes visible when it is not.
    case entry(ExactPath)
}

/// The open folder of the console: its entries, their order, and what the user has selected.
@MainActor @Observable
final class FtpFolder {
    private static let sortingKey = "ftp.sorting"

    private(set) var path = "/"
    private(set) var sorting = FtpSorting(saved: AppHost.shared.settings.value(sortingKey))
    /// Nil while the field for the filter is closed.
    private(set) var filter: String?
    /// The entries that the filter leaves over.
    private(set) var shown: [FtpEntry] = []
    /// New, renamed and uploaded entries stand out until the user goes on.
    private(set) var changed: Set<ExactPath> = []

    /// The user chooses several entries.
    private(set) var isSelecting = false
    private(set) var chosen: Set<ExactPath> = []
    /// The selected entries. The ones that the filter hides do not count, so nothing happens to files that the user does not see.
    private(set) var selected: [FtpEntry] = []

    /// Counts the changes of the list. The view on the screen shows the entries again after each one and goes to ``target``.
    private(set) var version = 0
    @ObservationIgnored private(set) var target = FtpListTarget.top
    /// The view tells where it stands. Nil without a view.
    @ObservationIgnored var findPlace: () -> FtpListTarget? = { nil }
    /// The list stands at its beginning.
    var isAtTop = true

    private var all: [FtpEntry] = []
    @ObservationIgnored private var places: [ExactPath: FtpListPlace] = [:]

    var isEmpty: Bool { all.isEmpty }

    func has(_ name: String) -> Bool { all.contains { ExactPath($0.name) == ExactPath(name) } }

    func isChosen(_ entry: FtpEntry) -> Bool { chosen.contains(entry.key) }

    // MARK: Selection

    /// Starts to select, with this entry when there is one.
    func startSelection(_ entry: FtpEntry? = nil) {
        isSelecting = true
        if let entry { choose(entry, true) }
    }

    func choose(_ entry: FtpEntry, _ isChosen: Bool) {
        if isChosen { chosen.insert(entry.key) } else { chosen.remove(entry.key) }
        findSelected()
    }

    func selectAll() {
        isSelecting = true
        chosen = Set(shown.map(\.key))
        findSelected()
    }

    func endSelection() {
        isSelecting = false
        chosen = []
        selected = []
    }

    private func findSelected() { selected = chosen.isEmpty ? [] : shown.filter { chosen.contains($0.key) } }

    // MARK: Entries

    /// Shows the entries of a folder. On the way up the list is where the user has left it.
    func show(_ path: String, _ entries: [FtpEntry], _ changed: Set<ExactPath>) {
        let old = self.path
        let isSame = ExactPath(path) == ExactPath(old)
        if !isSame {
            if case let .place(place)? = findPlace() { places[ExactPath(old)] = place } else { places[ExactPath(old)] = nil }
            filter = nil
        }
        self.path = path
        all = entries
        self.changed = changed
        endSelection()
        update()
        if let first = changed.isEmpty ? nil : shown.first(where: { changed.contains($0.key) }) {
            go(to: .entry(first.key))
        } else if isSame {
            go(to: .same)
        } else if old.utf8.starts(with: (path == "/" ? "/" : path + "/").utf8), let place = places[ExactPath(path)] {
            go(to: .place(place))
        } else {
            go(to: .top)
        }
    }

    func setFilter(_ text: String?) {
        if text == filter { return }
        let before = filter?.trim() ?? ""
        filter = text
        if before == text?.trim() ?? "" { return }
        update()
        go(to: .top)
    }

    func sort(_ order: FtpOrder) {
        sorting = sorting.next(order)
        AppHost.shared.settings.setValue(Self.sortingKey, sorting.saved)
        all = sorting.sort(all)
        update()
        go(to: .top)
    }

    /// The next view of the list begins where this one ends, for example when the user comes back to the page.
    func keepPlace() { if let place = findPlace() { target = place } }

    private func update() {
        let text = filter?.trim() ?? ""
        shown = text.isEmpty ? all : all.filter { $0.name.containsIgnoreCase(text) }
        findSelected()
    }

    private func go(to target: FtpListTarget) {
        self.target = target
        version += 1
    }
}

/// Files and folders that the user has chosen as the content of one folder, so one upload with one progress takes all of them.
private final class ChosenEntries: StorageFolder {
    let name: String
    private let entries: [StorageEntry]

    init(_ name: String, _ entries: [StorageEntry]) {
        self.name = name
        self.entries = entries
    }

    var modified: Int { 0 }

    var location: String { name }

    var identity: String { name }

    var free: Int? { nil }

    func list() -> [StorageEntry] { entries }

    private func refuse() -> Error { IOException("The list of chosen files cannot be changed.") }

    func folder(_ name: String) throws -> StorageFolder { throw refuse() }

    func create(_ name: String) throws -> PendingFile { throw refuse() }

    func rename(_ name: String) throws -> StorageEntry { throw refuse() }

    func delete() throws { throw refuse() }
}

/// Copies files between this device and a console, and says what has happened. The functions block, so they belong on a worker thread.
enum FtpTransfers {
    /// Uploads files and folders. It replaces existing files and adds to existing folders.
    /// - Parameter removed: Entries of the console that have to go first.
    static func upload(_ ftp: ConsoleFtp, _ items: [StorageEntry], _ folder: String, _ removed: [FtpEntry], _ operation: Operation) throws -> ToolResult {
        for entry in removed { try delete(ftp, entry, operation) }
        if items.count == 1, let single = items[0] as? StorageFile {
            try use(single.open()) { try ftp.uploadFile($0, RemotePath.combine(folder, single.name), operation) }
            return summary(t(1, "{0} file was uploaded.", "{0} files were uploaded.", 1), 1, 0, [])
        }
        let result = try ftp.uploadFolder(ChosenEntries(items[0].name, items), folder, operation, keepGoing: true)
        return summary(t(result.files, "{0} file was uploaded.", "{0} files were uploaded.", result.files), result.files, 0, result.failures)
    }

    /// Downloads entries of one folder.
    /// - Parameters:
    ///   - skipsComplete: Keeps files of the same size.
    ///   - other: Another name for a single entry, nil when it keeps its own.
    static func download(_ ftp: ConsoleFtp, _ entries: [FtpEntry], _ target: StorageFolder, _ skipsComplete: Bool, _ operation: Operation, other: String? = nil) throws -> ToolResult {
        var files = 0
        var skipped = 0
        var failures: [FtpFailure] = []

        func nameFor(_ entry: FtpEntry) -> String { other ?? nameOf(entry) }

        func downloadFolder(_ path: String, _ to: StorageFolder, filter: (FtpEntry) -> Bool = { _ in true }) throws {
            let result = try ftp.downloadFolder(path, to, operation, keepGoing: true, skipComplete: skipsComplete, filter: filter)
            files += result.files
            skipped += result.skipped
            failures += result.failures
        }

        func downloadFile(_ entry: FtpEntry) throws {
            let name = nameFor(entry)
            if skipsComplete, let present = try target.find(name) as? StorageFile, present.size == entry.size {
                skipped += 1
                return
            }
            try ftp.downloadFile(entry.path, target, name, operation)
            files += 1
        }

        let links = entries.filter(\.isLink)
        let others = entries.filter { !$0.isLink }
        if others.count == 1 {
            if others[0].isFolder { try downloadFolder(others[0].path, target.folder(nameFor(others[0]))) } else { try downloadFile(others[0]) }
        } else if !others.isEmpty {
            // One run for all of them, so progress and remaining time belong to the whole selection.
            let folder = RemotePath.folderOf(others[0].path)
            let chosen = Set(others.map(\.key))
            try downloadFolder(folder, target) { ExactPath(RemotePath.folderOf($0.path)) != ExactPath(folder) || chosen.contains($0.key) }
        }
        // The copy of a folder leaves links out. This follows the ones that the user has selected.
        for link in links {
            do {
                if try isFolder(ftp, link, operation) { try downloadFolder(link.path, target.folder(nameFor(link))) } else { try downloadFile(link) }
            } catch let error as UserException {
                if try entries.count == 1 || !ftp.isAlive(operation) { throw error }
                failures.append(FtpFailure(path: link.path, reason: error.message))
                operation.log(Texts.titled(link.path, error.message))
            }
        }
        let saved = try entries.compactMap { try target.find(nameFor($0)) }
        return summary(t(files, "{0} file was downloaded.", "{0} files were downloaded.", files), files, skipped, failures, saved)
    }

    /// Deletes a file or a folder with everything in it. Files behind a link stay.
    static func delete(_ ftp: ConsoleFtp, _ entry: FtpEntry, _ operation: Operation) throws {
        try operation.begin(t("Deleting {0}", entry.name))
        if entry.isFolder && !entry.isLink { try ftp.deleteFolder(entry.path, operation) } else { try ftp.deleteFile(entry.path, operation) }
    }

    /// The name that an entry gets on this device.
    static func nameOf(_ entry: FtpEntry) -> String { FileNames.clean(entry.name, fallback: "_") }

    /// Tells whether a link leads to a folder. The list of the server does not say it.
    static func isFolder(_ ftp: ConsoleFtp, _ link: FtpEntry, _ operation: Operation) throws -> Bool {
        do {
            _ = try ftp.list(link.path, operation)
            return true
        } catch let error as UserException {
            if try !ftp.isAlive(operation) { throw error }
            return false
        }
    }

    private static func summary(_ done: String, _ files: Int, _ skipped: Int, _ failures: [FtpFailure], _ saved: [StorageEntry] = []) -> ToolResult {
        let left = skipped == 0 ? nil : t(skipped, "{0} complete file was skipped.", "{0} complete files were skipped.", skipped)
        let names = Texts.firstOf(failures.map { RemotePath.nameOf($0.path) })
        let failed = failures.isEmpty ? nil : t(failures.count, "{0} file failed: {1}. The log shows the reasons.", "{0} files failed: {1}. The log shows the reasons.", failures.count, names)
        let state: ResultState = failures.isEmpty ? .good : files > 0 || skipped > 0 ? .warning : .bad
        return ToolResult(Texts.sentences(files == 0 && left != nil ? nil : done, left, failed), state: state, files: saved)
    }
}
