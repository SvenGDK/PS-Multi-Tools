import Foundation

/// The open file of a package. After its release it closes as soon as nobody reads any more.
private final class SharedSource {
    let source: RandomSource
    private let lock = Lock()
    private var readers = 0
    private var isReleased = false

    init(_ source: RandomSource) { self.source = source }

    func read(_ position: Int, _ buffer: UnsafeMutableRawPointer, _ count: Int) throws -> Int {
        try lock.run {
            if isReleased { throw IOException("The file is closed.") }
            readers += 1
        }
        defer {
            lock.run {
                readers -= 1
                closeWhenUnused()
            }
        }
        return try source.read(position, buffer, count)
    }

    func release() {
        lock.run {
            isReleased = true
            closeWhenUnused()
        }
    }

    private func closeWhenUnused() { if isReleased && readers == 0 { source.close() } }
}

/// A package that the server offers. Its file stays open until the package is removed.
final class SharedPackage: @unchecked Sendable {
    private static let blockSize = 1 << 20
    let id: String
    let name: String
    let size: Int
    fileprivate let icon: [UInt8]?
    private let lock = Lock()
    private var source: SharedSource
    /// One entry for each block of 1 MB, true when the console has it.
    private var sent: [Bool]
    private var count = 0
    private var lastTime = 0

    fileprivate init(_ id: String, _ name: String, _ source: RandomSource, _ icon: [UInt8]?) {
        self.id = id
        self.name = name
        self.icon = icon
        self.source = SharedSource(source)
        size = source.size
        sent = [Bool](repeating: false, count: (size + Self.blockSize - 1) / Self.blockSize)
    }

    /// Time of the last sent block in milliseconds, 0 when the console has not loaded anything.
    var lastRequest: Int { lock.run { lastTime } }

    /// Part of the file that the console has loaded, 0 to 1. Repeated requests do not count twice.
    var progress: Double { lock.run { sent.isEmpty ? 1 : Double(count) / Double(sent.count) } }

    var loaded: Int { Int(Double(size) * progress) }

    /// Begins a new try. It waits for the console again and reads from the new source, because the old one can belong to a drive that was unplugged.
    fileprivate func restart(_ source: RandomSource) {
        lock.run {
            lastTime = 0
            if self.source.source === source { return }
            self.source.release()
            self.source = SharedSource(source)
        }
    }

    fileprivate func markSent(_ offset: Int, _ length: Int) {
        let end = offset + length
        lock.run {
            lastTime = currentTime
            var block = offset / Self.blockSize
            // A block counts when its last byte was sent.
            while block < sent.count && min(size, (block + 1) * Self.blockSize) <= end {
                if !sent[block] {
                    sent[block] = true
                    count += 1
                }
                block += 1
            }
        }
    }

    fileprivate func read(_ position: Int, _ buffer: UnsafeMutableRawPointer, _ count: Int) throws -> Int { try lock.run { source }.read(position, buffer, count) }

    fileprivate func release() { lock.run { source.release() } }
}

/// A small web server that offers packages to a console. It supports ranges, because the console loads a package in parts and continues interrupted downloads.
final class PkgServer: Closeable, @unchecked Sendable {
    static let defaultPort = 19397
    private static let maxHeader = 16 << 10
    private static let blockSize = 512 << 10
    private static let idleTime = 60_000
    private static let endOfHeader: [UInt8] = [13, 10, 13, 10]

    let port: Int
    private let log: (String) -> Void
    private let lock = Lock()
    /// Nil after the end of the server.
    private var listener: TcpServer?
    private var files: [String: SharedPackage] = [:]
    private var manifests: [String: String] = [:]
    private var clients: [ObjectIdentifier: TcpSocket] = [:]

    private init(_ listener: TcpServer, _ log: @escaping (String) -> Void) {
        self.listener = listener
        self.log = log
        port = listener.port
    }

