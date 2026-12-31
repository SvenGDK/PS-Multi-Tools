import Foundation

/// The content of an answer on its way from the system to the reader.
private final class WebLoad: Closeable, @unchecked Sendable {
    /// The transfer stops when so much content waits in the memory.
    private static let most = 4 << 20

    private let task: URLSessionDataTask
    private let answerTime: Int
    private let condition = NSCondition()
    private var response: URLResponse?
    private var error: Error?
    private var isDone = false
    private var isClosed = false
    /// The pieces from `next` on wait. `offset` bytes of the first one are read already.
    private var pieces: [Data] = []
    private var next = 0
    private var offset = 0
    private var amount = 0

    /// - Parameter answerTime: Longest pause between two pieces of the content in milliseconds, 0 = no end.
    init(_ task: URLSessionDataTask, _ answerTime: Int) {
        self.task = task
        self.answerTime = answerTime
    }

    private func change(_ block: () -> Void) {
        condition.lock()
        block()
        condition.broadcast()
        condition.unlock()
    }

    func begin(_ response: URLResponse) { change { self.response = response } }

    /// Takes a piece of the content. The system reads on as soon as this call returns, so waiting here holds the server back. Suspending the task does not do that.
    func add(_ data: Data) {
        condition.lock()
        defer { condition.unlock() }
        if isClosed || data.isEmpty { return }
        pieces.append(data)
        amount += data.count
        condition.broadcast()
        while amount >= Self.most && !isClosed { condition.wait() }
    }

    func end(_ error: Error?) {
        change {
            self.error = error
            isDone = true
        }
    }

    /// Waits until the block is true. Has to be called with the lock.
    private func wait(_ limit: Int, until isReady: () -> Bool) throws {
        let end = limit > 0 ? uptime + limit : Int.max
        while true {
            if isClosed { throw SocketException("The connection is closed.") }
            if isReady() { return }
            let left = end - uptime
            if left <= 0 { break }
            condition.wait(until: Date(timeIntervalSinceNow: Double(min(left, 60_000)) / 1000))
        }
        stop()
        throw SocketTimeoutException("No answer after \(limit) ms")
    }

    /// Waits for the head of the answer.
    func head(_ limit: Int) throws -> HTTPURLResponse {
        condition.lock()
        defer { condition.unlock() }
        try wait(limit) { response != nil || isDone }
        if let response = response as? HTTPURLResponse, !Self.isMadeUp(response) { return response }
        throw error.map(webError) ?? IOException("Not an HTTP answer.")
    }

    /// Other services do not begin their answers with a status. The system then takes everything for a page and makes up two headers, the date in a form of its own.
    private static func isMadeUp(_ response: HTTPURLResponse) -> Bool {
        response.allHeaderFields.count == 2 && response.value(forHTTPHeaderField: "Max-Age") == "0" && response.value(forHTTPHeaderField: "Date")?.hasSuffix("GMT") == false
    }

    func read(_ buffer: UnsafeMutableRawPointer, _ count: Int) throws -> Int {
        if count == 0 { return 0 }
        condition.lock()
        defer { condition.unlock() }
        try wait(answerTime) { amount > 0 || isDone }
        if amount == 0 {
            if let error { throw webError(error) }
            return -1
        }
        let isFull = amount >= Self.most
        var filled = 0
        while filled < count && next < pieces.count {
            let piece = pieces[next]
            let part = min(count - filled, piece.count - offset)
            let start = piece.startIndex + offset
            piece.copyBytes(to: UnsafeMutableRawBufferPointer(start: buffer + filled, count: part), from: start..<start + part)
            filled += part
            offset += part
            if offset < piece.count { break }
            pieces[next] = Data()
            next += 1
            offset = 0
        }
        if next == pieces.count {
            pieces.removeAll(keepingCapacity: true)
            next = 0
        }
        amount -= filled
        if isFull && amount < Self.most { condition.broadcast() }
        return filled
    }

