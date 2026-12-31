import Foundation

/// A link, address or value for the page with the guides. Its texts are English.
struct GuideEntry: Hashable {
    let console: ConsoleId
    /// Heading, for example "Firmware 9.00".
    let section: String
    let title: String
    var text = ""
    /// Page to open.
    var url: String?
    /// Value to copy, such as a DNS address. "mirror:/path" stands for a page of the own download server.
    var value: String?
}

/// One line of the page with the guides, in the language of the user.
struct GuideItem: Hashable {
    let title: String
    let text: String
    let url: String?
    let value: String?
}

/// Guides below one heading.
struct GuideSection: Hashable {
    let name: String
    let items: [GuideItem]
}

/// Exploit pages, host addresses and DNS values.
final class GuideCatalog: Sendable {
    private static let list = Atomic(GuideCatalog([]))

    /// The list of the app. It is empty until the app has read its files.
    static var current: GuideCatalog {
        get { list.value }
        set { list.value = newValue }
    }

    /// All entries of the current list.
    static var all: [GuideEntry] { current.entries }

    let entries: [GuideEntry]

    private init(_ entries: [GuideEntry]) { self.entries = entries }

    /// Fails with an ``IOException`` when the list is damaged.
    /// - Parameter guides: The text of guides.json.
    convenience init(guides: String) throws {
        self.init(try CatalogList.read(guides).map { entry in
            GuideEntry(
                console: try CatalogList.consoleOf(entry), section: try CatalogList.needed(entry, "section"), title: try CatalogList.needed(entry, "title"),
                text: entry.text("text"), url: entry["url"]?.asText, value: entry["value"]?.asText
            )
        })
    }

    /// What the page of a console shows. Pages of the download server are left out when there is no address for it.
    /// - Parameter mirror: The address of the server, see ``DownloadCatalog/mirrorOr(_:)``.
    func of(_ console: ConsoleId, _ mirror: String?) -> [GuideSection] {
        entries.filter { $0.console == console }
            .map { (section: t($0.section), item: GuideItem(title: t($0.title), text: t($0.text), url: $0.url, value: DownloadCatalog.expandMirror($0.value, mirror))) }
            .filter { $0.item.url != nil || $0.item.value != nil }
            .groupedBy(\.section)
            .map { GuideSection(name: $0.key, items: $0.values.map(\.item)) }
    }
}
