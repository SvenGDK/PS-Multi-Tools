import Foundation

/// A choice above the list. The name is English.
struct LibraryFilter: Hashable {
    let name: String
    let count: Int

    var label: String { t(name) }
}

/// How the entries are sorted.
enum LibraryOrder: String, CaseIterable {
    case title
    case id
    case size
    case format

    var label: String {
        switch self {
        case .title: t("Title")
        case .id: t("ID")
        case .size: t("Size, largest first")
        case .format: t("Format")
        }
    }

    fileprivate func sort(_ entries: [LibraryEntry]) -> [LibraryEntry] {
        // A library can have thousands of entries, so everything that is compared is calculated before.
        let locale = Texts.current.locale
        let titles = entries.map(\.title)
        let keys: [String] = self == .id ? entries.map { $0.id.uppercased() } : self == .format ? entries.map { $0.format.uppercased() } : []
        let order = entries.indices.sorted { a, b in
            if !keys.isEmpty && keys[a] != keys[b] { return keys[a] < keys[b] }
            if self == .size && entries[a].size != entries[b].size { return entries[a].size > entries[b].size }
            let result = titles[a].compare(titles[b], options: [], range: nil, locale: locale)
            if result != .orderedSame { return result == .orderedAscending }
            // A game and its update often have the same title, and every scan finds them in another order.
            return (entries[a].id, entries[a].path, a) < (entries[b].id, entries[b].path, b)
        }
        return order.map { entries[$0] }
    }
}

/// The entries of a library with their filters. Make a new one when an entry is added or changed.
final class LibraryList: @unchecked Sendable {
    /// Name of the filter that shows everything.
    static let all = mark("All")

    let entries: [LibraryEntry]
    /// PS1 and PS2 discs are all games, so a library with nothing else is filtered by the region.
    private let isByRegion: Bool
    /// The filters: all, games, and the others with the most entries first, then by name. Empty when there are no entries.
    let filters: [LibraryFilter]

    init(entries: [LibraryEntry]) {
        self.entries = entries
        let isByRegion = entries.allSatisfy { $0.console == .ps1 || $0.console == .ps2 }
        self.isByRegion = isByRegion
        let groups = entries.groupedBy { Self.filterOf($0, isByRegion) }.map { LibraryFilter(name: $0.key, count: $0.values.count) }
        let others = groups.filter { $0.name != BackupGroups.games }.sorted { (-$0.count, $0.name) < (-$1.count, $1.name) }
        let sorted = groups.filter { $0.name == BackupGroups.games } + others
        filters = entries.isEmpty ? [] : [LibraryFilter(name: Self.all, count: entries.count)] + sorted
    }

    /// The entries that fit.
    /// - Parameters:
    ///   - filter: Name of a filter, or ``all``.
    ///   - search: Words that all have to be in the title, the ID or the format.
    func find(filter: String = LibraryList.all, search: String = "", order: LibraryOrder = .title) -> [LibraryEntry] {
        let words = simpleFormOf(search).split(separator: " ").map(String.init)
        let isAll = filter == Self.all || !filters.contains { $0.name == filter }
        return order.sort(entries.filter { (isAll || Self.filterOf($0, isByRegion) == filter) && Self.fits($0, words) })
    }

    private static func filterOf(_ entry: LibraryEntry, _ isByRegion: Bool) -> String { isByRegion ? entry.region.nilIfEmpty ?? mark("Other region") : entry.group }

    private static func fits(_ entry: LibraryEntry, _ words: [String]) -> Bool {
        if words.isEmpty { return true }
        let text = simpleFormOf([entry.title, entry.id, entry.format, t(entry.format), entry.console.label].joined(separator: " "))
        return words.allSatisfy { text.contains($0) }
    }
}
