import Foundation

/// Finds the icons of PS5 titles on prosperopatches.com, for backups and packages without an own icon. Can be used from several threads.
final class Ps5Covers: @unchecked Sendable {
    private static let site = "https://prosperopatches.com/"

    private let read: (String, Operation?) throws -> String?
    /// The addresses of the titles, "" for the ones that the site does not know.
    private let known = Atomic<[String: String]>([:])
    private let slots = DispatchSemaphore(value: 2)

    /// - Parameter read: Reads the page at an address, nil when it does not exist.
    init(read: @escaping (String, Operation?) throws -> String? = { try Web.text($0, operation: $1) }) { self.read = read }

    /// Address of the icon, nil when the site does not know the title or cannot be reached. Only fails when the job is cancelled.
    func find(_ titleId: String, operation: Operation? = nil) throws -> String? {
        if JsonRules.titleId(titleId) != nil || !titleId.hasPrefix("PPSA") { return nil }
        // Several entries can belong to one title. The page is read once per title.
        if let address = known.value[titleId] { return address.nilIfEmpty }
        return try slots.hold(operation) {
            if let address = known.value[titleId] { return address.nilIfEmpty }
            do {
                let address = try read(Self.site + titleId, operation).flatMap(Self.iconAddress) ?? ""
                known.run { $0[titleId] = address }
                return address.nilIfEmpty
            } catch {
                if error is CancellationException { throw error }
                try operation?.throwIfCancelled()
                return nil
            }
        }
    }

    /// The address stands in the head of the page: <meta name="twitter:image" content="...">.
    static func iconAddress(_ page: String) -> String? {
        let meta = HtmlTree(page).nodes.first { $0.name == "meta" && ($0.attribute("name") == "twitter:image" || $0.attribute("property") == "og:image") }
        guard let address = meta.flatMap({ WebAddress.clean($0.attribute("content")) }), address.hasPrefix("https://") else { return nil }
        return address.substringAfter("://").substringAfter("/", "").substringBefore("?").contains("icon0") ? address : nil
    }
}