    func close() {
        condition.lock()
        stop()
        condition.unlock()
    }

    /// Ends the transfer and every wait. Has to be called with the lock.
    private func stop() {
        isClosed = true
        pieces = []
        task.cancel()
        condition.broadcast()
    }
}

/// The content for the reader. When nobody holds it any more, the transfer ends.
private final class WebInput: ByteInput {
    private let load: WebLoad

    init(_ load: WebLoad) { self.load = load }

    deinit { load.close() }

    override func read(_ buffer: UnsafeMutableRawPointer, _ count: Int) throws -> Int { try load.read(buffer, count) }

    override func close() { load.close() }
}

/// Runs the calls of a session. A usual queue shares its threads with the ones of all other sessions, and answers that wait for their readers would use them up.
private final class WebQueue: OperationQueue, @unchecked Sendable {
    /// Held here, because the property of the system does not keep it alive.
    private let queue = DispatchQueue(label: "Web", qos: .userInitiated)

    override init() {
        super.init()
        maxConcurrentOperationCount = 1
        underlyingQueue = queue
    }
}

/// A session of the system with its connections. It serves one request at a time, because an answer that waits for its reader holds back the whole session.
private final class WebLine: NSObject, URLSessionDataDelegate, @unchecked Sendable {
    /// The server of the last request with its port. A connection to it can still be open.
    private(set) var server = ""
    private let isAccepted: WebClient.Check?
    private let onFree: (WebLine) -> Void
    private let load = Atomic<WebLoad?>(nil)
    private var session: URLSession!

    /// - Parameter onFree: Called when a request has ended, before its reader learns about it. So the next request can use the same connection.
    init(_ isAccepted: WebClient.Check?, onFree: @escaping (WebLine) -> Void) {
        self.isAccepted = isAccepted
        self.onFree = onFree
        super.init()
        let settings = URLSessionConfiguration.ephemeral
        settings.httpCookieStorage = nil
        settings.httpShouldSetCookies = false
        settings.urlCache = nil
        settings.urlCredentialStorage = nil
        session = URLSession(configuration: settings, delegate: self, delegateQueue: WebQueue())
    }

    func start(_ request: URLRequest, _ server: String, _ answerTime: Int) -> WebLoad {
        self.server = server
        let task = session.dataTask(with: request)
        let load = WebLoad(task, answerTime)
        self.load.value = load
        task.resume()
        return load
    }

    /// Closes the connections. The session cannot be used afterwards.
    func end() { session.finishTasksAndInvalidate() }

    func urlSession(
        _ session: URLSession, dataTask: URLSessionDataTask, didReceive response: URLResponse, completionHandler: @escaping (URLSession.ResponseDisposition) -> Void
    ) {
        load.value?.begin(response)
        completionHandler(.allow)
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) { load.value?.add(data) }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        let ended = load.value
        load.value = nil
        onFree(self)
        ended?.end(error)
    }

    /// ``Web`` follows redirections itself.
    func urlSession(
        _ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest,
        completionHandler: @escaping (URLRequest?) -> Void
    ) {
        completionHandler(nil)
    }

    func urlSession(
        _ session: URLSession, task: URLSessionTask, didReceive challenge: URLAuthenticationChallenge,
        completionHandler: @escaping (URLSession.AuthChallengeDisposition, URLCredential?) -> Void
    ) {
        let place = challenge.protectionSpace
        if place.authenticationMethod == NSURLAuthenticationMethodServerTrust, let trust = place.serverTrust, isAccepted?(place.host, trust) == true {
            completionHandler(.useCredential, URLCredential(trust: trust))
        } else {
            completionHandler(.performDefaultHandling, nil)
        }
    }
}

