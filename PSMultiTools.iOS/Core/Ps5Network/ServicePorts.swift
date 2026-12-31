import Foundation

/// A network service of a PS5 and its usual port.
struct ConsoleService {
    let port: Int
    private let nameText: String
    private let providerText: String

    fileprivate init(_ port: Int, _ nameText: String, _ providerText: String) {
        self.port = port
        self.nameText = nameText
        self.providerText = providerText
    }

    var name: String { t(nameText) }

    /// The homebrew that offers the service.
    var provider: String { t(providerText) }
}

/// The services that homebrew on a PS5 offers.
enum ServicePorts {
    private static let checkTime = 2000

    static let all: [ConsoleService] = [
        ConsoleService(9020, mark("ELF loader"), mark("The exploit itself")),
        ConsoleService(9021, mark("ELF loader"), "elfldr, etaHEN"),
        ConsoleService(1337, mark("FTP server"), "etaHEN, FTPS5"),
        ConsoleService(2121, mark("FTP server"), "ftpsrv"),
        ConsoleService(3232, mark("Kernel log"), "klogsrv"),
        ConsoleService(9081, mark("Kernel log"), "etaHEN"),
        ConsoleService(8000, mark("Discord RPC"), "etaHEN"),
        ConsoleService(9090, mark("PKG installer"), mark("etaHEN (Direct Package Installer V1)")),
        ConsoleService(12800, mark("PKG installer"), mark("etaHEN (Direct Package Installer V2)")),
        ConsoleService(8080, mark("Web server"), "websrv"),
        ConsoleService(8084, mark("Payload manager"), "Payload Manager (PLK)"),
        ConsoleService(2323, mark("Shell server"), "shsrv"),
        ConsoleService(50000, mark("Lapse loader"), "Y2JB"),
    ]

    /// Checks one port.
    static func check(_ host: String, _ port: Int) throws -> Bool { Connections.isOpen(try Connections.resolve(host), port, checkTime) }
}

/// Result of a port check.
enum PortState {
    case unknown, checking, open, closed

    var text: String {
        switch self {
        case .unknown: t("Not checked")
        case .checking: t("Checking")
        case .open: t(mark("state of a port", "Open"))
        case .closed: t(mark("state of a port", "Closed"))
        }
    }
}

/// A service with the result of its check.
struct PortResult {
    let service: ConsoleService
    var state = PortState.unknown
}

/// Checks which services of a PS5 answer. The app can check all ports again and again while the page is visible.
final class PortCheck: @unchecked Sendable {
    /// The known services, then the ports that the user has added.
    let results = StateValue(ServicePorts.all.map { PortResult(service: $0) })

    /// Forgets the results, for example because the address has changed.
    func reset() { results.update { $0.map { PortResult(service: $0.service) } } }

    /// Checks all ports at the same time and returns a summary for the page.
    func checkAll(_ host: String, _ operation: Operation) throws -> String { try check(host, results.value.map(\.service.port), operation) }

    /// Checks one port. Unknown ones are added to the list.
    func checkOwn(_ host: String, _ port: Int, _ operation: Operation) throws -> String {
        if !HostNames.isValidPort(port) { throw UserException(t("Enter a port from 1 to 65535.")) }
        results.update { $0.contains { $0.service.port == port } ? $0 : $0 + [PortResult(service: ConsoleService(port, mark("Other port"), ""))] }
        return try check(host, [port], operation)
    }

    private func check(_ host: String, _ ports: [Int], _ operation: Operation) throws -> String {
        let address = host.trim()
        ports.forEach { set($0, .checking) }
        defer { results.update { $0.map { $0.state == .checking && ports.contains($0.service.port) ? PortResult(service: $0.service) : $0 } } }
        _ = try ports.mapParallel(operation) { port in
            let isOpen = try ServicePorts.check(address, port)
            try operation.throwIfCancelled()
            set(port, isOpen ? .open : .closed)
        }
        let count = results.value.filter { $0.state == .open }.count
        if count == 0 { return t("Nothing answers at {0}. Check the address and that a payload is running.", address) }
        return t(count, "{0} service answers at {1}.", "{0} services answer at {1}.", count, address)
    }

    private func set(_ port: Int, _ state: PortState) { results.update { $0.map { $0.service.port == port ? PortResult(service: $0.service, state: state) : $0 } } }
}
