import Foundation

/// A console in the home network.
struct FoundConsole: Hashable {
    let address: String
    /// Nil when the services do not tell which console it is.
    var console: ConsoleId?
    var name = ""
    /// Version of the system software such as "9.60", "" when it is not known.
    var version = ""
    var isStandby = false
    /// Names of the services that answer.
    var services: [String] = []
}

/// Looks for consoles in three ways at the same time: it asks for them with the discovery message that the remote play apps use, it listens for the pkg-sender
/// receiver, which announces itself, and it tries the ports of the usual services on all devices of the network.
final class ConsoleFinder: @unchecked Sendable {
    /// Finds out which installer answers at a port: the console that it runs on, and its name. Nil for everything else.
    typealias InstallerCheck = (_ host: String, _ port: Int, _ operation: Operation) throws -> (console: ConsoleId, label: String)?

    /// Only tests change these numbers.
    struct Ports {
        /// The version of the discovery message for each port.
        var discovery = [987: "00020020", 9302: "00030010"]
        var beacon = 12801
        var webMan = 80
        var ftp = [2121, 1337]
        var log = [3232, 9081]
        var installer = [12800, 12801]
        var timeout = 1500
    }

    private let networks: [LocalNetwork]
    private let ports: Ports
    private let installerAt: InstallerCheck
    private let found = Atomic<[String: FoundConsole]>([:])

    init(networks: [LocalNetwork] = Connections.localNetworks(), ports: Ports = Ports(), installerAt: @escaping InstallerCheck) {
        self.networks = networks
        self.ports = ports
        self.installerAt = installerAt
    }

    /// Searches for a few seconds.
    /// - Parameter onChange: Gets the consoles found so far, from worker threads.
    func find(_ operation: Operation, onChange: @escaping ([FoundConsole]) -> Void = { _ in }) throws -> [FoundConsole] {
        try Connections.requirePermission.value?()
        let usable = networks.filter { !$0.address.isLinkLocal && (8...30).contains($0.prefix) }
        if usable.isEmpty { return [] }
        try operation.begin(t("Looking for consoles"))
        let isDone = Atomic(false)
        defer { isDone.value = true }
        let add: (FoundConsole) -> Void = { [self] item in
            found.run { found in found[item.address] = found[item.address].map { Self.join($0, item) } ?? item }
            onChange(list())
        }
        let questions = DispatchGroup()
        for network in usable {
            questions.enter()
            startThread("Console finder") { [self] in
                quietly { try ask([network.broadcast] + network.hosts(), { isDone.value || operation.isCancelled }, add) }
                questions.leave()
            }
        }
        startThread("Console finder") { [self] in quietly { try listen({ isDone.value || operation.isCancelled }, add) } }

        let checks = OperationQueue()
        checks.maxConcurrentOperationCount = 8
        let identified = DispatchGroup()
        let hosts = usable.flatMap { $0.hosts() }.distinct()
        var open: [IPv4: [Int]] = [:]
        var done = 0
        let services = ([ports.webMan] + ports.ftp + ports.log + ports.installer).distinct()
        try PortSweep.run(hosts, services, ports.timeout, operation, { open[$0, default: []].append($1) }) { address in
            done += 1
            try operation.report(done, hosts.count)
            guard let list = open.removeValue(forKey: address) else { return }
            identified.enter()
            checks.addOperation { [self] in
                quietly { if let console = try identify(address.description, list, operation) { add(console) } }
                identified.leave()
            }
        }
        isDone.value = true
        while identified.wait(timeout: .now() + 0.1) == .timedOut || questions.wait(timeout: .now() + 0.1) == .timedOut { try operation.throwIfCancelled() }
        return list()
    }

    private func list() -> [FoundConsole] {
        let places = ConsoleId.allCases
        return found.value.values.sorted { a, b in
            let first = a.console.flatMap(places.firstIndex) ?? places.count
            let second = b.console.flatMap(places.firstIndex) ?? places.count
            return first == second ? (IPv4(a.address)?.value ?? 0) < (IPv4(b.address)?.value ?? 0) : first < second
        }
    }

    /// The answer to the discovery message knows most, so its values win.
    private static func join(_ a: FoundConsole, _ b: FoundConsole) -> FoundConsole {
        FoundConsole(
            address: a.address, console: a.name.isEmpty && !b.name.isEmpty ? b.console ?? a.console : a.console ?? b.console, name: a.name.nilIfEmpty ?? b.name,
            version: a.version.nilIfEmpty ?? b.version, isStandby: a.isStandby || b.isStandby, services: (a.services + b.services).distinct()
        )
    }

