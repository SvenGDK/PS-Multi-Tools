import Foundation

/// Answer of webMAN MOD to a command.
struct WebManReply: Hashable {
    let isAccepted: Bool
    let text: String
}

/// A file or folder in a list of webMAN MOD.
struct WebManEntry: Hashable {
    let name: String
    /// Complete path for web addresses, escaped.
    let path: String
    let isFolder: Bool
    /// Size in bytes. Large files of old versions are rounded.
    let size: Int
}

/// A ps3netsrv server the console is connected with.
struct WebManServer: Hashable {
    /// The first part of its paths on the console, for example "net0".
    let name: String
    let host: String
    let port: Int
}

/// What webMAN MOD found out about a backup during its last scan.
struct WebManGame: Hashable {
    /// The title on the XMB.
    let title: String
    /// The path or web address of the picture, "" when there is none.
    let icon: String
}

/// The games of the last scan by their readable path, in upper or lower case. They come in the order of the paths.
struct WebManGames: Sequence {
    private var places: [String: Int] = [:]
    private var games: [(key: String, value: WebManGame)] = []

    fileprivate init() {}

    /// The first game with a path counts.
    fileprivate mutating func add(_ path: String, _ game: WebManGame) {
        if self[path] != nil { return }
        places[path.lowercased()] = games.count
        games.append((path, game))
    }

    subscript(_ path: String) -> WebManGame? { places[path.lowercased()].map { games[$0].value } }

    var count: Int { games.count }

    var isEmpty: Bool { games.isEmpty }

    func makeIterator() -> IndexingIterator<[(key: String, value: WebManGame)]> { games.sortedBy { $0.key.lowercased() }.makeIterator() }
}

/// Temperatures in degrees Celsius.
struct WebManStatus: Hashable {
    let cpu: Int
    let rsx: Int
}

/// The web server of webMAN MOD on the PS3: commands, lists of folders on the console and on its network servers, and files.
final class WebManClient: Sendable {
    static let defaultPort = 80

    /// List of the games, written by the last scan.
    private static let gameList = "/dev_hdd0/xmlhost/game_plugin/mygames.xml"
    private static let usualTime = 30_000
    private static let longTime = 600_000
    private static let maxPage = 8 << 20

    let host: String
    let port: Int

    init(host: String, port: Int = WebManClient.defaultPort) {
        self.host = host.trim()
        self.port = port
    }

    /// Start page of the web interface.
    var address: String { addressOf("/") }

    /// Address of a page such as "/setup.ps3" for a browser.
    func addressOf(_ path: String) -> String { "http://\(ConsoleHttp.hostName(host))\(port == Self.defaultPort ? "" : ":\(port)")\(path)" }

    /// Sends a command. Fails when the console cannot be reached, a refused command is a normal answer.
    func send(_ command: WebManCommand, _ values: [String], _ operation: Operation) throws -> WebManReply {
        try send(command.pathFor(values: values), operation, takesLong: command.takesLong, endsConnection: command.endsConnection)
    }

    /// Sends a command. Cancelling stops the waiting, the console may finish the command anyway.
    /// - Parameters:
    ///   - path: The address behind the host name, escaped.
    ///   - takesLong: Waits up to ten minutes for the answer.
    ///   - endsConnection: A connection that ends without an answer is a success.
    func send(_ path: String, _ operation: Operation, takesLong: Bool = false, endsConnection: Bool = false) throws -> WebManReply {
        do {
            return try operation.guarded(HttpStream.open(host, port, path, operation, answerTime: takesLong ? Self.longTime : Self.usualTime)) { answer in
                let page = ConsoleText.decode(try answer.readAll(Self.maxPage) ?? [])
                let text = WebManPages.textOf(page)
                if !answer.isSuccess { return WebManReply(isAccepted: false, text: Self.reasonOf(answer.status, text)) }
                // Some errors come as a normal page: "ERROR: Not in XMB!".
                guard let mounted = WebManPages.mountAnswer(page) else { return WebManReply(isAccepted: !text.contains("ERROR"), text: text) }
                return mounted.isEmpty ? WebManReply(isAccepted: false, text: t("webMAN MOD could not mount the backup.")) : WebManReply(isAccepted: true, text: mounted)
            }
        } catch let error as IOException {
            // A console that restarts does not finish its answer.
            if endsConnection && !(error is NotConnectedException) && !(error is SocketTimeoutException) { return WebManReply(isAccepted: true, text: "") }
            throw noConnection(error)
        }
    }

