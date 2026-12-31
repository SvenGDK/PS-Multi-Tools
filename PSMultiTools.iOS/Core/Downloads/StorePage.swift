import Foundation

/// A country page of the PlayStation Store.
final class Store: Hashable, CustomStringConvertible, Sendable {
    private let country: String
    let locale: String

    fileprivate init(_ country: String, _ locale: String) {
        self.country = country
        self.locale = locale
    }

    var name: String { t(country) }

    var description: String { locale }

    static func == (a: Store, b: Store) -> Bool { a === b }

    func hash(into hasher: inout Hasher) { hasher.combine(locale) }
}

/// What the PlayStation Store shows about a product. Missing values are "".
struct StoreEntry: Hashable {
    let name: String
    /// Address of the page.
    let address: String
    var description = ""
    /// For example "Full Game", "Demo" or "Add-On", in the language of the store.
    var category = ""
    var sku = ""
    var price = ""
    var pictureUrl: String?
    var platforms = ""
    var released = ""
    var publisher = ""
    var genres = ""
    var languages = ""
}

/// Reads the product pages of the PlayStation Store. The store sends the data inside of the page, so no browser is needed.
final class StorePage {
    private static let root = "https://store.playstation.com/"

    /// Every blank that a page can contain, for the inside of [ ] in a pattern.
    private static let anyBlank = "\\s\\u000B\\u0085\\p{Z}"
    private static let contentIdForm = Pattern("[A-Z]{2}[0-9]{4}-[A-Z]{4}[0-9]{5}_[0-9]{2}-[A-Z0-9]{16}")
    private static let breaks = Pattern("<br[\(anyBlank)]*/?>|</p>|</li>|<[uo]l(?:[\(anyBlank)][^>]*)?>", ignoreCase: true)
    private static let tags = Pattern("<[^>]+>")
    private static let emptyLines = Pattern("\n{3,}")

    /// Products are only found in the stores of their region.
    static let stores = [
        Store(mark("United States"), "en-us"), Store(mark("United Kingdom"), "en-gb"), Store(mark("Germany"), "de-de"), Store(mark("France"), "fr-fr"),
        Store(mark("Spain"), "es-es"), Store(mark("Italy"), "it-it"), Store(mark("Japan"), "ja-jp"), Store(mark("Hong Kong"), "en-hk"), Store(mark("Korea"), "ko-kr"),
    ]

    private let readPage: (_ url: String, _ operation: Operation?) throws -> String?
    private let readFile: (_ url: String, _ operation: Operation?) throws -> [UInt8]?

    /// - Parameters:
    ///   - readPage: Reads a page, nil when it does not exist.
    ///   - readFile: Loads a picture, nil when it does not exist.
    init(
        readPage: @escaping (_ url: String, _ operation: Operation?) throws -> String? = { try Web.text($0, operation: $1) },
        readFile: @escaping (_ url: String, _ operation: Operation?) throws -> [UInt8]? = { try Web.bytes($0, operation: $1) }
    ) {
        self.readPage = readPage
        self.readFile = readFile
    }

    /// The entry of a product. Fails when this store does not sell it.
    func find(_ contentId: String, _ store: Store, operation: Operation? = nil) throws -> StoreEntry {
        let address = Self.addressOf(contentId, store)
        guard let entry = try readPage(address, operation).flatMap({ try Self.parse($0, address) }) else {
            throw UserException(t("The store for {0} does not sell this product. Try the store of its region.", store.name))
        }
        return entry
    }

    /// The cover in a size that fits the page, nil when there is none. The store keeps pictures with up to 4 MB.
    func findPicture(_ entry: StoreEntry, operation: Operation? = nil) throws -> [UInt8]? {
        guard let address = entry.pictureUrl.flatMap(WebAddress.clean) else { return nil }
        return try readFile(address.contains("?") ? address : address + "?w=512", operation).flatMap { $0.isEmpty ? nil : $0 }
    }