/// Sends requests that check the servers in the same way. There are no cookies, no cache and no saved passwords.
final class WebClient: @unchecked Sendable {
    /// Gets the name of a server and its certificates. True lets the connection through, false leaves the decision to the system.
    typealias Check = (_ host: String, _ trust: SecTrust) -> Bool

    /// Only accepts servers that the system trusts.
    static let usual = WebClient()

    /// So many sessions wait for the next request at most.
    private static let mostFree = 8

    /// The system has an own limit for pauses. It would also end a transfer whose reader takes a break, so only the limits of ``Web/open`` count.
    fileprivate static let systemTime: TimeInterval = 7 * 24 * 3600

    private let isAccepted: Check?
    private let free = Atomic<[WebLine]>([])

    init(isAccepted: Check? = nil) { self.isAccepted = isAccepted }

    deinit { for line in free.value { line.end() } }

    /// A free session, if possible one that has talked to this server before.
    private func line(_ server: String) -> WebLine {
        let known = free.run { lines -> WebLine? in
            guard let place = lines.lastIndex(where: { $0.server == server }) ?? lines.indices.last else { return nil }
            return lines.remove(at: place)
        }
        return known ?? WebLine(isAccepted) { [weak self] line in
            if let self { self.keep(line) } else { line.end() }
        }
    }

    private func keep(_ line: WebLine) {
        let oldest = free.run { lines -> WebLine? in
            lines.append(line)
            return lines.count > Self.mostFree ? lines.removeFirst() : nil
        }
        oldest?.end()
    }

    /// Sends a request and waits for the head of the answer. Cancelling the job ends the wait.
    fileprivate func send(_ request: URLRequest, _ url: String, headTime: Int, answerTime: Int, _ operation: Operation?) throws -> WebAnswer {
        let server = request.url.map { "\($0.scheme ?? "") \($0.host ?? "") \($0.port ?? 0)" } ?? ""
        let load = line(server).start(request, server, answerTime)
        do {
            return WebAnswer(url, try operation?.watch(load) { try $0.head(headTime) } ?? load.head(headTime), WebInput(load))
        } catch {
            load.close()
            throw error
        }
    }
}

/// An open answer of a web server. ``Operation/guarded(_:_:)`` ends a read that waits when the job is cancelled.
final class WebAnswer: Closeable {
    let url: String
    let status: Int
    /// Size of the content, -1 when the server does not tell it.
    let length: Int
    private let response: HTTPURLResponse
    private let content: ByteInput

    fileprivate init(_ url: String, _ response: HTTPURLResponse, _ content: ByteInput) {
        self.url = url
        self.response = response
        self.content = content
        status = response.statusCode
        // The size of a packed answer is not the one of its content, which arrives unpacked.
        let isPacked = response.value(forHTTPHeaderField: "Content-Encoding").map { !$0.trim().isEmpty && !$0.trim().equalsIgnoreCase("identity") } ?? false
        length = isPacked ? -1 : response.value(forHTTPHeaderField: "Content-Length").flatMap(HttpHead.sizeOf) ?? -1
    }

    func header(_ name: String) -> String? {
        guard let value = response.value(forHTTPHeaderField: name) else { return nil }
        // The system can take the bytes of UTF-8 for Western letters.
        return value.unicodeScalars.allSatisfy { $0.value < 256 } ? ConsoleText.decode(value.latin1) : value
    }

    /// The content, also the one of an answer with an error code.
    func stream() -> ByteInput { content }

    func close() { content.close() }
}

/// Requests to servers in the internet. Certificates are always checked.
enum Web {
    private static let agent = Atomic("PSMultiTools")

    /// The app adds its version.
    static var userAgent: String {
        get { agent.value }
        set { agent.value = newValue }
    }

    private static let mostRedirects = 10