    /// Starts the server. The log gets one line per request, from worker threads. Port 0 takes any free port.
    static func start(port: Int = defaultPort, log: @escaping (String) -> Void = { _ in }) throws -> PkgServer {
        let listener: TcpServer
        do {
            listener = try TcpServer(port: port)
        } catch let error as PortInUseException {
            throw UserException(t("Port {0} is in use by another program. Choose another port.", port), cause: error)
        } catch let error as IOException {
            throw UserException(t("The web server could not start on port {0}. {1}", port, error.message), cause: error)
        }
        let server = PkgServer(listener, log)
        startThread("PKG server") { server.acceptAll() }
        return server
    }

    var packages: [SharedPackage] { lock.run { Array(files.values) } }

    /// Offers a package. A second try keeps the parts that the console has already, except when it had the whole package.
    /// - Parameter key: Tells files with the same name apart, for example the path. The address depends on it, so a paused download on the console never
    ///   continues with another file.
    @discardableResult
    func share(_ name: String, _ source: RandomSource, _ key: String, icon: [UInt8]? = nil) -> SharedPackage {
        let id = Self.idOf("\(key)|\(name)|\(source.size)")
        return lock.run {
            if let known = files[id] {
                if known.loaded < known.size {
                    known.restart(source)
                    return known
                }
                remove(known)
            }
            let item = SharedPackage(id, name, source, icon)
            files[id] = item
            return item
        }
    }

    func remove(_ item: SharedPackage) { lock.run { files.removeValue(forKey: item.id) }?.release() }

    /// The address of a package for a console that reaches this device under `host`.
    func addressOf(_ item: SharedPackage, _ host: String) -> String { "http://\(host):\(port)/pkg/\(item.id).pkg" }

    func iconOf(_ item: SharedPackage, _ host: String) -> String? { item.icon == nil ? nil : "http://\(host):\(port)/pkg/\(item.id).png" }

    /// Offers the description that the installer of GoldHEN loads first, and returns its address.
    func manifestOf(_ content: SendPackage, _ url: String, _ host: String) -> String {
        let id = Self.idOf("manifest|\(url)|\(content.size)")
        let text = "{\"originalFileSize\":\(content.size),\"packageDigest\":\"\(content.digest)\",\"numberOfSplitFiles\":1,"
            + "\"pieces\":[{\"url\":\(JsonText.quote(url)),\"fileOffset\":0,\"fileSize\":\(content.size),\"hashValue\":\"\(String(repeating: "0", count: 40))\"}]}"
        lock.run { manifests[id] = text }
        return "http://\(host):\(port)/pkg/\(id).json"
    }

    private static func idOf(_ text: String) -> String { sha256(text.utf8Bytes).toHex(0, 6).lowercased() }

    /// Ends all connections. The port is free afterwards.
    func close() {
        let (current, open, shared): (TcpServer?, [TcpSocket], [SharedPackage]) = lock.run {
            defer {
                listener = nil
                files = [:]
            }
            return (listener, Array(clients.values), Array(files.values))
        }
        current?.close()
        open.forEach { $0.close() }
        shared.forEach { $0.release() }
    }

    private var current: TcpServer? { lock.run { listener } }

    /// Opens the port again when the system has taken it away, which iOS does with apps in the background. The server also looks after it on its own when the app
    /// was stopped for a while, but the app can call this as soon as it is visible again. Connections that were lost meanwhile are opened again by the console.
    func restartIfNeeded() {
        if isReachable() { return }
        // The thread that waits for connections notices it and opens the port again.
        current?.close()
        let end = uptime + 3000
        while uptime < end && current != nil && !isReachable() { Thread.sleep(forTimeInterval: 0.05) }
    }

    /// A socket that the system has taken away gives no error, it only never gets a connection again. So the server tries to reach itself.
    private func isReachable() -> Bool {
        guard let socket = try? TcpSocket(for: SocketAddress(IPv4(0x7F00_0001), port: port)) else { return false }
        defer { socket.close() }
        return (try? socket.connect(timeout: 1000)) != nil
    }

