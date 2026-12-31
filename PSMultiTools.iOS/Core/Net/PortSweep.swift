import Foundation

/// Looks for open ports on many devices at the same time.
enum PortSweep {
    private static let mostConnections = 500

    private struct Attempt {
        let address: IPv4
        let port: Int
        let file: Int32
        let end: Int
    }

    /// Tries every port of every address. All ports of one address follow each other, so the system looks up each device only once.
    /// - Parameters:
    ///   - timeout: Time for each connection in milliseconds.
    ///   - onOpen: Called on this thread for every service that accepts the connection.
    ///   - onAddress: Called when all ports of an address are done.
    static func run(
        _ addresses: [IPv4], _ ports: [Int], _ timeout: Int, _ operation: Operation, _ onOpen: (IPv4, Int) throws -> Void, _ onAddress: (IPv4) throws -> Void
    ) throws {
        let ports = ports.filter(HostNames.isValidPort)
        let count = addresses.count * ports.count
        if ports.isEmpty { return try addresses.forEach(onAddress) }
        var left = [IPv4: Int]()
        func finish(_ address: IPv4) throws {
            left[address, default: ports.count] -= 1
            if left[address] == 0 { try onAddress(address) }
        }

        let most = placesForFiles()
        var next = 0
        /// In the order of their start, so the oldest ones come first.
        var running: [Attempt] = []
        defer { running.forEach { close($0.file) } }
        while next < count || !running.isEmpty {
            try operation.throwIfCancelled()
            while next < count && running.count < most {
                // Some hundred connections take a while on a slow device.
                try operation.throwIfCancelled()
                let address = addresses[next / ports.count]
                let port = ports[next % ports.count]
                let file = socket(AF_INET, SOCK_STREAM, 0)
                if file < 0 {
                    // Other parts of the app have open files, too. The place of the next attempt that ends is enough to go on.
                    if running.isEmpty { throw IOException.system() }
                    break
                }
                next += 1
                _ = fcntl(file, F_SETFL, fcntl(file, F_GETFL) | O_NONBLOCK)
                _ = fcntl(file, F_SETFD, FD_CLOEXEC)
                if SocketAddress(address, port: port).connect(file) == 0 {
                    close(file)
                    try onOpen(address, port)
                    try finish(address)
                } else if errno == EINPROGRESS {
                    running.append(Attempt(address: address, port: port, file: file, end: uptime + timeout))
                } else {
                    close(file)
                    try finish(address)
                }
            }
            if running.isEmpty { continue }

            var items = running.map { pollfd(fd: $0.file, events: Int16(POLLOUT), revents: 0) }
            if poll(&items, nfds_t(items.count), 50) < 0 && errno != EINTR { throw IOException.system() }
            let now = uptime
            var done: [(attempt: Attempt, isOpen: Bool)] = []
            var open: [Attempt] = []
            for (attempt, item) in zip(running, items) {
                if item.revents == 0 && attempt.end > now {
                    open.append(attempt)
                    continue
                }
                var error: Int32 = 0
                var length = socklen_t(MemoryLayout<Int32>.size)
                let isOpen = item.revents != 0 && getsockopt(attempt.file, SOL_SOCKET, SO_ERROR, &error, &length) == 0 && error == 0
                close(attempt.file)
                done.append((attempt, isOpen))
            }
            running = open
            for (attempt, isOpen) in done {
                if isOpen { try onOpen(attempt.address, attempt.port) }
                try finish(attempt.address)
            }
        }
    }

    /// iOS lets an app open only 256 files at first, but the app may raise this itself. Half of them stay free for everything else.
    private static func placesForFiles() -> Int {
        var limit = rlimit()
        getrlimit(RLIMIT_NOFILE, &limit)
        if limit.rlim_cur < 1024 && limit.rlim_cur < limit.rlim_max {
            let old = limit
            limit.rlim_cur = min(1024, limit.rlim_max)
            if setrlimit(RLIMIT_NOFILE, &limit) != 0 { limit = old }
        }
        return min(mostConnections, Int(min(limit.rlim_cur, 1024)) / 2)
    }
}