    /// Opens an address and follows redirections, also from http to https. An address with https never leads to one without. Cancelling the job ends the wait for the
    /// answer. The system only passes on the head together with the first part of the content when the server sends no type or the one of plain text.
    /// - Parameters:
    ///   - connectTime: Time in milliseconds for the connection. The head of the answer has to arrive within this time and `answerTime` together.
    ///   - answerTime: Longest wait of the reader for the next piece of the answer in milliseconds.
    ///   - prepare: Changes the request before it is sent, for example its headers. It is called again for every redirection.
    static func open(
        _ url: String, operation: Operation? = nil, method: String = "GET", connectTime: Int = 15_000, answerTime: Int = 25_000, client: WebClient = .usual,
        prepare: (inout URLRequest) throws -> Void = { _ in }
    ) throws -> WebAnswer {
        guard var address = WebAddress.clean(url) else { throw UserException(t("The address has to start with http:// or https://.")) }
        for _ in 0..<mostRedirects {
            try operation?.throwIfCancelled()
            var request = URLRequest(url: URL(string: address)!, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: WebClient.systemTime)
            request.httpMethod = method
            request.httpShouldHandleCookies = false
            request.setValue(userAgent, forHTTPHeaderField: "User-Agent")
            try prepare(&request)
            // The numbers of a range belong to the bytes of the file, not to a packed form of it.
            if request.value(forHTTPHeaderField: "Range") != nil { request.setValue("identity", forHTTPHeaderField: "Accept-Encoding") }
            let answer = try client.send(request, address, headTime: connectTime + answerTime, answerTime: answerTime, operation)
            guard [301, 302, 303, 307, 308].contains(answer.status), let target = answer.header("Location") else { return answer }
            answer.close()
            // Most targets are complete addresses, the others begin at the current one.
            let place = WebAddress.clean(target) ?? URL(string: WebAddress.encode(target), relativeTo: request.url).flatMap { WebAddress.clean($0.absoluteString) }
            guard let next = place else { throw IOException("The server leads to an address that is not valid.") }
            if address.hasPrefix("https:") && !next.hasPrefix("https:") { throw IOException("The server leads to an address without encryption.") }
            address = next
        }
        throw IOException("Too many redirections.")
    }

    /// Text of a page, or nil when it does not exist.
    static func text(_ url: String, operation: Operation? = nil, maxSize: Int = 32 << 20) throws -> String? {
        try bytes(url, operation: operation, maxSize: maxSize).map { String(decoding: $0, as: UTF8.self) }
    }

    /// A small file such as a cover, or nil when it does not exist.
    static func bytes(_ url: String, operation: Operation? = nil, maxSize: Int = 32 << 20) throws -> [UInt8]? {
        let answer = try open(url, operation: operation)
        defer { answer.close() }
        if answer.status == 404 { return nil }
        if !(200...299).contains(answer.status) { throw HttpStatusException(answer.status) }
        func read(_ answer: WebAnswer) throws -> [UInt8] {
            let stream = answer.stream()
            var data: [UInt8] = []
            data.reserveCapacity(max(0, min(answer.length, maxSize)))
            var buffer = [UInt8](repeating: 0, count: 1 << 16)
            while true {
                let read = try stream.read(&buffer)
                if read < 0 { return data }
                data.append(contentsOf: buffer[0..<read])
                if data.count > maxSize { throw UserException(t("The file at {0} is too large.", url)) }
            }
        }
        return try operation?.watch(answer, read) ?? read(answer)
    }

    static func json(_ url: String, operation: Operation? = nil) throws -> Json {
        guard let text = try text(url, operation: operation) else { throw UserException(t("Nothing found at {0}.", url)) }
        do {
            var parser = JsonParser(text, isStrict: true, allowsExtras: false)
            return try parser.read()
        } catch {
            throw IOException("The answer of the server is damaged.", cause: error)
        }
    }

    /// True for a complete address with http or https. Requests of this class also take addresses with blanks, everything else needs ``WebAddress/clean(_:)``.
    static func isAddress(_ text: String) -> Bool { WebAddress.clean(text) != nil }
}