    private func acceptAll() {
        var last = currentTime
        while let listener = current {
            do {
                if let client = try listener.accept(timeout: 1000) { serve(client) }
                // This round has taken too long, so iOS had stopped the app.
                if currentTime - last > 2500 && !isReachable() { throw SocketException("The port was taken away.") }
            } catch {
                listener.close()
                reopen()
            }
            last = currentTime
        }
    }

    /// Opens a new socket with the same port. When another program uses it at this moment, the next round tries it again.
    private func reopen() {
        Thread.sleep(forTimeInterval: 0.05)
        guard current != nil, let fresh = try? TcpServer(port: port) else { return }
        let isWanted = lock.run {
            if listener != nil { listener = fresh }
            return listener != nil
        }
        if !isWanted { fresh.close() }
    }

    private func serve(_ client: TcpSocket) {
        let id = ObjectIdentifier(client)
        let isOpen = lock.run {
            if listener != nil { clients[id] = client }
            return listener != nil
        }
        if !isOpen { return client.close() }
        startThread("PKG server") { [self] in
            // The console closes connections at any time.
            quietly { try answerAll(client) }
            client.close()
            lock.run { clients[id] = nil }
        }
    }

    /// Answers the requests of a connection until one of the sides closes it.
    private func answerAll(_ client: TcpSocket) throws {
        let address = client.remote?.host ?? ""
        var block: [UInt8] = []
        var buffer = bytes(Self.maxHeader)
        var filled = 0
        while true {
            client.timeout = Self.idleTime
            var end = buffer.indexOf(Self.endOfHeader, to: filled)
            while end < 0 {
                if filled == buffer.count { return try respond(client, 431, "", keepAlive: false, headOnly: false) }
                let read = try buffer.withUnsafeMutableBytes { try client.read($0.baseAddress! + filled, $0.count - filled) }
                if read < 0 { return }
                filled += read
                end = buffer.indexOf(Self.endOfHeader, to: filled)
            }
            let request = Request(buffer.part(0, end))
            buffer.put(0, buffer, from: end + 4, count: filled - end - 4)
            filled -= end + 4
            // A console that pauses a download may let the connection stand still as long as it wants.
            client.timeout = 0
            guard let request else { return try respond(client, 400, "", keepAlive: false, headOnly: false) }
            if try !answer(client, request, address, &block) { return }
        }
    }

    /// Returns false when the connection has to be closed.
    private func answer(_ client: TcpSocket, _ request: Request, _ address: String, _ block: inout [UInt8]) throws -> Bool {
        let isHead = request.method == "HEAD"
        let keep = request.keepAlive
        if !isHead && request.method != "GET" {
            try respond(client, 405, "", keepAlive: false, headOnly: false, moreHeaders: "Allow: GET, HEAD\r\n")
            return false
        }
        if request.path == "/" {
            try respond(client, 200, indexPage(), keepAlive: keep, headOnly: isHead)
            return keep
        }
        let name = request.path.removePrefix("/pkg/")
        let id = name == request.path ? "" : name.substringBeforeLast(".")
        let (file, manifest) = lock.run { (files[id], manifests[id]) }
        if let file, name.hasSuffix(".pkg") { return try send(client, request, file, address, isHead, &block) }
        if let icon = file?.icon, name.hasSuffix(".png") {
            try respond(client, 200, icon, "image/png", keepAlive: keep, headOnly: isHead)
        } else if let manifest, name.hasSuffix(".json") {
            log(t("{0}: description of the package", address))
            try respond(client, 200, manifest.utf8Bytes, "application/json", keepAlive: keep, headOnly: isHead)
        } else {
            log(t("{0}: {1} does not exist", address, request.path))
            try respond(client, 404, page("404", "<p>\(t("There is nothing here."))</p>"), keepAlive: keep, headOnly: isHead)
        }
        return keep
    }

