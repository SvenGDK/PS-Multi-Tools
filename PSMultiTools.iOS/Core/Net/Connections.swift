import Foundation

/// An IPv4 network that the device is part of.
struct LocalNetwork: Hashable {
    let name: String
    let address: IPv4
    let prefix: Int

    private var mask: UInt32 { UInt32.max << (32 - prefix) }

    func contains(_ other: IPv4) -> Bool { other.value & mask == address.value & mask }

    /// False for IPv6.
    func contains(_ other: SocketAddress) -> Bool { other.ipv4.map { contains($0) } ?? false }

    var broadcast: IPv4 { IPv4(address.value | ~mask) }

    /// All addresses of other devices, the ones close to the own address first. Large networks are limited to the 1024 addresses around the own one.
    func hosts() -> [IPv4] {
        let own = Int(address.value)
        let narrow = UInt32.max << min(32 - min(prefix, 30), 10)
        let first = Int(address.value & narrow)
        let last = Int(address.value | ~narrow)
        return (first + 1..<last).filter { $0 != own }.sortedBy { abs($0 - own) }.map { IPv4(UInt32($0)) }
    }
}

/// Creates the connections to consoles in the home network.
enum Connections {
    /// The app sets this. It is called before the first connection and fails when the user has not allowed the app to talk to devices in the local network.
    static let requirePermission = Atomic<(() throws -> Void)?>(nil)

    static let connectTime = 6000

    /// Seconds without data until the system asks a console whether it is still there. iOS overlooks the end of a connection when a console resets it right after
    /// its last data, and a read would then wait for its whole time.
    static let idleTime = 2

    /// Checks an address that the user has typed. The result has no port.
    static func resolve(_ host: String) throws -> SocketAddress {
        let name = host.trim()
        if name.isEmpty { throw UserException(t("Enter the IP address of the console first.")) }
        if !HostNames.isValid(name) { throw UserException(t("{0} is not a valid IP address.", name)) }
        do {
            return try SocketAddress.resolve(name, port: 0)
        } catch {
            throw UserException(t("No device in the network has the name {0}.", name), cause: error)
        }
    }

    /// Opens a connection. Errors are the ones of the system, the caller knows which service is missing.
    /// - Parameter prepare: Gets the socket before it connects.
    static func open(_ host: String, _ port: Int, timeout: Int = connectTime, prepare: (TcpSocket) throws -> Void = { _ in }) throws -> TcpSocket {
        if !HostNames.isValidPort(port) { throw UserException(t("Enter a port from 1 to 65535.")) }
        let address = try resolve(host)
        try requirePermission.value?()
        let socket = try TcpSocket(for: address.with(port: port))
        do {
            socket.setKeepAlive(idle: idleTime)
            try prepare(socket)
            try socket.connect(timeout: timeout)
            return socket
        } catch {
            socket.close()
            throw error
        }
    }

    /// True when a service accepts connections. Never fails for an address that does not answer.
    static func isOpen(_ address: SocketAddress, _ port: Int, _ timeout: Int) -> Bool {
        guard HostNames.isValidPort(port), let socket = try? TcpSocket(for: address.with(port: port)) else { return false }
        defer { socket.close() }
        return (try? socket.connect(timeout: timeout)) != nil
    }

    /// The mobile network.
    private static let mobile = "pdp_ip"

    /// Interfaces that lead to no home network: the mobile network, a VPN and the direct links between devices of Apple.
    private static let otherInterfaces = [mobile, "utun", "ipsec", "awdl", "llw"]

    /// All IPv4 networks of the device: Wi-Fi, cable, hotspot. Mobile networks are left out, because no console is there.
    static func localNetworks() -> [LocalNetwork] {
        interfaces().filter { item in item.flags & (IFF_LOOPBACK | IFF_POINTOPOINT) == 0 && !otherInterfaces.contains { item.network.name.hasPrefix($0) } }.map(\.network)
    }

