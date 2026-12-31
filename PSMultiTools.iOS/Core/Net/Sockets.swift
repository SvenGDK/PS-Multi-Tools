import Foundation

/// An IPv4 address.
struct IPv4: Hashable, Comparable, CustomStringConvertible, Sendable {
    /// The first number of the address is in the upper 8 bits.
    let value: UInt32

    init(_ value: UInt32) { self.value = value }

    /// Nil when the text is no complete address.
    init?(_ text: String) {
        let parts = text.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count == 4 else { return nil }
        var value: UInt32 = 0
        for part in parts {
            guard (1...3).contains(part.count), part.allSatisfy(\.isAsciiDigit), let number = UInt32(part), number < 256 else { return nil }
            value = value << 8 | number
        }
        self.value = value
    }

    var description: String { [24, 16, 8, 0].map { String(value >> $0 & 255) }.joined(separator: ".") }

    static func < (a: IPv4, b: IPv4) -> Bool { a.value < b.value }

    /// Addresses of home networks.
    var isPrivate: Bool { value >> 24 == 10 || value >> 20 == 0xAC1 || value >> 16 == 0xC0A8 }

    /// Addresses that devices give themselves without a router.
    var isLinkLocal: Bool { value >> 16 == 0xA9FE }

    var isLoopback: Bool { value >> 24 == 127 }
}

/// The address of a device, IPv4 or IPv6, as the system calls need it.
struct SocketAddress: CustomStringConvertible, @unchecked Sendable {
    fileprivate var storage: sockaddr_storage
    fileprivate var length: socklen_t

    init(_ address: IPv4, port: Int) {
        var info = sockaddr_in()
        info.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        info.sin_family = sa_family_t(AF_INET)
        info.sin_port = in_port_t(port).bigEndian
        info.sin_addr.s_addr = address.value.bigEndian
        storage = sockaddr_storage()
        length = socklen_t(MemoryLayout<sockaddr_in>.size)
        withUnsafeMutableBytes(of: &storage) { target in withUnsafeBytes(of: info) { target.copyMemory(from: $0) } }
    }

    fileprivate init(_ storage: sockaddr_storage, _ length: socklen_t) {
        self.storage = storage
        self.length = length
    }

    fileprivate init(_ info: UnsafePointer<sockaddr>, _ length: socklen_t) {
        storage = sockaddr_storage()
        self.length = length
        withUnsafeMutableBytes(of: &storage) { $0.copyMemory(from: UnsafeRawBufferPointer(start: info, count: Int(length))) }
    }

    /// Asks the system for the addresses of a name. Also takes complete addresses.
    static func resolve(_ host: String, port: Int) throws -> SocketAddress {
        if let address = IPv4(host) { return SocketAddress(address, port: port) }
        var hints = addrinfo()
        hints.ai_socktype = SOCK_STREAM
        var list: UnsafeMutablePointer<addrinfo>?
        let result = getaddrinfo(host, String(port), &hints, &list)
        defer { if let list { freeaddrinfo(list) } }
        guard result == 0, let first = list else { throw ServerException(String(cString: gai_strerror(result))) }
        // Consoles only know IPv4.
        var best = first
        var next: UnsafeMutablePointer<addrinfo>? = first
        while let item = next {
            if item.pointee.ai_family == AF_INET {
                best = item
                break
            }
            next = item.pointee.ai_next
        }
        return SocketAddress(best.pointee.ai_addr, best.pointee.ai_addrlen)
    }

    /// Nil for IPv6.
    var ipv4: IPv4? {
        if storage.ss_family != sa_family_t(AF_INET) { return nil }
        return withUnsafeBytes(of: storage) { IPv4(UInt32(bigEndian: $0.load(as: sockaddr_in.self).sin_addr.s_addr)) }
    }

    var port: Int {
        withUnsafeBytes(of: storage) { Int(in_port_t(bigEndian: storage.ss_family == sa_family_t(AF_INET) ? $0.load(as: sockaddr_in.self).sin_port : $0.load(as: sockaddr_in6.self).sin6_port)) }
    }

