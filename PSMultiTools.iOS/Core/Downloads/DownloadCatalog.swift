import Foundation

/// One file of the download list. Category, title and note are English. They are translated where they are shown.
final class DownloadEntry: Hashable, CustomStringConvertible, Sendable {
    let console: ConsoleId
    /// Filter, for example "Homebrew" or "Firmware".
    let category: String
    let title: String
    let author: String
    let version: String
    /// Web address, "mirror:/path" for the own download server or "sony:console:type" for the newest official firmware.
    let url: String
    /// GitHub repository "owner/name". With `asset` the newest release is looked up before the download.
    let repo: String?
    /// Name of the file in a release. * stands for any text.
    let asset: String?
    /// Home page of the project.
    let page: String?
    /// Hint about the file.
    let note: String?
    /// "Windows", "Linux" or "macOS" for programs that run on a computer.
    let system: String?
    /// Size in bytes, 0 when it is not known.
    let size: Int
    /// Own file name, needed for firmware files that all have the same name.
    let fileName: String?

    init(
        console: ConsoleId, category: String, title: String, author: String = "", version: String = "", url: String, repo: String? = nil, asset: String? = nil,
        page: String? = nil, note: String? = nil, system: String? = nil, size: Int = 0, fileName: String? = nil
    ) {
        self.console = console
        self.category = category
        self.title = title
        self.author = author
        self.version = version
        self.url = url
        self.repo = repo
        self.asset = asset
        self.page = page
        self.note = note
        self.system = system
        self.size = size
        self.fileName = fileName
    }

    var isMirror: Bool { url.hasPrefix(DownloadCatalog.mirror) }

    var isFirmwareFeed: Bool { url.hasPrefix("sony:") }

    /// Where the file comes from, as shown in the list.
    var source: String {
        if isMirror { return t("Mirror") }
        if isFirmwareFeed { return "Sony" }
        switch WebAddress.hostOf(url) {
        case "github.com", "raw.githubusercontent.com": return "GitHub"
        case "buildbot.libretro.com": return "RetroArch"
        case let host: return host.orEmpty
        }
    }

    /// True when the entry has all words. The search knows the English words, too.
    func fits(_ words: SearchWords) -> Bool {
        words.fitIn([t(title), title, author, version, t(category), category, note.map { t($0) }, system].compactMap { $0 }.joined(separator: " "))
    }

    var description: String { title }

    static func == (a: DownloadEntry, b: DownloadEntry) -> Bool { a === b }

    func hash(into hasher: inout Hasher) { hasher.combine(ObjectIdentifier(self)) }
}

/// A filter of the download list with the number of its entries.
struct DownloadCategory: Hashable {
    let name: String
    let count: Int

    var label: String { "\(t(name)) (\(count))" }
}

/// The download list that is part of the app.
final class DownloadCatalog: Sendable {
    static let mirror = "mirror:"

    private static let list = Atomic(DownloadCatalog([], nil))

    /// The list of the app. It is empty until the app has read its files.
    static var current: DownloadCatalog {
        get { list.value }
        set { list.value = newValue }
    }

    let entries: [DownloadEntry]
    /// Address of the download server of this version, nil when it has none.
    let mirrorAddress: String?

    private init(_ entries: [DownloadEntry], _ mirrorAddress: String?) {
        self.entries = entries
        self.mirrorAddress = mirrorAddress
    }

    /// Fails with an ``IOException`` when the list is damaged.
    /// - Parameters:
    ///   - downloads: The text of downloads.json.
    ///   - mirror: The text of mirror.txt with the address of the server for files without an official source. It is not part of the public source code, so it can be missing.
    convenience init(downloads: String, mirror: String? = nil) throws {
        let entries = try CatalogList.read(downloads).map { entry in
            DownloadEntry(
                console: try CatalogList.consoleOf(entry), category: try CatalogList.needed(entry, "category"), title: try CatalogList.needed(entry, "title"),
                author: entry.text("author"), version: entry.text("version"), url: try CatalogList.needed(entry, "url"), repo: entry["repo"]?.asText,
                asset: entry["asset"]?.asText, page: entry["page"]?.asText, note: entry["note"]?.asText, system: entry["system"]?.asText, size: entry.int("size") ?? 0,
                fileName: entry["fileName"]?.asText
            )
        }
        self.init(entries, mirror.map { $0.trim().trimEnd("/") }.flatMap { WebAddress.hostOf($0) == nil ? nil : $0 })
    }

    func of(_ console: ConsoleId) -> [DownloadEntry] { entries.filter { $0.console == console } }

    /// The filters of a console in the order of the list.
    func categoriesOf(_ console: ConsoleId) -> [DownloadCategory] { of(console).groupedBy(\.category).map { DownloadCategory(name: $0.key, count: $0.values.count) } }

    /// The entries of a console that the page shows.
    /// - Parameters:
    ///   - category: Name of a filter, nil for all entries.
    ///   - text: Words that the user has typed.
    func find(_ console: ConsoleId, category: String? = nil, text: String = "") -> [DownloadEntry] {
        let wanted = of(console).filter { category == nil || $0.category == category }
        return text.isBlank ? wanted : SearchWords.find(text) { words in wanted.filter { $0.fits(words) } }
    }

    /// Entries of all consoles, for the search of the app.
    func search(_ words: SearchWords) -> [DownloadEntry] {
        entries.filter { words.fitIn("\(t($0.title)) \($0.title) \($0.author) \(t($0.category)) \($0.category) \($0.version) \($0.console)") }
    }

    /// The server to use: the own one of the settings, else the one of this version.
    func mirrorOr(_ own: String) -> String? { own.trim().nilIfEmpty ?? mirrorAddress }

    /// Replaces "mirror:" by the address of the server. Nil when there is no address.
    static func expandMirror(_ text: String?, _ mirror: String?) -> String? {
        guard let text, text.hasPrefix(self.mirror) else { return text }
        return mirror.map { $0.trimEnd("/") + text.dropFirst(self.mirror.count) }
    }
}

/// Reads the lists that are part of the app. All errors are ``IOException``s, because only a fault in the lists themselves can cause them.
enum CatalogList {
    static func read(_ text: String) throws -> [JsonObject] {
        let entries = try JsonText.parse(text).list?.map(\.object)
        guard let entries, !entries.contains(nil) else { throw IOException("The list is damaged.") }
        return entries.compactMap { $0 }
    }

    static func needed(_ entry: JsonObject, _ key: String) throws -> String {
        guard let text = entry[key]?.asText else { throw IOException("An entry has no \(key).") }
        return text
    }

    static func consoleOf(_ entry: JsonObject) throws -> ConsoleId {
        let name = try needed(entry, "console")
        guard let console = ConsoleId.allCases.first(where: { "\($0)".equalsIgnoreCase(name) }) else { throw IOException("The console \(name) is not known.") }
        return console
    }
}