    /// Sends the discovery message three times and collects the answers. iOS only lets apps with a special permission of Apple send to a whole network,
    /// so every device gets its own message.
    func ask(_ targets: [IPv4], _ isDone: () -> Bool, _ add: (FoundConsole) -> Void) throws {
        let socket = try UdpSocket(canBroadcast: true)
        defer { socket.close() }
        let messages = ports.discovery.map { (port: $0.key, data: "SRCH * HTTP/1.1\ndevice-discovery-protocol-version:\($0.value)\n".utf8Bytes) }
        let start = uptime
        var sent = 0
        while true {
            let time = uptime - start
            if time > 4000 || (isDone() && time > 1500) { return }
            if sent < 3 && time >= sent * 700 {
                sent += 1
                for (i, target) in targets.enumerated() {
                    for (port, data) in messages { quietly { try socket.send(data, to: SocketAddress(target, port: port)) } }
                    // The queue of the network card is short.
                    if i % 32 == 31 { Thread.sleep(forTimeInterval: 0.002) }
                }
            }
            if let (data, sender) = try socket.receive(timeout: 100, maxSize: 2048), let console = Self.read(data.text(), sender.host) { add(console) }
        }
    }

    /// The receiver of pkg-sender announces itself every three seconds.
    func listen(_ isDone: () -> Bool, _ add: (FoundConsole) -> Void) throws {
        let socket = try UdpSocket(port: ports.beacon)
        defer { socket.close() }
        while !isDone() {
            guard let (data, sender) = try socket.receive(timeout: 200, maxSize: 256) else { continue }
            if data.hasAt(0, "PKGSENDER ") { add(FoundConsole(address: sender.host, console: .ps5, services: ["pkg-sender"])) }
        }
    }

    /// Finds out what is behind open ports. Nil when it is no console.
    private func identify(_ host: String, _ open: [Int], _ operation: Operation) throws -> FoundConsole? {
        var console: ConsoleId?
        var services: [String] = []
        if open.contains(ports.webMan) {
            var page = ""
            do {
                page = try ConsoleHttp.send(host, ports.webMan, "GET", "/", operation, connectTime: 2500, answerTime: 5000, maxSize: 1 << 16).text
            } catch is IOException {
                try operation.throwIfCancelled()
            }
            if page.containsIgnoreCase("webMAN") || page.containsIgnoreCase("wMAN MOD") {
                console = .ps3
                services.append("webMAN MOD")
            }
        }
        for port in ports.installer where open.contains(port) {
            guard let installer = try installerAt(host, port, operation) else { continue }
            console = installer.console
            services.append(installer.label)
        }
        if let port = ports.ftp.first(where: open.contains) {
            do {
                let ftp = try ConsoleFtp.connect(FtpAddress(host: host, port: port), operation)
                defer { ftp.close() }
                services.append(t("FTP server"))
                if console == nil { console = try systemOf(ftp, operation) }
            } catch {
                // Another service uses the port.
                try operation.throwIfCancelled()
            }
        }
        if ports.log.contains(where: open.contains) && (console != nil || !services.isEmpty) { services.append(t("Kernel log")) }
        return services.isEmpty ? nil : FoundConsole(address: host, console: console, services: services)
    }

    /// The system apps of the PS4 have IDs such as NPXS20103, the ones of the PS5 such as NPXS40002.
    private func systemOf(_ ftp: ConsoleFtp, _ operation: Operation) throws -> ConsoleId? {
        for folder in ["/system_ex/app", "/system/vsh/app"] {
            guard let names = try? ftp.list(folder, operation).map(\.name) else {
                try operation.throwIfCancelled()
                continue
            }
            if names.contains(where: { $0.hasPrefix("NPXS4") }) { return .ps5 }
            if names.contains(where: { $0.hasPrefix("NPXS2") }) { return .ps4 }
        }
        return nil
    }

    /// Reads the answer to the discovery message. Nil for other messages.
    static func read(_ text: String, _ address: String) -> FoundConsole? {
        let lines = text.components(separatedBy: "\n").map { $0.trimmingCharacters(in: CharacterSet(charactersIn: "\r \0")) }
        let first = lines[0].components(separatedBy: " ")
        if !first[0].hasPrefix("HTTP/") { return nil }
        var values: [String: String] = [:]
        for line in lines.dropFirst() where line.contains(":") { values[line.substringBefore(":").trim().lowercased()] = line.substringAfter(":").trim() }
        let console: ConsoleId
        switch values["host-type"]?.uppercased() {
        case "PS4": console = .ps4
        case "PS5": console = .ps5
        default: return nil
        }
        // "09600004" is version 9.60.
        let digits = Array(values["system-version"].orEmpty.utf8)
        let version = digits.count == 8 && digits.allSatisfy { (48...57).contains($0) } ? "\(digits.text(0, 2).toInt() ?? 0).\(digits.text(2, 2))" : ""
        return FoundConsole(address: address, console: console, name: values["host-name"].orEmpty, version: version, isStandby: first.at(1) == "620")
    }
}