    /// The store where a product with this content ID is sold.
    static func storeFor(_ contentId: String) -> Store {
        let locale: String
        switch contentId.trim().uppercased().prefix(2) {
        case "EP": locale = "en-gb"
        case "JP": locale = "ja-jp"
        case "HP", "AP": locale = "en-hk"
        case "KP": locale = "ko-kr"
        default: locale = "en-us"
        }
        return stores.first { $0.locale == locale }!
    }

    /// True for texts such as UP0000-CUSA00000_00-0000000000000000.
    static func isContentId(_ text: String) -> Bool { contentIdForm.matches(text) }

    static func addressOf(_ contentId: String, _ store: Store) -> String { "\(root)\(store.locale)/product/\(contentId)" }

    /// The message for a package or folder that cannot be looked up.
    static func missingContentId(_ title: String) -> String { t("{0} has no content ID, so it cannot be looked up in the store.", title) }

    /// The entry of a page, nil when the page is one for unknown products.
    static func parse(_ html: String, _ address: String) throws -> StoreEntry? {
        let page = HtmlTree(html)
        guard let text = page.find("id", "mfe-jsonld-tags")?.html.nilIfBlank else { return nil }
        let product: JsonObject?
        do {
            var parser = JsonParser(text, isStrict: true, allowsExtras: false)
            product = try parser.read().object
        } catch {
            throw FormatException(t("The PlayStation Store has changed its pages. The data cannot be read anymore. Open the page in the browser instead."), cause: error)
        }
        // The page for unknown products has the same element without a name.
        guard let product, let name = wordsOf(product, "name").nilIfEmpty else { return nil }
        func part(_ name: String) -> HtmlNode? { page.find("data-qa", name) }
        func info(_ name: String) -> String { part("gameInfo#releaseInformation#\(name)-value")?.text.trim() ?? "" }
        let picture = wordsOf(product, "image")
        return StoreEntry(
            name: name, address: address, description: part("mfe-game-overview#description").flatMap { paragraphsOf($0.html).nilIfEmpty } ?? wordsOf(product, "description"),
            category: wordsOf(product, "category"), sku: wordsOf(product, "sku"), price: priceOf(product), pictureUrl: picture.hasPrefix("https://") ? picture : nil,
            platforms: info("platform"), released: info("releaseDate"), publisher: info("publisher"), genres: info("genre"), languages: info("subtitles").nilIfEmpty ?? info("voice")
        )
    }

    private static func wordsOf(_ values: JsonObject, _ name: String) -> String {
        guard case let .text(text)? = values[name] else { return "" }
        return ConsoleText.decodeHtml(text).trim()
    }

    private static func priceOf(_ product: JsonObject) -> String {
        guard let offer = product.obj("offers"), case let .word(text)? = offer["price"], text.count < 30 else { return "" }
        guard let price = Decimal(string: text, locale: Locale(identifier: "en_US_POSIX")) else { return "" }
        if price.isZero { return t(mark("price", "Free")) }
        let format = NumberFormatter()
        format.locale = Texts.current.isRightToLeft ? Locale(identifier: "en_US") : Texts.current.locale
        format.numberStyle = .decimal
        format.usesGroupingSeparator = false
        format.minimumFractionDigits = 2
        format.maximumFractionDigits = 2
        format.roundingMode = .halfUp
        return "\(format.string(from: price as NSDecimalNumber) ?? text) \(wordsOf(offer, "priceCurrency"))".trim()
    }

    /// Text with the line breaks of the page. More than one empty line in a row is removed.
    private static func paragraphsOf(_ html: String) -> String {
        let text = ConsoleText.decodeHtml(tags.replace(breaks.replace(html, with: "\n"), with: ""))
        return emptyLines.replace(text.components(separatedBy: "\n").map { $0.trim() }.joined(separator: "\n"), with: "\n\n").trim()
    }
}