    /// All interfaces that are switched on and have an address of IPv4.
    private static func interfaces() -> [(network: LocalNetwork, flags: Int32)] {
        var list: UnsafeMutablePointer<ifaddrs>?
        if getifaddrs(&list) != 0 { return [] }
        defer { freeifaddrs(list) }
        var found: [(network: LocalNetwork, flags: Int32)] = []
        var next = list
        while let item = next?.pointee {
            next = item.ifa_next
            let flags = Int32(bitPattern: item.ifa_flags)
            guard flags & IFF_UP != 0, let address = item.ifa_addr, let mask = item.ifa_netmask, address.pointee.sa_family == sa_family_t(AF_INET) else { continue }
            let own = address.withMemoryRebound(to: sockaddr_in.self, capacity: 1) { IPv4(UInt32(bigEndian: $0.pointee.sin_addr.s_addr)) }
            found.append((LocalNetwork(name: String(cString: item.ifa_name), address: own, prefix: prefixOf(mask)), flags))
        }
        return found
    }

    /// The number of bits that are set. The system leaves out the zeros at the end of a mask, so only `sa_len` bytes count.
    private static func prefixOf(_ mask: UnsafeMutablePointer<sockaddr>) -> Int {
        UnsafeRawBufferPointer(start: mask, count: min(Int(mask.pointee.sa_len), 8)).dropFirst(4).reduce(0) { $0 + $1.nonzeroBitCount }
    }

    /// The own address on the way to a console. Nil when no network leads there.
    static func addressTowards(_ host: String) -> String? {
        guard let target = try? resolve(host) else { return nil }
        if let network = localNetworks().first(where: { $0.contains(target) }) { return network.address.description }
        guard let own = UdpSocket.localAddress(towards: target.with(port: 9)) else { return nil }
        // A console cannot reach the device over the mobile network.
        return interfaces().contains { $0.network.address == own && $0.network.name.hasPrefix(mobile) } ? nil : own.description
    }
}

/// Checks addresses typed by the user.
enum HostNames {
    private static let name = Pattern("(?=.{1,253}$)[A-Za-z0-9]([A-Za-z0-9-]{0,61}[A-Za-z0-9])?(\\.[A-Za-z0-9]([A-Za-z0-9-]{0,61}[A-Za-z0-9])?)*\\.?")

    /// True for a full IPv4 address, an IPv6 address or a host name.
    static func isValid(_ host: String) -> Bool {
        // "192.168.0" or "192.168.0.999" are typing errors, not host names.
        if !host.isEmpty && host.allSatisfy({ $0.isAsciiDigit || $0 == "." }) { return isIPv4(host) }
        if host.contains(":") { return host.allSatisfy { $0 == ":" || $0 == "." || $0 == "%" || $0.isLetter || $0.isNumber } }
        return name.matches(host)
    }

    static func isIPv4(_ host: String) -> Bool { IPv4(host) != nil }

    static func isValidPort(_ port: Int) -> Bool { (1...65535).contains(port) }
}

/// Paths on a console. They always use "/" and start at the root.
enum RemotePath {
    private static let slash = UInt8(ascii: "/")

    /// Full path without double and trailing slashes: "data//homebrew/" becomes "/data/homebrew". Spaces stay, because a name can end with one. Text from an input
    /// field has to be trimmed first.
    static func clean(_ path: String) -> String {
        var clean = ""
        clean.reserveCapacity(path.utf8.count + 1)
        for part in path.utf8.split(separator: slash) where !part.elementsEqual([UInt8(ascii: ".")]) {
            clean += "/"
            clean += Substring(part)
        }
        return clean.isEmpty ? "/" : clean
    }

    static func combine(_ folder: String, _ name: String) -> String { clean(folder + "/" + name) }

    /// The folder a file or folder is in. The root is its own parent.
    static func folderOf(_ path: String) -> String {
        let full = clean(path)
        let folder = full.utf8[..<full.utf8.lastIndex(of: slash)!]
        return folder.isEmpty ? "/" : String(Substring(folder))
    }

    /// Last part of a path, "" for the root.
    static func nameOf(_ path: String) -> String {
        let full = clean(path)
        return String(Substring(full.utf8[full.utf8.index(after: full.utf8.lastIndex(of: slash)!)...]))
    }

    /// Path below a folder: "/data" and "/data/a/b" give "a/b".
    static func relative(_ folder: String, _ path: String) -> String {
        let root = clean(folder)
        let prefix = root == "/" ? root : root + "/"
        let full = clean(path)
        precondition(full.utf8.starts(with: prefix.utf8), "\(path) is not below \(folder)")
        return String(Substring(full.utf8.dropFirst(prefix.utf8.count)))
    }
}