    private func send(_ client: TcpSocket, _ request: Request, _ file: SharedPackage, _ address: String, _ isHead: Bool, _ block: inout [UInt8]) throws -> Bool {
        let keep = request.keepAlive
        let tag = "\"\(file.id)\""
        let isOther = request.ifRange != nil && request.ifRange != tag
        guard let range = isOther ? ByteRange(from: 0, to: file.size - 1, isPartial: false) : ByteRange.parse(request.range, file.size) else {
            log(t("{0}: {1}, the range {2} is not possible", address, file.name, request.range))
            try respond(client, 416, "", keepAlive: keep, headOnly: isHead, moreHeaders: "Content-Range: bytes */\(file.size)\r\n")
            return keep
        }
        let length = range.to - range.from + 1
        if range.isPartial {
            log(t("{0}: {1}, bytes {2} to {3}", address, file.name, range.from, range.to))
        } else {
            log(isHead ? t("{0}: {1}, header only", address, file.name) : "\(address): \(file.name)")
        }
        var header = range.isPartial ? "HTTP/1.1 206 Partial Content\r\n" : "HTTP/1.1 200 OK\r\n"
        header += "Content-Type: application/octet-stream\r\nContent-Length: \(length)\r\nAccept-Ranges: bytes\r\nETag: \(tag)\r\n"
        header += "Content-Disposition: attachment; filename*=UTF-8''\(ConsoleHttp.encode(file.name))\r\n"
        if range.isPartial { header += "Content-Range: bytes \(range.from)-\(range.to)/\(file.size)\r\n" }
        header += keep ? "Connection: keep-alive\r\n\r\n" : "Connection: close\r\n\r\n"
        try client.write(header.utf8Bytes)
        if isHead { return keep }

        if block.isEmpty { block = bytes(Self.blockSize) }
        var done = 0
        while done < length {
            let read: Int
            do {
                read = try block.withUnsafeMutableBytes { try file.read(range.from + done, $0.baseAddress!, min($0.count, length - done)) }
            } catch {
                // The offer of a cancelled package ends in the middle of a transfer.
                if lock.run({ files[file.id] === file }) { log("\(file.name): \(describe(error))") }
                return false
            }
            if read <= 0 { return false }
            try block.withUnsafeBytes { try client.write($0.baseAddress!, read) }
            file.markSent(range.from + done, read)
            done += read
        }
        return keep
    }

    private func respond(_ client: TcpSocket, _ status: Int, _ html: String, keepAlive: Bool, headOnly: Bool, moreHeaders: String = "") throws {
        try respond(client, status, html.utf8Bytes, "text/html; charset=utf-8", keepAlive: keepAlive, headOnly: headOnly, moreHeaders: moreHeaders)
    }

    private func respond(_ client: TcpSocket, _ status: Int, _ body: [UInt8], _ type: String, keepAlive: Bool, headOnly: Bool, moreHeaders: String = "") throws {
        let reason = switch status {
        case 200: "OK"
        case 400: "Bad Request"
        case 404: "Not Found"
        case 405: "Method Not Allowed"
        case 416: "Range Not Satisfiable"
        default: "Error"
        }
        let connection = keepAlive ? "keep-alive" : "close"
        let header = "HTTP/1.1 \(status) \(reason)\r\nContent-Type: \(type)\r\nContent-Length: \(body.count)\r\n\(moreHeaders)Connection: \(connection)\r\n\r\n"
        try client.write(header.utf8Bytes + (headOnly ? [] : body))
    }

    private func indexPage() -> String {
        let list = packages.map { "<li><a href=\"/pkg/\($0.id).pkg\">\(escape($0.name))</a> (\(ByteSize.format($0.size)))</li>" }.joined()
        let title = t("PKG web server")
        return page("PS Multi Tools", list.isEmpty ? "<p>\(title). \(t("No file is offered."))</p>" : "<p>\(title)</p><ul>\(list)</ul>")
    }