    /// The same device with another port.
    func with(port: Int) -> SocketAddress {
        var result = self
        // The port has the same place in the addresses of IPv4 and IPv6.
        withUnsafeMutableBytes(of: &result.storage) { $0.storeBytes(of: in_port_t(port).bigEndian, toByteOffset: 2, as: in_port_t.self) }
        return result
    }

    /// The address without the port.
    var host: String {
        if let ipv4 { return ipv4.description }
        var name = [CChar](repeating: 0, count: Int(NI_MAXHOST))
        _ = withPointer { getnameinfo($0, length, &name, socklen_t(name.count), nil, 0, NI_NUMERICHOST) }
        return String(cString: name)
    }

    var description: String { "\(host):\(port)" }

    /// Begins a connection of a socket and returns the result of the system.
    func connect(_ file: Int32) -> Int32 { withPointer { Darwin.connect(file, $0, length) } }

    fileprivate func withPointer<R>(_ block: (UnsafePointer<sockaddr>) -> R) -> R {
        withUnsafePointer(to: storage) { $0.withMemoryRebound(to: sockaddr.self, capacity: 1, block) }
    }

    fileprivate static func of(_ socket: Int32, _ call: (Int32, UnsafeMutablePointer<sockaddr>?, UnsafeMutablePointer<socklen_t>?) -> Int32) -> SocketAddress? {
        var storage = sockaddr_storage()
        var length = socklen_t(MemoryLayout<sockaddr_storage>.size)
        let result = withUnsafeMutablePointer(to: &storage) { $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { call(socket, $0, &length) } }
        return result == 0 ? SocketAddress(storage, length) : nil
    }
}

/// A TCP connection whose calls block. Closing it from another thread ends calls that wait.
final class TcpSocket: Closeable, @unchecked Sendable {
    private let lock = NSLock()
    private var file: Int32
    private var isShut = false
    private var isReset = false
    private var users = 0
    let remote: SocketAddress?

    /// Longest pause between two pieces of data in milliseconds, 0 = no end.
    var timeout = 0

    /// So long a transfer waits for the memory of the system, in milliseconds.
    private static let mostShortage = 30_000

    fileprivate init(_ file: Int32, _ remote: SocketAddress?) {
        self.file = file
        self.remote = remote
        var on: Int32 = 1
        setsockopt(file, SOL_SOCKET, SO_NOSIGPIPE, &on, socklen_t(MemoryLayout<Int32>.size))
        setsockopt(file, IPPROTO_TCP, TCP_NODELAY, &on, socklen_t(MemoryLayout<Int32>.size))
        _ = fcntl(file, F_SETFL, fcntl(file, F_GETFL) | O_NONBLOCK)
        _ = fcntl(file, F_SETFD, FD_CLOEXEC)
    }

    /// A socket for ``connect(timeout:)``.
    convenience init(for address: SocketAddress) throws {
        let file = socket(Int32(address.storage.ss_family), SOCK_STREAM, 0)
        if file < 0 { throw IOException.system() }
        self.init(file, address)
    }

    deinit { close() }

    /// Uses the socket without letting `close` give its number to something else meanwhile.
    private func call<R>(_ block: (Int32) throws -> R) throws -> R {
        lock.lock()
        if isShut {
            lock.unlock()
            throw SocketException("The connection is closed.")
        }
        users += 1
        lock.unlock()
        defer {
            lock.lock()
            users -= 1
            releaseWhenUnused()
            lock.unlock()
        }
        return try block(file)
    }

    private func releaseWhenUnused() {
        if isShut && users == 0 && file >= 0 {
            Darwin.close(file)
            file = -1
        }
    }

    func close() {
        lock.lock()
        if !isShut {
            isShut = true
            // The usual goodbye would arrive before the error.
            if !isReset { shutdown(file, SHUT_RDWR) }
            releaseWhenUnused()
        }
        lock.unlock()
    }

    var isClosed: Bool {
        lock.lock()
        defer { lock.unlock() }
        return isShut
    }

