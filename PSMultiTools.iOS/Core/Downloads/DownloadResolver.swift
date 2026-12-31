import Foundation

/// The real address of a list entry at the time of the download.
struct ResolvedDownload: Hashable {
    let url: String
    let version: String
    var fileName: String?
    var sha256: String?

    /// Name of the download for the user: the title, with the version when the title does not have it.
    func titleOf(_ entry: DownloadEntry) -> String {
        let title = t(entry.title)
        return version.isEmpty || title.contains(version) ? title : "\(title) \(version)"
    }
}

/// An element of the lists of Sony.
private final class SonyListElement {
    let name: String
    let attributes: [String: String]
    private(set) weak var parent: SonyListElement?
    private(set) var text = ""
    private var children: [SonyListElement] = []

    init(_ name: String, _ attributes: [String: String], _ parent: SonyListElement?) {
        self.name = name
        self.attributes = attributes
        self.parent = parent
        parent?.children.append(self)
    }

    /// All elements inside with this name, in the order of the list.
    func elements(_ name: String) -> [SonyListElement] { children.flatMap { ($0.name == name ? [$0] : []) + $0.elements(name) } }

    /// The text also belongs to the elements around this one.
    func add(_ text: String) {
        self.text += text
        parent?.add(text)
    }
}

/// Builds the tree of a list.
private final class SonyListReader: NSObject, XMLParserDelegate {
    private var root: SonyListElement?
    private var current: SonyListElement?

    /// Nil when the text is damaged.
    static func read(_ text: String) -> SonyListElement? {
        var text = text.trimmingCharacters(in: CharacterSet(charactersIn: "\u{FEFF} \t\r\n"))
        // The first line can name the encoding of the file. The text has another one by now.
        if text.hasPrefix("<?xml"), let end = text.range(of: "?>") { text = String(text[end.upperBound...]).trim() }
        let reader = SonyListReader()
        let parser = XMLParser(data: Data(text.utf8))
        parser.delegate = reader
        parser.shouldResolveExternalEntities = false
        return parser.parse() ? reader.root : nil
    }

    func parser(_ parser: XMLParser, didStartElement name: String, namespaceURI: String?, qualifiedName: String?, attributes: [String: String]) {
        let element = SonyListElement(name, attributes, current)
        if root == nil { root = element }
        current = element
    }

    func parser(_ parser: XMLParser, didEndElement name: String, namespaceURI: String?, qualifiedName: String?) { current = current?.parent }

    func parser(_ parser: XMLParser, foundCharacters text: String) { current?.add(text) }

    func parser(_ parser: XMLParser, foundCDATA data: Data) { current?.add(String(decoding: data, as: UTF8.self)) }
}

/// Finds the address of an entry: the newest release on GitHub, the newest firmware from Sony or the fixed address. It remembers the releases that it has found.
final class DownloadResolver: @unchecked Sendable {
    private static let ps3Update = Pattern("SystemSoftwareVersion=([0-9.]+);CDN=(http\\S+?PS3UPDAT\\.PUP)")
    static let ps5Recovery = Pattern("https://[^\"'\\s<>]+/rec_[0-9a-f]+/PS5UPDATE\\.PUP")
    private static let ps5Label = Pattern("^[0-9]+\\.[0-9]+-[0-9]+\\.[0-9]+\\.[0-9]+")
    private static let leadingV = Pattern("^[vV]\\.?(?=[0-9])")

    private let read: (_ url: String, _ operation: Operation?) throws -> String?
    private let known = Atomic<[String: ResolvedDownload]>([:])

    /// - Parameter read: Reads a page, nil when it does not exist.
    init(read: @escaping (_ url: String, _ operation: Operation?) throws -> String? = { try Web.text($0, operation: $1) }) { self.read = read }

    /// - Parameter mirror: Address of the own download server, or nil, see ``DownloadCatalog/mirrorOr(_:)``.
    func resolve(_ entry: DownloadEntry, _ mirror: String?, operation: Operation? = nil) throws -> ResolvedDownload {
        if entry.isMirror {
            guard let address = DownloadCatalog.expandMirror(entry.url, mirror) else {
                throw UserException(t("This build has no address for the download server. Enter it in the settings under Downloads."))
            }
            return ResolvedDownload(url: address, version: entry.version, fileName: entry.fileName)
        }
        if entry.isFirmwareFeed { return try firmware(entry.url, operation) }
        let fixed = ResolvedDownload(url: entry.url, version: entry.version, fileName: entry.fileName)
        guard let repo = entry.repo, let asset = entry.asset else { return fixed }
        // GitHub allows only a limited number of requests, and projects move. The address in the list still works then.
        do {
            // The list shows the newest version of each project, also when it is a test version.
            guard var newest = try latestRelease(repo, asset, operation: operation, prefersFinished: false) else { return fixed }
            newest.fileName = entry.fileName ?? newest.fileName
            return newest
        } catch is IOException {
            try operation?.throwIfCancelled()
            return fixed
        } catch is UserException {
            return fixed
        }
    }

    /// The newest release that contains a matching file. Nil when no release has one.
    /// - Parameters:
    ///   - asset: Name of the file. * stands for any text, ? for one character.
    ///   - prefersFinished: Takes a test version only from projects that have no finished one.
    func latestRelease(_ repo: String, _ asset: String, operation: Operation? = nil, prefersFinished: Bool = true) throws -> ResolvedDownload? {
        let key = "\(repo)|\(asset)|\(prefersFinished)"
        if let found = known.run({ $0[key] }) { return found }
        let address = "https://api.github.com/repos/\(repo)/releases?per_page=8"
        guard let text = try read(address, operation) else { throw UserException(t("Nothing found at {0}.", address)) }
        let releases: Json
        do {
            releases = try JsonText.parse(text)
        } catch {
            throw IOException("The answer of the server is damaged.", cause: error)
        }
        let found = Self.choose(releases, asset, prefersFinished)
        if let found { known.run { $0[key] = found } }
        return found
    }

