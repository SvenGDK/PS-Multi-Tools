import Foundation

/// What psxdatacenter.com knows about a game. Missing values are "".
struct GameData: Hashable {
    var title = ""
    var region = ""
    var genre = ""
    var developer = ""
    var publisher = ""
    var releaseDate = ""
    /// The text about the game.
    var description = ""
    var coverUrl = ""
    /// Address of the page.
    var page = ""
}

/// Reads the pages of psxdatacenter.com for PS1 and PS2 games. What it has found is kept.
final class PsxDataCenter: @unchecked Sendable {
    private static let site = "https://psxdatacenter.com/"
    /// The content of the file for a game that the site does not know.
    private static let nothing = "{}"
    /// Milliseconds.
    private static let day = 24 * 60 * 60 * 1000
    private static let maxSize = 32 << 20

    private static let gaps = Pattern("[\(blanks)]+")
    private static let lineBreak = Pattern("<br[\(blanks)]*/?>|</p>", ignoreCase: true)
    private static let tag = Pattern("<[^>]+>")
    private static let pageLink = Pattern("href=\"([^\"]*games2?/[^\"]+\\.html)\"", ignoreCase: true)
    private static let listedId = Pattern("(?<![A-Za-z0-9_])[A-Z]{4}-[0-9]{5}(?![A-Za-z0-9_])")

    private let folder: StorageFolder
    private let now: () -> Int
    private let read: (String, Operation?) throws -> [UInt8]?
    private let lists = DispatchSemaphore(value: 1)

    /// - Parameters:
    ///   - folder: A folder of the app for the found data.
    ///   - read: Loads the page at an address, nil when it does not exist.
    init(
        folder: StorageFolder, now: @escaping () -> Int = { currentTime }, read: @escaping (String, Operation?) throws -> [UInt8]? = { try Web.bytes($0, operation: $1) }
    ) {
        self.folder = folder
        self.now = now
        self.read = read
    }

    /// Data of a game, or nil when the site does not know it. Fails when there is no connection.
    /// - Parameters:
    ///   - console: PS1 or PS2.
    ///   - id: Title ID such as SLUS-00594. The other discs of a game have the same page.
    ///   - title: Title for guessing the address when the list of the site is not available.
    func find(_ console: ConsoleId, _ id: String, _ title: String, operation: Operation? = nil) throws -> GameData? {
        guard let key = TitleIds.normalize(id) else { return nil }
        let name = key + ".json"
        if let known = try folder.find(name) as? StorageFile {
            if known.size > Self.nothing.utf8.count {
                if let data = Self.readKept(known) { return data }
            } else if (0..<14 * Self.day).contains(now() - known.modified) {
                return nil
            }
        }
        let page = try findPage(console, key, title, operation: operation)
        let data = try page.flatMap { page in try read(page, operation).map { Self.parse(Self.decode($0), page) } }
        // The data can be shown even when the storage is full.
        quietly { try folder.write(name, (data.map(Self.toJson) ?? Self.nothing).utf8Bytes) }
        return data
    }

    /// The entry of a PS1 or PS2 game with its data. It stays the same when the site does not know the game.
    func describe(_ entry: LibraryEntry, operation: Operation? = nil) throws -> LibraryEntry {
        if entry.console != .ps1 && entry.console != .ps2 { return entry }
        return try find(entry.console, entry.id, entry.title, operation: operation).map(entry.with) ?? entry
    }

    /// Address of the page of a game, nil when the site does not have it. The lists of the site name it for every disc.
    func findPage(_ console: ConsoleId, _ id: String, _ title: String, operation: Operation? = nil) throws -> String? {
        guard let key = TitleIds.normalize(id) else { return nil }
        do {
            return try lists.hold(operation) { try readList(console, Self.regionLetter(key), operation) }[key]
        } catch {
            if !(error is IOException) { throw error }
            try operation?.throwIfCancelled()
            return Self.guessPage(console, key, title)
        }
    }

    private func readList(_ console: ConsoleId, _ region: String, _ operation: Operation?) throws -> [String: String] {
        let list = region.lowercased() + "list"
        let address = Self.site + (console == .ps2 ? "psx2/" + list + "2.html" : list + ".html")
        let name = console.label + "-" + list + ".txt"
        if let known = try folder.find(name) as? StorageFile, (0..<60 * Self.day).contains(now() - known.modified) {
            let lines = try known.readAll(maxSize: Self.maxSize).text().components(separatedBy: "\n").map { $0.components(separatedBy: "\t") }
            return Dictionary(lines.filter { $0.count == 2 }.map { ($0[0], $0[1]) }) { $1 }
        }
        guard let page = try read(address, operation) else { throw IOException("The list does not exist.") }
        let pages = Self.parseList(Self.decode(page), address)
        if pages.isEmpty { throw IOException("The list has another form.") }
        quietly { try folder.write(name, pages.map { $0.id + "\t" + $0.page + "\n" }.joined().utf8Bytes) }
        return Dictionary(uniqueKeysWithValues: pages.map { ($0.id, $0.page) })
    }

    private static func readKept(_ file: StorageFile) -> GameData? {
        guard let data = try? file.readAll(maxSize: maxSize), let json = JsonText.objectOf(data.text()) else { return nil }
        return GameData(
            title: json.text("title"), region: json.text("region"), genre: json.text("genre"), developer: json.text("developer"), publisher: json.text("publisher"),
            releaseDate: json.text("releaseDate"), description: json.text("description"), coverUrl: json.text("coverUrl"), page: json.text("page")
        )
    }

