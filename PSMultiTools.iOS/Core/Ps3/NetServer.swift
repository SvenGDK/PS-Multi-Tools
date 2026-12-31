import Foundation

/// What the server shares and with whom.
struct NetServerOptions {
    let share: NetServerShare
    /// TCP port. webMAN MOD uses 38008 if nothing else is set.
    var port = NetIsoClient.defaultPort
    /// Address of the only console that may connect, or nil for all devices of the own network.
    var allowedHost: String?
    /// Lets the console create, change and delete files in the shared folders.
    var allowsWriting = false
}

/// Gives webMAN MOD on a PS3 access to folders of this device, with the protocol of ps3netsrv: disc images of all consoles, also split and encrypted ones,
/// and game folders that the console sees as a disc image.
final class NetServer: Closeable, @unchecked Sendable {
    private static let mostConnections = 16
    private static let mostPerAddress = 4

    let options: NetServerOptions
    /// The port that is really used.
    let port: Int
    /// Addresses of the consoles that are connected.
    let clients = StateValue<[String]>([])

    private let allowed: SocketAddress?
    private let log: (String) -> Void
    private let files: NetServerFiles
    private let sent = Atomic(0)
    private let lock = Lock()
    private var listener: TcpServer?
    private var connections: [NetServerConnection] = []
    private var isClosed = false
    /// Keeps the order when several connections change the list of the consoles.
    private let showing = Lock()
    private let closed = CountDown()
    private let accepted = CountDown()

    private init(_ options: NetServerOptions, _ allowed: SocketAddress?, _ listener: TcpServer, _ log: @escaping (String) -> Void) {
        self.options = options
        self.allowed = allowed
        self.listener = listener
        self.log = log
        port = listener.port
        files = NetServerFiles(share: options.share)
    }

    /// Stops when the options make no sense.
    static func check(_ options: NetServerOptions) throws {
        if options.share.folder == nil && options.share.lists.isEmpty { throw UserException(t("The folder lists are empty. Add folders to them first.")) }
        if options.port != 0 && !(1024...65535).contains(options.port) { throw UserException(t("Enter a port from 1024 to 65535.")) }
    }

    /// Starts the server. It runs until it is closed.
    /// - Parameter log: Gets a line for each console and each file that it opens, from worker threads.
    static func start(_ options: NetServerOptions, log: @escaping (String) -> Void = { _ in }) throws -> NetServer {
        try check(options)
        let allowed = try options.allowedHost.map { try Connections.resolve($0) }
        do {
            let server = NetServer(options, allowed, try TcpServer(port: options.port), log)
            startThread("Net server") { server.accept() }
            return server
        } catch let error as PortInUseException {
            throw UserException(t("Port {0} is in use by another program. Choose another port.", options.port), cause: error)
        } catch let error as IOException {
            throw UserException(Texts.sentences(t("The server could not start on port {0}.", options.port), error.message), cause: error)
        }
    }

    /// Runs the server as a job, until the operation is cancelled. `onStart` gets the server when consoles can connect.
    static func run(_ options: NetServerOptions, _ operation: Operation, onStart: (NetServer) -> Void = { _ in }) throws {
        try operation.begin(t("Sharing {0}", options.share.location))
        try operation.guarded(start(options, log: operation.log)) { server in
            onStart(server)
            server.waitForEnd()
        }
        try operation.throwIfCancelled()
    }

    /// Bytes that all consoles have read since the start.
    var bytesSent: Int { sent.value }

    /// Ends all connections. A file that a console is reading stops at once.
    func close() {
        let open: (listener: TcpServer?, connections: [NetServerConnection])? = lock.run {
            if isClosed { return nil }
            isClosed = true
            defer { listener = nil }
            return (listener, connections)
        }
        guard let open else { return }
        files.close()
        open.listener?.close()
        open.connections.forEach { $0.close() }
        closed.countDown()
    }

    /// Waits until the server is closed and all its files are.
    func waitForEnd() {
        closed.wait()
        let end = uptime + 3000
        _ = accepted.wait(milliseconds: end - uptime)
        lock.run { connections }.forEach { $0.waitForEnd(end) }
    }

    /// Makes the server reachable again after iOS has suspended the app. The system takes the sockets of a suspended app away without a sign: the old one never gets a
    /// connection again, but also reports no error. The app calls this when it comes back to the screen.
    func restartIfNeeded() {
        let lost: (listener: TcpServer?, connections: [NetServerConnection])? = lock.run {
            // Only one socket can listen on a port. When a second one gets it, the first one is gone, and all connections with it.
            guard !isClosed, let fresh = try? TcpServer(port: port) else { return nil }
            defer { listener = fresh }
            return (listener, connections)
        }
        lost?.listener?.close()
        lost?.connections.forEach { $0.close() }
    }