    private static func reasonOf(_ status: Int, _ text: String) -> String {
        switch status {
        case 403: t("webMAN MOD does not allow connections from this device. Allow remote access in its setup.")
        case 501: t("This version of webMAN MOD does not know the command.")
        case 503: t("webMAN MOD is busy. Try again when it has finished.")
        case 404: t("The path does not exist on the PS3.")
        default: text.nilIfEmpty ?? t("The console answered with error {0}.", status)
        }
    }

    /// True when webMAN MOD answers.
    func isReachable(_ operation: Operation) throws -> Bool {
        do {
            return try operation.guarded(HttpStream.open(host, port, "/", operation, answerTime: 8000)) { $0.isSuccess }
        } catch is IOException {
            return false
        }
    }

    /// Temperatures, or nil when the answer has none.
    func readStatus(_ operation: Operation) throws -> WebManStatus? { WebManPages.temperatures(try send("/cpursx_ps3", operation).text) }

    /// Files and folders of a folder. Nil when it does not exist. `path` is escaped, for example "/net0/PS3ISO".
    func list(_ path: String, _ operation: Operation) throws -> [WebManEntry]? {
        let folder = path.trimEnd("/")
        return try get(folder + "/", Self.maxPage, operation).map { WebManPages.parseList(ConsoleText.decode($0), folder) }
    }

    /// The network servers that are turned on in the setup of webMAN MOD.
    func listServers(_ operation: Operation) throws -> [WebManServer] { try get("/", Self.maxPage, operation).map { WebManPages.parseServers(ConsoleText.decode($0)) } ?? [] }

    /// Titles and pictures from the last scan. Empty when there was none.
    func readGames(_ operation: Operation) throws -> WebManGames { WebManPages.parseGames(ConsoleText.decode(try get(Self.gameList, 32 << 20, operation) ?? [])) }

    /// A small file, or nil when it does not exist or is too large. `path` is escaped.
    func get(_ path: String, _ maxSize: Int, _ operation: Operation) throws -> [UInt8]? {
        do {
            return try operation.guarded(HttpStream.open(host, port, path, operation, answerTime: Self.usualTime)) { $0.isSuccess ? try $0.readAll(maxSize) : nil }
        } catch let error as IOException {
            throw noConnection(error)
        }
    }

    /// The start of a large file, nil when it does not exist. The server only sends files from the beginning, so later parts need the data in front of them.
    /// Everything up to the last position that was read stays in memory, at most `maxSize` bytes.
    func openStart(_ path: String, _ maxSize: Int, _ operation: Operation) throws -> RandomSource? { try request(path, operation).map { StartSource($0, maxSize) } }

    /// A whole file, to read it once from the start to the end. Nil when it does not exist. It belongs into ``Operation/guarded(_:_:)``.
    func open(_ path: String, _ operation: Operation) throws -> RemoteContent? {
        try request(path, operation).map { RemoteContent(length: $0.length, stream: $0.content, resource: $0) }
    }

    private func request(_ path: String, _ operation: Operation) throws -> HttpStream? {
        do {
            let answer = try HttpStream.open(host, port, path, operation, answerTime: Self.usualTime)
            if answer.isSuccess && answer.length >= 0 { return answer }
            answer.close()
            return nil
        } catch let error as IOException {
            throw noConnection(error)
        }
    }

    private func noConnection(_ error: IOException) -> UserException {
        UserException(t("No answer from {0}. Check the address and that webMAN MOD is running on the PS3.", host), cause: error)
    }
}

/// Keeps the received start of a file, so it can be read at any position up to a limit.
private final class StartSource: RandomSource {
    private let answer: HttpStream
    private let maxSize: Int
    private let lock = Lock()
    private var data: [UInt8] = []
    private var received = 0

    init(_ answer: HttpStream, _ maxSize: Int) {
        self.answer = answer
        self.maxSize = maxSize
    }

