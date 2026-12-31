import Foundation

/// What the update site tells about a title.
struct UpdateTitle: Hashable {
    let titleId: String
    let name: String
    let contentId: String
    let publisher: String
    let region: String
    let coverUrl: String?

    /// The second line below the name.
    var details: String { Texts.listOf([titleId, t(region), publisher, contentId]) }
}

/// The public title pages of prosperopatches.com. The list of updates and the downloads are protected against programs, so the user opens them in the page itself.
/// Only the data at the top of the page is read here.
enum UpdateSite {
    static let address = "https://prosperopatches.com/"

    /// Hides the parts of the page that take away space: its menu, footer, share buttons. It runs in the web view after a page is loaded.
    static let layoutScript = """
        (function () {
          var style = document.createElement('style');
          style.textContent = 'header.navbar, footer.bd-footer, .share-icon, .skippy { display: none !important; }';
          document.head.appendChild(style);
        })();

        """

    private static let webPath = Pattern("https?://[^/?#\\s]+/([^?#]*).*", ignoreCase: true, dotAll: true)
    private static let spaces = Pattern("[\\s\\u00A0]+")

    static func pageOf(_ titleId: String) -> String { address + titleId }

    /// File name of a package address, nil when the address leads to something else.
    static func packageName(_ address: String) -> String? {
        guard let path = webPath.matchEntire(address.trim())?[1], path.hasSuffixIgnoreCase(".pkg") else { return nil }
        // A plus sign in a path is a plus sign.
        let name = path.substringAfterLast("/").replacingOccurrences(of: "+", with: "%2B")
        return FileNames.clean(ConsoleText.decode(ConsoleText.unescape(name)), fallback: "update.pkg")
    }

    /// Data of a title, or nil when the site does not know it.
    static func find(_ titleId: String, operation: Operation? = nil) throws -> UpdateTitle? {
        try Web.text(pageOf(titleId), operation: operation).flatMap { parse($0, titleId) }
    }

    /// Reads the name, the cover and the list "Title ID", "Content ID" ... at the side of the page.
    static func parse(_ html: String, _ titleId: String) -> UpdateTitle? {
        let page = HtmlPage.parse(html)
        var values: [String: String] = [:]
        for item in page.all("li") where item.attribute("class").contains("bd-links-group") {
            guard let heading = item.elements.first(where: { $0.name == "strong" }) else { continue }
            // The heading can contain a link such as "View" behind its text.
            let key = clean(heading.ownText).lowercased()
            if !key.isEmpty && values[key] == nil { values[key] = clean(item.textWithout(heading)) }
        }
        let name = clean(page.all("h1").first { $0.attribute("class").contains("bd-title") }?.text ?? "")
        if name.isEmpty && values["title id"] == nil { return nil }
        let cover = page.all("meta").first { $0.attribute("name") == "twitter:image" }?.attribute("content")
        return UpdateTitle(
            titleId: values["title id"]?.nilIfEmpty ?? titleId, name: name, contentId: values["content id"] ?? "", publisher: values["publisher"] ?? "",
            region: values["region"] ?? "", coverUrl: cover.flatMap { $0.hasPrefixIgnoreCase("https://") && Web.isAddress($0) ? $0 : nil }
        )
    }

    private static func clean(_ text: String) -> String { spaces.replace(text, with: " ").trim() }
}