    private func accept() {
        acceptAll()
        accepted.countDown()
    }

    /// The port only becomes free when nothing holds the listener any more, so it must not outlive this function.
    private func acceptAll() {
        while let listener = lock.run({ listener }) {
            do {
                serve(try listener.accept())
            } catch {
                // Without a new listener, the system has no free file at the moment. Clients that end give some back.
                if !listener.isClosed { Thread.sleep(forTimeInterval: 0.2) }
            }
        }
    }

    private func serve(_ socket: TcpSocket) {
        let address = socket.remote?.host ?? ""
        if !mayConnect(socket) {
            socket.close()
            log(t("{0} tried to connect, but has no permission.", address))
            return
        }
        socket.setKeepAlive()
        let connection = NetServerConnection(socket, address, files, options.allowsWriting, log, sent) { [weak self] in self?.remove($0) }
        let (isNew, replaced): (Bool, NetServerConnection?) = lock.run {
            // A console that was turned off without a farewell leaves connections behind, so the oldest ones make room.
            let own = connections.filter { $0.address == address }
            let crowd = own.count >= Self.mostPerAddress ? own : connections.count >= Self.mostConnections ? connections : []
            connections.append(connection)
            return (own.isEmpty, crowd.min { $0.lastUse < $1.lastUse })
        }
        show()
        replaced?.close()
        if isNew { log(t("{0} has connected.", address)) }
        connection.start()
        if lock.run({ isClosed }) { connection.close() }
    }

    private func remove(_ connection: NetServerConnection) {
        let isLast = lock.run {
            connections.removeAll { $0 === connection }
            return !isClosed && !connections.contains { $0.address == connection.address }
        }
        show()
        if isLast { log(t("{0} has disconnected.", connection.address)) }
    }

    private func show() {
        showing.run {
            let addresses = lock.run { connections.map(\.address).distinct() }
            if clients.value != addresses { clients.value = addresses }
        }
    }

    /// Only devices of the own network may connect. Phones can also have an address that the whole mobile network can reach.
    private func mayConnect(_ socket: TcpSocket) -> Bool {
        guard let other = socket.remote?.ipv4 else { return false }
        if let allowed { return other == allowed.ipv4 }
        if other.isLoopback { return true }
        guard let own = socket.local?.ipv4, let network = Connections.localNetworks().first(where: { $0.address == own }) else { return false }
        return other.isPrivate || other.isLinkLocal || network.contains(other)
    }

    /// The addresses of this device that a console can reach: those in its own network, otherwise all of them. `console` is "" when its address is not known.
    static func addressesFor(_ console: String) -> [String] { choose(Connections.localNetworks(), console) }

    static func choose(_ networks: [LocalNetwork], _ console: String) -> [String] {
        let address = IPv4(console.trim())
        let near = networks.filter { network in address.map { network.contains($0) } ?? false }
        return (near.isEmpty ? networks : near).map(\.address.description).distinct()
    }

    /// The path of a shared file for webMAN MOD, for example "/net0/PS3ISO/Game.iso", escaped for web addresses. Nil when the console is not set up for this server.
    /// - Parameter path: Path on the server, see ``NetServerShare/pathOf(_:)``.
    static func findOnConsole(_ client: WebManClient, _ port: Int, _ path: String, _ operation: Operation) throws -> String? {
        let own = Connections.localNetworks().map(\.address.description) + ["127.0.0.1", "localhost"]
        guard let server = try client.listServers(operation).first(where: { $0.port == port && own.contains($0.host) }) else { return nil }
        return "/\(server.name)\(WebManPath.escape(path))"
    }
}

/// What the page of the server shows.
struct NetServerState {
    let title: String
    let text: String
    /// What has to be entered in the setup of webMAN MOD, "" while the server is stopped.
    let address: String

    /// - Parameters:
    ///   - server: The running server, nil when it is stopped.
    ///   - problem: Why the server has ended, nil when the user has stopped it.
    ///   - console: Address of the PS3, "" when it is not known.
    static func of(_ server: NetServer?, problem: String? = nil, console: String = "") -> NetServerState {
        guard let server else { return NetServerState(title: t("Nothing is shared"), text: problem ?? t("Start sharing to play backups from this device."), address: "") }
        let clients = server.clients.value
        let connected = clients.isEmpty ? t("No console is connected at the moment.") : t("Connected: {0}", Texts.listOf(clients))
        let share = server.options.share
        let place = share.folder == nil ? t("The folders of the lists on port {0}.", server.port) : t("{0} on port {1}.", share.location, server.port)
        let addresses = NetServer.addressesFor(console).map { "\($0):\(server.port)" }
        return NetServerState(title: t("The PS3 can use the shared folders"), text: Texts.sentences(place, connected), address: Texts.anyOf(addresses))
    }
}