    var size: Int { answer.length }

    func read(_ position: Int, _ buffer: UnsafeMutableRawPointer, _ count: Int) throws -> Int {
        if position >= size { return -1 }
        let part = min(count, size - position)
        if position + part > maxSize { throw EOFException() }
        try lock.run {
            try receive(position + part)
            data.withUnsafeBytes { buffer.copyMemory(from: $0.baseAddress! + position, byteCount: part) }
        }
        return part
    }

    private func receive(_ wanted: Int) throws {
        if wanted > data.count { data += bytes(min(maxSize, max(wanted, data.count * 2, 1 << 18)) - data.count) }
        while received < wanted {
            do {
                let read = try answer.content.read(&data, offset: received, count: wanted - received)
                if read < 0 { throw EOFException() }
                received += read
            } catch let error as IOException {
                throw UserException(t("The connection to the PS3 was lost."), cause: error)
            }
        }
    }

    func close() { answer.close() }
}

/// Paths of the console in web addresses.
enum WebManPath {
    /// Escapes everything except for "/". File names can contain #, ? and %, which would break the request.
    static func escape(_ path: String) -> String { ConsoleHttp.encodePath(path) }

    /// Escapes everything, also "/".
    static func escapeValue(_ value: String) -> String { ConsoleHttp.encode(value) }

    /// Escapes a name whose letters are not UTF-8, for example from a server on Windows.
    static func escape(_ name: [UInt8]) -> String {
        var text: [UInt8] = []
        for byte in name {
            switch byte {
            case 97...122, 65...90, 48...57, 45, 46, 95, 126, 47: text.append(byte)
            default: text += "%\(hex(Int(byte), digits: 2))".utf8
            }
        }
        return text.text()
    }

    /// The readable path. webMAN MOD writes "+" for a space.
    static func unescape(_ path: String) -> String { ConsoleText.decode(ConsoleText.unescape(path)) }
}

/// Reads the pages of webMAN MOD.
enum WebManPages {
    private static let listRow = Pattern("<tr><td[^>]*><a class=\"[^\"]*\"(?: href=\"([^\"]*)\")?[^>]*>(.*?)</a>\\s*<td>(.*?)<td>", dotAll: true)
    private static let serverLink = Pattern("href=\"/(net[0-9])\"[^>]*>\\s*net[0-9]\\s*\\(([^():]+):([0-9]{1,5})\\)")
    private static let gameTable = Pattern("<T(?:able)? key=\"[^\"]*\"[^>]*>(.*?)</T(?:able)?>", dotAll: true)
    private static let gamePair = Pattern("<P(?:air)? key=\"([A-Za-z0-9_]+)\"><(?:String)?>(.*?)</(?:String)?></P(?:air)?>", dotAll: true)
    private static let exactSize = Pattern("title=\"([0-9.,' \\u00A0]+)\\s*[^0-9][^\"]*\">")
    private static let roundedSize = Pattern("([0-9.,']+)\\s*([KMGB])", ignoreCase: true)
    private static let degrees = Pattern("CPU:\\s*([0-9]+).*?RSX:\\s*([0-9]+)", dotAll: true)
    private static let scripts = Pattern("<(script|noscript|style|title)[^>]*>.*?</\\1>", ignoreCase: true, dotAll: true)
    private static let lineBreaks = Pattern("<(?:br|hr|p|h1|h2|div|tr)\\b[^>]*>", ignoreCase: true)
    private static let tags = Pattern("<[^>]*>")
    private static let spaces = Pattern("[\\s\\u0085\\p{Z}]+")

    static func temperatures(_ text: String) -> WebManStatus? {
        guard let match = degrees.find(text), let cpu = match[1].toInt(), let rsx = match[2].toInt() else { return nil }
        return WebManStatus(cpu: cpu, rsx: rsx)
    }