    private func page(_ title: String, _ body: String) -> String {
        "<!DOCTYPE html><html lang=\"\(Texts.current.code)\" dir=\"\(Texts.current.isRightToLeft ? "rtl" : "ltr")\"><head><meta charset=\"utf-8\">"
            + "<meta name=\"viewport\" content=\"width=device-width\"><title>\(title)</title></head>"
            + "<body style=\"font-family:sans-serif\"><h1>\(title)</h1>\(body)</body></html>"
    }

    private func escape(_ text: String) -> String {
        [("&", "&amp;"), ("<", "&lt;"), (">", "&gt;"), ("\"", "&quot;")].reduce(text) { $0.replacingOccurrences(of: $1.0, with: $1.1) }
    }

    /// One range: "bytes=0-99", "bytes=100-" or "bytes=-500". Several ranges, other units and everything that is no range are ignored, as HTTP wants it.
    private struct ByteRange {
        let from: Int
        let to: Int
        let isPartial: Bool

        /// Nil when the file does not have the range.
        static func parse(_ text: String?, _ size: Int) -> ByteRange? {
            let all = ByteRange(from: 0, to: size - 1, isPartial: false)
            guard let text, text.hasPrefixIgnoreCase("bytes=") else { return all }
            let parts = text.dropFirst(6).split(separator: "-", maxSplits: 1, omittingEmptySubsequences: false).map { String($0).trim() }
            if parts.count != 2 { return all }
            if parts[0].isEmpty {
                guard let count = number(parts[1]) else { return all }
                return count == 0 || size == 0 ? nil : ByteRange(from: max(0, size - count), to: size - 1, isPartial: true)
            }
            guard let from = number(parts[0]), let last = parts[1].isEmpty ? .max : number(parts[1]) else { return all }
            let to = min(last, size - 1)
            return from > to ? nil : ByteRange(from: from, to: to, isPartial: true)
        }

        /// Nil when the text has other signs than digits. A number that is too large stands behind the end of every file.
        private static func number(_ text: String) -> Int? { !text.isEmpty && text.allSatisfy(\.isAsciiDigit) ? Int(text) ?? .max : nil }
    }

    private struct Request {
        let method: String
        let path: String
        let range: String?
        let ifRange: String?
        let keepAlive: Bool

        /// Nil when the head of the request makes no sense.
        init?(_ head: [UInt8]) {
            // Swift counts "\r\n" as one character, so the lines are cut before they become text.
            let lines = head.split(separator: 10, omittingEmptySubsequences: false).map { Array($0.last == 13 ? $0.dropLast() : $0).text(encoding: .isoLatin1) }
            let first = lines[0].split(separator: " ", omittingEmptySubsequences: false).map(String.init)
            if first.count != 3 || !first[2].hasPrefix("HTTP/1.") || first[1].isEmpty { return nil }
            var headers: [String: String] = [:]
            for line in lines.dropFirst() where !line.hasPrefix(":") && line.contains(":") {
                headers[line.substringBefore(":").trim().lowercased()] = line.substringAfter(":").trim()
            }
            guard let path = Self.pathOf(first[1]) else { return nil }
            method = first[0]
            self.path = path
            range = headers["range"]
            ifRange = headers["if-range"]
            let connection = headers["connection"] ?? ""
            keepAlive = first[2] == "HTTP/1.1" ? !connection.containsIgnoreCase("close") : connection.containsIgnoreCase("keep-alive")
        }

        /// A proxy sends the complete address instead of the path. The console may add a query.
        private static func pathOf(_ target: String) -> String? {
            let place = target.hasPrefix("/") ? target : target.contains("://") ? "/" + target.substringAfter("://").substringAfter("/", "") : target
            let signs = Array(place.substringBefore("?").substringBefore("#").latin1)
            var path = [UInt8]()
            var i = 0
            while i < signs.count {
                if signs[i] == 37 {
                    guard i + 2 < signs.count, let high = hexDigit(signs[i + 1]), let low = hexDigit(signs[i + 2]) else { return nil }
                    path.append(UInt8(high * 16 + low))
                    i += 3
                } else {
                    path.append(signs[i])
                    i += 1
                }
            }
            return path.text()
        }
    }
}