    /// Waits until the socket is ready. The wait is cut into parts, because a close that sends no goodbye does not end a poll.
    private func wait(_ file: Int32, for events: Int32, _ timeout: Int) throws {
        let end = timeout > 0 ? uptime + timeout : Int.max
        while true {
            if isClosed { throw SocketException("The connection is closed.") }
            let left = end - uptime
            if left <= 0 { throw SocketTimeoutException("No answer after \(timeout) ms") }
            var item = pollfd(fd: file, events: Int16(events), revents: 0)
            let result = poll(&item, 1, Int32(min(left, 250)))
            // A socket that was closed meanwhile looks like one that is ready.
            if result > 0 && !isClosed { return }
            if result < 0 && errno != EINTR { throw IOException.system() }
        }
    }

    /// Connects to the address of the socket.
    func connect(timeout: Int) throws {
        try call { file in
            guard let remote else { throw SocketException("No address") }
            if remote.connect(file) == 0 { return }
            if errno != EINPROGRESS { throw IOException.system() }
            try wait(file, for: POLLOUT, timeout)
            var error: Int32 = 0
            var length = socklen_t(MemoryLayout<Int32>.size)
            getsockopt(file, SOL_SOCKET, SO_ERROR, &error, &length)
            if error != 0 { throw IOException.system(error) }
        }
    }

    /// Reads up to `count` bytes, at least one. Returns -1 when the other side has closed the connection.
    func read(_ buffer: UnsafeMutableRawPointer, _ count: Int) throws -> Int {
        if count == 0 { return 0 }
        return try call { file in
            while true {
                let read = recv(file, buffer, count, 0)
                if read > 0 { return read }
                if read == 0 {
                    if isClosed { throw SocketException("The connection is closed.") }
                    return -1
                }
                if errno == EAGAIN { try wait(file, for: POLLIN, timeout) } else if errno != EINTR { throw IOException.system() }
            }
        }
    }

    func write(_ buffer: UnsafeRawPointer, _ count: Int) throws {
        try call { file in
            var done = 0
            // Since when the system has no memory for the network. With many connections that happens for a moment.
            var shortage: Int?
            while done < count {
                let written = send(file, buffer + done, count - done, 0)
                if written >= 0 {
                    done += written
                    shortage = nil
                    continue
                }
                switch errno {
                case EAGAIN: try wait(file, for: POLLOUT, timeout)
                case EINTR: continue
                case ENOBUFS:
                    if isClosed { throw SocketException("The connection is closed.") }
                    let begin = shortage ?? uptime
                    shortage = begin
                    if uptime - begin > (timeout > 0 ? timeout : Self.mostShortage) { throw IOException.system(ENOBUFS) }
                    Thread.sleep(forTimeInterval: 0.01)
                default: throw IOException.system()
                }
            }
        }
    }

    func write(_ data: [UInt8]) throws {
        if !data.isEmpty { try data.withUnsafeBytes { try write($0.baseAddress!, $0.count) } }
    }

    /// Tells the other side that no more data follows. Reading goes on.
    func finishWriting() throws { try call { _ = shutdown($0, SHUT_WR) } }

    /// The other side gets an error instead of the normal end when the socket closes.
    func resetOnClose() {
        var value = linger(l_onoff: 1, l_linger: 0)
        _ = try? call { setsockopt($0, SOL_SOCKET, SO_LINGER, &value, socklen_t(MemoryLayout<linger>.size)) }
        lock.lock()
        isReset = true
        lock.unlock()
    }

    func setBuffers(receive: Int? = nil, send: Int? = nil) {
        for (option, value) in [(SO_RCVBUF, receive), (SO_SNDBUF, send)] {
            guard var size = value.map({ Int32($0) }) else { continue }
            _ = try? call { setsockopt($0, SOL_SOCKET, option, &size, socklen_t(MemoryLayout<Int32>.size)) }
        }
    }

    /// Lets the system ask the other side now and then whether it is still there.
    /// - Parameter idle: Seconds without data until the first question. Without it the system waits for hours.
    func setKeepAlive(idle: Int? = nil) {
        var options = [(SOL_SOCKET, SO_KEEPALIVE, Int32(1))]
        // Six questions without an answer, one every three seconds, end the connection.
        if let idle { options += [(IPPROTO_TCP, TCP_KEEPALIVE, Int32(idle)), (IPPROTO_TCP, TCP_KEEPINTVL, 3), (IPPROTO_TCP, TCP_KEEPCNT, 6)] }
        for (level, option, value) in options {
            var value = value
            _ = try? call { setsockopt($0, level, option, &value, socklen_t(MemoryLayout<Int32>.size)) }
        }
    }