    private static func toJson(_ data: GameData) -> String {
        let values = [
            ("title", data.title), ("region", data.region), ("genre", data.genre), ("developer", data.developer), ("publisher", data.publisher),
            ("releaseDate", data.releaseDate), ("description", data.description), ("coverUrl", data.coverUrl), ("page", data.page),
        ]
        return Json.object(JsonObject(values.map { ($0.0, .text($0.1)) })).written
    }

    /// Address of the page as the site builds it: the PS1 pages are sorted by the first letter of the title.
    static func guessPage(_ console: ConsoleId, _ id: String, _ title: String) -> String? {
        if console == .ps2 { return site + "psx2/games2/" + id + ".html" }
        guard let first = title.unicodeScalars.first(where: { $0.properties.isAlphabetic || $0.properties.generalCategory == .decimalNumber }) else { return nil }
        // Letters such as ß have no capital letter of their own.
        let capital = String(first).uppercased().unicodeScalars
        let folder = first.properties.generalCategory == .decimalNumber ? "0-9" : String(capital.count == 1 ? capital.first! : first)
        return WebAddress.encode(site + "games/" + regionLetter(id) + "/" + folder + "/" + id + ".html")
    }

    /// Address of the cover without loading the page, or nil.
    static func guessCover(_ console: ConsoleId, _ id: String, _ title: String) -> String? {
        if console == .ps2 { return site + "psx2/images2/covers/" + id + ".jpg" }
        return guessPage(console, id, title)?.replacingOccurrences(of: "/games/", with: "/images/covers/").replacingOccurrences(of: ".html", with: ".jpg")
    }

    /// Reads the tables of a page. The rows are found by their labels.
    static func parse(_ html: String, _ page: String) -> GameData {
        let nodes = HtmlTree(html).nodes
        // Some pages use a name for more than one element.
        func below(_ id: String, _ name: String) -> [HtmlNode] { nodes.filter { $0.attribute("id") == id }.flatMap { $0.descendants.filter { $0.name == name } } }
        var values: [String: String] = [:]
        for row in below("table4", "tr") {
            let cells = row.children.filter { $0.name == "td" }
            if cells.count < 2 { continue }
            let label = textOf(cells[0]).uppercased()
            if !label.isEmpty && values[label] == nil { values[label] = textOf(cells[1]) }
        }
        func value(_ label: String) -> String { (values[label] ?? "").trimStart(" ./").trimEnd(" ./") }
        let region = switch value("REGION").uppercased() {
        case "PAL": "Europe"
        case "NTSC-U": "US"
        case "NTSC-J": "Japan"
        default: ""
        }
        let covers = below("table2", "td").filter { $0.attribute("class").contains("sectional") }.flatMap(\.descendants)
        let cover = covers.first { $0.name == "img" && $0.attribute("src").contains("covers/") }
        return GameData(
            title: value("OFFICIAL TITLE"), region: region, genre: value("GENRE / STYLE"), developer: value("DEVELOPER"), publisher: value("PUBLISHER"),
            releaseDate: value("DATE RELEASED"), description: below("table16", "td").first.map { paragraphsOf($0.html) } ?? "",
            coverUrl: cover.flatMap { addressOf(page, $0.attribute("src")) } ?? "", page: page
        )
    }

    /// ID and page of every disc in a list of the site.
    static func parseList(_ html: String, _ address: String) -> [(id: String, page: String)] {
        let source = html as NSString
        var pages: [(id: String, page: String)] = []
        var known = Set<String>()
        func placeOf(_ text: String, _ from: Int) -> Int? {
            let place = source.range(of: text, options: [.caseInsensitive, .literal], range: NSRange(location: from, length: source.length - from))
            return place.location == NSNotFound ? nil : place.location
        }
        var next = placeOf("<tr", 0)
        while let start = next, let end = placeOf("</tr>", start) {
            let row = source.substring(with: NSRange(location: start, length: end - start))
            if let page = pageLink.find(row).flatMap({ addressOf(address, $0[1]) }) {
                for id in listedId.findAll(tag.replace(row, with: " ")) where known.insert(id.value).inserted { pages.append((id.value, page)) }
            }
            next = placeOf("<tr", end)
        }
        return pages
    }

    /// Text of a page. Some pages are UTF-16, the others use UTF-8 or the old Windows code page.
    static func decode(_ html: [UInt8]) -> String {
        let isLittle = html.starts(with: [0xFF, 0xFE])
        if !isLittle && !html.starts(with: [0xFE, 0xFF]) { return GameTitles.decode(html) }
        let units = stride(from: 2, to: html.count - 1, by: 2).map { UInt16(isLittle ? html.u16le($0) : html.u16be($0)) }
        return String(decoding: units, as: UTF16.self)
    }

    /// The site knows three regions: U, P (Europe) and J with all Asian countries.
    private static func regionLetter(_ id: String) -> String {
        switch TitleIds.regionOf(id) {
        case "US": "U"
        case "Europe": "P"
        default: "J"
        }
    }

    private static func addressOf(_ page: String, _ link: String) -> String? {
        URL(string: WebAddress.encode(page)).flatMap { URL(string: WebAddress.encode(link.trim()), relativeTo: $0)?.absoluteString }
    }

    private static func textOf(_ node: HtmlNode) -> String { gaps.replace(node.text, with: " ").trim() }

    private static func paragraphsOf(_ html: String) -> String {
        let text = ConsoleText.decodeHtml(tag.replace(lineBreak.replace(gaps.replace(html, with: " "), with: "\n"), with: ""))
        return text.components(separatedBy: "\n").map { $0.trim() }.filter { !$0.isEmpty }.joined(separator: "\n\n")
    }
}