    static func parseList(_ page: String, _ folder: String) -> [WebManEntry] {
        listRow.findAll(page).compactMap { row in
            let link = row[1]
            let label = ConsoleText.decodeHtml(tags.replace(row[2], with: "")).trim()
            if label == ".." || label == "." || link.isEmpty { return nil }
            let path = link.hasPrefix("/") ? link : "\(folder)/\(link)"
            let name = WebManPath.unescape(path.substringAfterLast("/"))
            if name.isEmpty { return nil }
            // The start page only lists drives, and shows their free space instead of a size.
            let isFolder = folder.isEmpty || row[3].containsIgnoreCase("&lt;dir")
            return WebManEntry(name: name, path: path, isFolder: isFolder, size: isFolder ? 0 : parseSize(row[3]))
        }
    }

    static func parseServers(_ page: String) -> [WebManServer] {
        serverLink.findAll(page).compactMap { match in match[3].toInt().map { WebManServer(name: match[1], host: match[2].trim(), port: $0) } }.distinctBy(\.name)
    }

    /// The list has a format of its own: older versions write complete tags, newer ones only the first letters.
    static func parseGames(_ list: String) -> WebManGames {
        var games = WebManGames()
        for table in gameTable.findAll(list) {
            let pairs = gamePair.findAll(table[1]).map { ($0[1], ConsoleText.decodeHtml($0[2]).trim()) }
            let values = Dictionary(pairs, uniquingKeysWith: { _, last in last })
            guard let title = values["title"]?.nilIfEmpty, let action = values["module_action"],
                  let start = action.range(of: "/mount_ps3/", options: .caseInsensitive) else { continue }
            // The path starts with the last sign of the command.
            games.add(WebManPath.unescape("/" + action[start.upperBound...]), WebManGame(title: title, icon: values["icon"] ?? ""))
        }
        return games
    }

    /// The size is exact in the tooltip and rounded in the text: title="4,697,882,624 Byte">4480 MB.
    private static func parseSize(_ cell: String) -> Int {
        if let exact = exactSize.find(cell) { return digitsOf(exact[1]) }
        guard let rounded = roundedSize.find(tags.replace(cell, with: "")) else { return 0 }
        let shift = switch rounded[2].uppercased() {
        case "K": 10
        case "M": 20
        case "G": 30
        default: 0
        }
        return digitsOf(rounded[1]) << shift
    }

    private static func digitsOf(_ text: String) -> Int { text.filter(\.isAsciiDigit).toInt() ?? 0 }

    /// What a page says about a mounted backup: the text behind the picture of the game. Returns "" when the mount has failed and nil when the page is about something else.
    /// A failure is only the word "Error!" in the language of the console. Every other text has a second part or something in bold.
    static func mountAnswer(_ page: String) -> String? {
        let content = contentOf(page)
        guard let start = content.range(of: "id=\"mount\"", options: .literal), let picture = content.range(of: "<img ", options: [.literal, .backwards]),
              picture.lowerBound > start.lowerBound, let line = content.range(of: "<hr", options: .literal, range: picture.lowerBound..<content.endIndex) else { return nil }
        let answer = String(content[line.upperBound...])
        if !answer.contains("<hr") && !answer.contains("<b>") { return "" }
        // Behind the next line is only the link that unmounts the game.
        return textOf("<hr" + answer.substringBefore("<hr").replacingOccurrences(of: "<br>", with: " ")).nilIfEmpty
    }

    /// The part of a page with the answer. Newer versions put it into its own element behind the menu.
    private static func contentOf(_ page: String) -> String {
        var content = page
        if let start = content.range(of: "id=\"content\"", options: .literal),
           let open = content.range(of: ">", options: .literal, range: start.upperBound..<content.endIndex) {
            content = String(content[open.upperBound...])
        }
        return content.substringBefore("<div style=\"position:fixed")
    }

    /// The readable part of an answer, without the name of the program and buttons.
    static func textOf(_ page: String) -> String {
        let text = ConsoleText.decodeHtml(tags.replace(lineBreaks.replace(scripts.replace(contentOf(page), with: ""), with: "\n"), with: ""))
        let lines = text.components(separatedBy: "\n").map { spaces.replace($0, with: " ").trim() }.filter { $0.utf16.count > 1 && !$0.hasPrefixIgnoreCase("webMAN") }
        let result = lines.prefix(6).joined(separator: "\n")
        return result.count <= 400 ? result : result.prefix(400) + "..."
    }
}
