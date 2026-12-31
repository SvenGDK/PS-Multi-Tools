import Foundation

/// Installs packages through the BinLoader Server of GoldHEN. The small program ps4-installer.bin from the project DirectPackageInstaller (marcussacana, GPL-3.0,
/// https://github.com/marcussacana/DirectPackageInstaller, folder Payload) runs on the PS4, connects to this device, takes the details of one package and starts
/// its download. Then it connects again for the next package, until it gets the number 0.
final class GoldHenInstaller: PackageInstaller {
    private static let mark = [UInt8](repeating: 0xB4, count: 6)
    private let host: String
    private let ownAddress: String
    private let ports: [Int]
    private let confirmTime: Int
    private var listener: TcpServer?
    /// Connection of the program on the PS4 that waits for the next package.
    private var waiting: TcpSocket?

    init(host: String, ownAddress: String, ports: [Int] = [9090, 9021, 9020], confirmTime: Int = 60_000) {
        self.host = host
        self.ownAddress = ownAddress
        self.ports = ports
        self.confirmTime = confirmTime
    }

    func install(_ request: InstallRequest, _ operation: Operation) throws -> InstallTask? {
        let console = try waiting ?? start(operation)
        waiting = nil
        try operation.begin(t("Asking the console to install the package"))
        do {
            try operation.guarded(console) { console in
                try console.write(Self.message(request))
                // The program connects again when the PS4 has accepted the download. It only shows a message on the PS4 when that failed.
                waiting = try accept(operation, confirmTime, request.hasStarted)
            }
        } catch let error as IOException {
            throw UserException(t("The PS4 ended the connection. Look at its messages."), cause: error)
        }
        if waiting == nil && !request.hasStarted() {
            stop()
            throw UserException(t("The PS4 did not start the download. Look at its messages."))
        }
        return nil
    }

    /// Tells the program on the PS4 that no other package follows.
    func close() {
        quietly {
            if waiting == nil { waiting = try accept(Operation(), 1500) { false } }
            try waiting?.write(bytes(4))
        }
        stop()
    }

    private func stop() {
        waiting?.close()
        listener?.close()
        waiting = nil
        listener = nil
    }

    /// Starts the program on the PS4 and returns its first connection.
    private func start(_ operation: Operation) throws -> TcpSocket {
        stop()
        try operation.begin(t("Starting the installer on the PS4"))
        let server = try TcpServer(port: 0)
        listener = server
        try sendProgram(Self.program(ownAddress, server.port), operation)
        if let console = try accept(operation, 15_000, { false }) { return console }
        throw UserException(t("The PS4 did not connect to this device. Both devices need the same network. Look at the messages of the PS4."))
    }

    private func sendProgram(_ program: [UInt8], _ operation: Operation) throws {
        var last: IOException?
        for attempt in 1...2 {
            for port in ports {
                try operation.throwIfCancelled()
                do {
                    try operation.guarded(operation.connect(host, port, timeout: 3000)) { socket in
                        try socket.write(program)
                        try socket.finishWriting()
                    }
                    operation.log(t("The PS4 has received the installer on port {0}.", port))
                    return
                } catch let error as IOException {
                    last = error
                }
            }
            if attempt == 1 { try operation.sleep(2000) }
        }
        throw UserException(t("GoldHEN does not answer at {0}. Turn on \"BinLoader Server\" in its settings.", host.trim()), cause: last)
    }

    /// Waits for a connection of the program. Nil when the time is over. `isStarted` ends the waiting a few seconds after the download has begun.
    private func accept(_ operation: Operation, _ time: Int, _ isStarted: () -> Bool) throws -> TcpSocket? {
        guard let listener else { return nil }
        var left = time
        while left > 0 {
            try operation.throwIfCancelled()
            if let socket = try listener.accept(timeout: 250) { return socket }
            left -= 250
            if left > 5000 && isStarted() { left = 5000 }
        }
        return nil
    }

    /// The program with the address it connects to.
    static func program(_ address: String, _ port: Int) throws -> [UInt8] {
        guard let own = IPv4(address) else { throw UserException(t("{0} is not a valid IP address.", address)) }
        var data = try InstallFiles.load.value("ps4-installer.bin")
        let place = data.indexOf(mark)
        if place < 0 { throw IOException("The program has no place for the address.") }
        data.putI32be(place, Int(own.value))
        data.putU16be(place + 4, port)
        return data
    }

    /// 1 for a new package, then the texts with their length, the size and the icon.
    static func message(_ request: InstallRequest) -> [UInt8] {
        var output = [UInt8]()
        func number(_ value: Int) {
            var data = bytes(4)
            data.putI32le(0, value)
            output += data
        }
        func add(_ data: [UInt8]) {
            number(data.count)
            output += data
        }
        number(1)
        // The buffers of the program have 2048, 601, 48 and 16 bytes.
        add(limited(request.manifestUrl ?? request.url, 2047))
        add(limited(request.name.isEmpty ? request.contentId : request.name, 200))
        add(limited(request.contentId, 47))
        add(limited("PS4" + (request.contentType.isEmpty ? "GD" : request.contentType), 15))
        var size = bytes(8)
        size.putI64le(0, request.size)
        output += size
        let icon = request.icon ?? []
        add(icon.count <= 4 << 20 ? icon : [])
        return output
    }

    /// Cuts a text between two letters.
    private static func limited(_ text: String, _ most: Int) -> [UInt8] {
        let data = Array(text.utf8)
        if data.count <= most { return data }
        var end = most
        while end > 0 && data[end] & 0xC0 == 0x80 { end -= 1 }
        return Array(data[..<end])
    }
}
