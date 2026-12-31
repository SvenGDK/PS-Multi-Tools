import Foundation

/// Finds out which installers run on a console.
enum InstallerFinder {
    /// Port of the ELF loader on the PS5, which can start the receiver.
    static let loaderPort = 9021
    private static let connectTime = 2500
    private static let answerTime = 4000

    /// All installers that answer, the most convenient one first. GoldHEN is never in the list: its BinLoader ends after every connection,
    /// so a test would break what it tests. It is the way to try when a PS4 has no other installer.
    static func find(_ host: String, _ console: ConsoleId, _ operation: Operation) throws -> [FoundInstaller] {
        let address = try Connections.resolve(host)
        try Connections.requirePermission.value?()
        let checks: [() throws -> FoundInstaller?]
        switch console {
        case .ps4:
            checks = [InstallerKind.remoteInstaller.port, RemoteInstaller.secondPort].map { port in
                { try webService(host, port, operation).flatMap { $0.kind == .remoteInstaller ? $0 : nil } }
            }
        case .ps5:
            checks = [
                { try webService(host, InstallerKind.etaHen2.port, operation).flatMap { $0.kind.console == .ps5 ? $0 : nil } },
                { Connections.isOpen(address, InstallerKind.etaHen1.port, connectTime) ? FoundInstaller(kind: .etaHen1) : nil },
                { Connections.isOpen(address, InstallerKind.ezRemote.port, connectTime) ? FoundInstaller(kind: .ezRemote) : nil },
            ]
        default: checks = []
        }
        return try checks.mapParallel(operation) { try $0() }.compactMap { $0 }
    }

    /// Three installers use the same port. Their answers to a harmless request tell them apart.
    static func webService(_ host: String, _ port: Int, _ operation: Operation) throws -> FoundInstaller? {
        guard let answer = try get(host, port, "/api", operation) else { return nil }
        if let values = JsonText.objectOf(answer), values.text("status") == "fail" {
            return FoundInstaller(kind: values.text("error").contains("POST /api/install") ? .receiver : .remoteInstaller, port: port)
        }
        let page = answer.contains("etaHEN") ? answer : try get(host, port, "/", operation) ?? ""
        return page.containsIgnoreCase("etaHEN") || page.containsIgnoreCase("DPIv2") ? FoundInstaller(kind: .etaHen2, port: port) : nil
    }

    private static func get(_ host: String, _ port: Int, _ path: String, _ operation: Operation) throws -> String? {
        do {
            return try ConsoleHttp.get(host, port, path, operation, connectTime: connectTime, answerTime: answerTime).text
        } catch is IOException {
            return nil
        }
    }
}

extension ConsoleFinder {
    /// The usual search, which also knows the installers of the consoles.
    convenience init(networks: [LocalNetwork] = Connections.localNetworks(), ports: Ports = Ports()) {
        self.init(networks: networks, ports: ports) { host, port, operation in
            try InstallerFinder.webService(host, port, operation).map { (console: $0.kind.console, label: $0.kind.label) }
        }
    }
}