    /// Reads the update lists that the consoles use themselves.
    private func firmware(_ address: String, _ operation: Operation?) throws -> ResolvedDownload {
        let parts = address.components(separatedBy: ":")
        let type = parts.at(2) ?? "system"
        switch parts[1] {
        case "ps3": return try ps3(operation)
        case "psvita": return try vita(operation)
        case "ps4": return try ps4or5("PS4UPDATE", "http://fus01.ps4.update.playstation.net/update/ps4/list/us/ps4-updatelist.xml", type, nil, operation)
        default:
            return try ps4or5(
                "PS5UPDATE", "http://fus01.ps5.update.playstation.net/update/ps5/official/tJMRE80IbXnE9YuG0jzTXgKEjIMoabr6/list/us/updatelist.xml", type,
                "https://www.playstation.com/en-us/support/hardware/ps5/system-software/", operation
            )
        }
    }

    private func ps3(_ operation: Operation?) throws -> ResolvedDownload {
        let list = try readList("http://fus01.ps3.update.playstation.net/update/ps3/list/us/ps3-updatelist.txt", operation)
        guard let match = Self.ps3Update.findAll(list).last else { throw UserException(t("The update list of the PS3 has an unknown format.")) }
        let version = match[1].trimEnd("0")
        return ResolvedDownload(url: match[2], version: version, fileName: "PS3UPDAT \(version).PUP")
    }

    private func vita(_ operation: Operation?) throws -> ResolvedDownload {
        let root = try Self.rootOf(readList("http://fus01.psp2.update.playstation.net/update/psp2/list/us/psp2-updatelist.xml", operation))
        guard let version = root.elements("version").first else { throw Self.unknownFormat() }
        let label = version.attributes["label"] ?? ""
        return ResolvedDownload(url: try Self.imageOf(version), version: label, fileName: "PSP2UPDAT \(label).PUP")
    }

    /// - Parameter support: Page with a link to the file for a reinstallation, which is not always in the list.
    private func ps4or5(_ name: String, _ list: String, _ type: String, _ support: String?, _ operation: Operation?) throws -> ResolvedDownload {
        let root = try Self.rootOf(readList(list, operation))
        let recovery = root.elements("recovery_pup").first { $0.attributes["type"] == "default" }
        let system = root.elements("system_pup").first { $0.parent?.name != "recovery_pup" }
        if type == "recovery" && recovery == nil, let support {
            let newest = Self.shortLabel(system?.attributes["label"] ?? "")
            if let match = Self.ps5Recovery.find(try readList(support, operation)) {
                return ResolvedDownload(url: match.value, version: newest, fileName: [name, newest, type].filter { !$0.isEmpty }.joined(separator: " ") + ".PUP")
            }
        }
        guard let chosen = type == "recovery" ? recovery : system else { throw Self.unknownFormat() }
        let label = Self.shortLabel((type == "recovery" ? chosen.elements("system_pup").first : chosen)?.attributes["label"] ?? "")
        return ResolvedDownload(url: try Self.imageOf(chosen), version: label, fileName: "\(name) \(label) \(type).PUP")
    }

    private func readList(_ url: String, _ operation: Operation?) throws -> String {
        guard let text = try read(url, operation) else { throw UserException(t("Sony's update list is not available.")) }
        return text
    }

    /// - Parameter releases: The answer of GitHub, which has the newest release first.
    static func choose(_ releases: Json, _ asset: String, _ prefersFinished: Bool) -> ResolvedDownload? {
        let pattern = Pattern(asset.map { $0 == "*" ? ".*" : $0 == "?" ? "." : NSRegularExpression.escapedPattern(for: String($0)) }.joined(), ignoreCase: true)
        let all = (releases.list ?? []).compactMap(\.object)
        for release in prefersFinished ? all.filter({ $0.text("prerelease") != "true" }) + all.filter({ $0.text("prerelease") == "true" }) : all {
            for file in release.list("assets").compactMap(\.object) where pattern.matches(file.text("name")) && !file.text("browser_download_url").isEmpty {
                let digest = file.text("digest")
                return ResolvedDownload(
                    url: file.text("browser_download_url"), version: versionOf(release.text("tag_name"), file.text("updated_at")), fileName: file.text("name"),
                    sha256: digest.hasPrefix("sha256:") ? digest.removePrefix("sha256:") : nil
                )
            }
        }
        return nil
    }

    /// "26.08-14.42.00.01-00.00.00.0.1" becomes "26.08-14.42.00", as the PS5 shows it.
    static func shortLabel(_ label: String) -> String { ps5Label.find(label)?.value ?? label }

    /// "v1.2" becomes "1.2". Tags without a number, such as "latest", are replaced by the date of the file.
    static func versionOf(_ tag: String, _ date: String) -> String { tag.contains(where: \.isAsciiDigit) ? leadingV.replace(tag, with: "") : String(date.prefix(10)) }

    private static func imageOf(_ element: SonyListElement) throws -> String {
        guard let image = element.elements("image").first?.text.trim(), !image.isEmpty else { throw unknownFormat() }
        return image
    }

    private static func unknownFormat() -> UserException { UserException(t("The update list has an unknown format.")) }

    private static func rootOf(_ text: String) throws -> SonyListElement {
        // The lists have no definitions of their own. Reading them could load other files.
        guard !text.contains("<!DOCTYPE"), let root = SonyListReader.read(text) else { throw unknownFormat() }
        return root
    }
}