    /// The own address of the connection.
    var local: SocketAddress? { (try? call { SocketAddress.of($0, getsockname) }) ?? nil }

    /// Keep the socket itself as long as one of its streams is in use.
    private(set) lazy var input: ByteInput = SocketInput(self)

    private(set) lazy var output: ByteOutput = SocketOutput(self)
}

private final class SocketInput: ByteInput {
    private weak var socket: TcpSocket?

    init(_ socket: TcpSocket) { self.socket = socket }

    override func read(_ buffer: UnsafeMutableRawPointer, _ count: Int) throws -> Int {
        guard let socket else { throw SocketException("The connection is closed.") }
        return try socket.read(buffer, count)
    }

    override func close() { socket?.close() }
}

private final class SocketOutput: ByteOutput {
    private weak var socket: TcpSocket?

    init(_ socket: TcpSocket) { self.socket = socket }

    override func write(_ buffer: UnsafeRawPointer, _ count: Int) throws {
        guard let socket else { throw SocketException("The connection is closed.") }
        try socket.write(buffer, count)
    }

    override func close() { socket?.close() }
}

/// Another program or part of the app uses the port already.
final class PortInUseException: SocketException, @unchecked Sendable {}

/// Waits for connections of other devices. Closing it from another thread ends a call that waits, and frees the port at once.
final class TcpServer: Closeable, @unchecked Sendable {
    private let condition = NSCondition()
    private var file: Int32
    /// Both ends of a pipe. Closing the second one wakes a call that waits.
    private var alarm: [Int32] = [-1, -1]
    private var isShut = false
    private var users = 0
    let port: Int

    /// - Parameter port: 0 takes any free one.
    init(port: Int, address: IPv4 = IPv4(0 as UInt32)) throws {
        file = socket(AF_INET, SOCK_STREAM, 0)
        if file < 0 { throw IOException.system() }
        var on: Int32 = 1
        setsockopt(file, SOL_SOCKET, SO_REUSEADDR, &on, socklen_t(MemoryLayout<Int32>.size))
        _ = fcntl(file, F_SETFL, fcntl(file, F_GETFL) | O_NONBLOCK)
        _ = fcntl(file, F_SETFD, FD_CLOEXEC)
        let place = SocketAddress(address, port: port)
        let socket = file
        if place.withPointer({ bind(socket, $0, place.length) }) != 0 || listen(socket, 64) != 0 || pipe(&alarm) != 0 {
            let error = errno == EADDRINUSE || errno == EACCES ? PortInUseException(String(cString: strerror(errno))) : IOException.system()
            Darwin.close(file)
            throw error
        }
        alarm.forEach { _ = fcntl($0, F_SETFD, FD_CLOEXEC) }
        self.port = SocketAddress.of(file, getsockname)?.port ?? port
    }

    deinit { close() }

    var isClosed: Bool {
        condition.lock()
        defer { condition.unlock() }
        return isShut
    }

    /// The next connection. Fails with a ``SocketException`` after `close`.
    func accept() throws -> TcpSocket {
        while true { if let socket = try accept(timeout: 60_000) { return socket } }
    }

    /// The next connection, nil when the time in milliseconds is over.
    func accept(timeout: Int) throws -> TcpSocket? {
        let end = uptime + timeout
        condition.lock()
        users += 1
        condition.unlock()
        defer {
            condition.lock()
            users -= 1
            releaseWhenUnused()
            condition.unlock()
        }
        while true {
            if isClosed { throw SocketException("The server is closed.") }
            var storage = sockaddr_storage()
            var length = socklen_t(MemoryLayout<sockaddr_storage>.size)
            let client = withUnsafeMutablePointer(to: &storage) { $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { Darwin.accept(file, $0, &length) } }
            if client >= 0 { return TcpSocket(client, SocketAddress(storage, length)) }
            switch errno {
            case EAGAIN:
                let left = end - uptime
                if left <= 0 { return nil }
                var items = [file, alarm[0]].map { pollfd(fd: $0, events: Int16(POLLIN), revents: 0) }
                _ = poll(&items, 2, Int32(clamping: left))
            case EINTR, ECONNABORTED: continue
            // Too many open files at this moment. The next connection can come later.
            case EMFILE, ENFILE, ENOBUFS, ENOMEM: Thread.sleep(forTimeInterval: 0.1)
            default: throw IOException.system()
            }
        }
    }

    private func releaseWhenUnused() {
        if !isShut || users > 0 || file < 0 { return }
        Darwin.close(file)
        Darwin.close(alarm[0])
        file = -1
        condition.broadcast()
    }

    func close() {
        condition.lock()
        if !isShut {
            isShut = true
            Darwin.close(alarm[1])
            releaseWhenUnused()
        }
        while file >= 0 { condition.wait() }
        condition.unlock()
    }
}

/// Sends and receives single packets.
final class UdpSocket: Closeable, @unchecked Sendable {
    private let lock = NSLock()
    private var file: Int32

    /// - Parameter port: 0 takes any free one.
    init(port: Int = 0, canBroadcast: Bool = false) throws {
        file = socket(AF_INET, SOCK_DGRAM, 0)
        if file < 0 { throw IOException.system() }
        var on: Int32 = 1
        if canBroadcast { setsockopt(file, SOL_SOCKET, SO_BROADCAST, &on, socklen_t(MemoryLayout<Int32>.size)) }
        setsockopt(file, SOL_SOCKET, SO_NOSIGPIPE, &on, socklen_t(MemoryLayout<Int32>.size))
        _ = fcntl(file, F_SETFL, fcntl(file, F_GETFL) | O_NONBLOCK)
        let place = SocketAddress(IPv4(0 as UInt32), port: port)
        let socket = file
        if place.withPointer({ bind(socket, $0, place.length) }) != 0 {
            let error = IOException.system()
            Darwin.close(file)
            throw error
        }
    }

    deinit { close() }

    /// The own port.
    var port: Int? { SocketAddress.of(file, getsockname)?.port }

    func send(_ data: [UInt8], to address: SocketAddress) throws {
        let sent = data.withUnsafeBytes { bytes in address.withPointer { sendto(file, bytes.baseAddress, bytes.count, 0, $0, address.length) } }
        if sent < 0 { throw IOException.system() }
    }

    /// The next packet and its sender, nil when the time is over.
    func receive(timeout: Int, maxSize: Int = 64 << 10) throws -> (data: [UInt8], from: SocketAddress)? {
        let end = uptime + timeout
        var buffer = bytes(maxSize)
        while true {
            var storage = sockaddr_storage()
            var length = socklen_t(MemoryLayout<sockaddr_storage>.size)
            let read = withUnsafeMutablePointer(to: &storage) { $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { recvfrom(file, &buffer, maxSize, 0, $0, &length) } }
            if read >= 0 { return (Array(buffer[0..<read]), SocketAddress(storage, length)) }
            if errno != EAGAIN && errno != EINTR { throw IOException.system() }
            let left = end - uptime
            if left <= 0 { return nil }
            var item = pollfd(fd: file, events: Int16(POLLIN), revents: 0)
            _ = poll(&item, 1, Int32(min(left, 200)))
        }
    }

    /// The own address on the way to another one. Nothing is sent, the system only looks up its routes.
    static func localAddress(towards address: SocketAddress) -> IPv4? {
        let file = socket(Int32(address.storage.ss_family), SOCK_DGRAM, 0)
        if file < 0 { return nil }
        defer { Darwin.close(file) }
        if address.connect(file) != 0 { return nil }
        guard let own = SocketAddress.of(file, getsockname)?.ipv4, own.value != 0 else { return nil }
        return own
    }

    func close() {
        lock.lock()
        if file >= 0 { Darwin.close(file) }
        file = -1
        lock.unlock()
    }
}
