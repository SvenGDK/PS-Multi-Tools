import XCTest
@testable import Core

final class ConsoleServicesTests: XCTestCase {
    private let operation = Operation()
    private var values: TestValues!

    override func setUpWithError() throws { values = try TestValues("ps5/reference.txt") }

    // MARK: Shell

    /// A shell with telnet commands in its output, which repeats every command. It ends when there is no answer to one.
    private func shell(greeting: String? = nil, _ answer: @escaping (String) -> String?) throws -> TestTcpServer {
        let greeting = (greeting ?? values["shell.0.in"]).replacingOccurrences(of: "\n", with: "\r\n")
        return try TestTcpServer { socket in
            try socket.write([0xFF, 0xFD, 24, 0xFF, 0xFB, 1])
            let text = Array("\(greeting)/$ ".utf8)
            for start in stride(from: 0, to: text.count, by: 7) { try socket.write(Array(text[start..<min(start + 7, text.count)])) }
            let input = BufferedInput(socket.input)
            var line = [UInt8]()
            while true {
                let sign = try input.read()
                if sign < 0 { return }
                if sign != 10 {
                    if sign != 13 { line.append(UInt8(sign)) }
                    continue
                }
                let command = line.text()
                line = []
                guard let result = answer(command) else { return try socket.write(Array("\(command)\r\n".utf8)) }
                try socket.write(Array("\(command)\r\n\(result)\r\n/data$ ".utf8))
            }
        }
    }

    func testReadsTheValuesOfTheGreetingLikeTheDesktopProgram() {
        values.compare("shell") {
            let status = try ShellClient.parseStatus($0)
            return [status.model, status.serial, status.software, status.socTemperature, status.cpuTemperature, status.cpuFrequency].joined(separator: "|")
        }
    }

    func testRunsCommandsInTheShell() throws {
        let server = try shell { $0 == "end" ? nil : "you said \($0)\r\nand more" }
        defer { server.close() }
        try use(ShellClient.connect("127.0.0.1", operation, port: server.port)) { shell in
            XCTAssertEqual(try ShellClient.parseStatus(shell.greeting).model, "CFI-1016A")
            XCTAssertEqual(try shell.run("uname -a", operation), "you said uname -a\nand more")
            XCTAssertEqual(try shell.run("ps", operation), "you said ps\nand more")
            XCTAssertEqual(try shell.run("end", operation), "")
        }
        XCTAssertEqual(userMessage { try ShellClient.connect("127.0.0.1", operation, port: 1) }, "No connection to 127.0.0.1:1. Send the shsrv payload to the PS5 first.")
        let silent = try TestTcpServer { _ = try $0.input.read() }
        defer { silent.close() }
        let job = Operation()
        startThread("Test") {
            Thread.sleep(forTimeInterval: 0.2)
            job.cancel()
        }
        let start = uptime
        assertThrows(CancellationException.self) { try ShellClient.connect("127.0.0.1", job, port: silent.port) }
        XCTAssertLessThan(uptime - start, 2000)
    }

    func testTakesTelnetCommandsOutOfTheText() throws {
        // A command is cut in two, and the byte 0xFF itself is sent twice.
        let pieces: [[UInt8]] = [[0xFF], [0xFB], [1, 65, 0xFF, 0xF1, 66, 0, 13], [10, 0xFF, 0xFF, 67, 10, 0x24], [32]]
        let server = try TestTcpServer { socket in
            for piece in pieces {
                try socket.write(piece)
                Thread.sleep(forTimeInterval: 0.05)
            }
            _ = try socket.input.read()
        }
        defer { server.close() }
        try use(ShellClient.connect("127.0.0.1", operation, port: server.port)) { XCTAssertEqual($0.greeting, "AB\n\u{FFFD}C") }
    }

    func testShowsTheValuesOfTheConsole() throws {
        let server = try shell { _ in "" }
        defer { server.close() }
        let rows = try StatusReader.readConsole("127.0.0.1", operation, port: server.port)
        XCTAssertEqual(rows.map(\.value), ["CFI-1016A", "012345678901", "Kernel sdk 4.03", "50 C", "55 C", "3500 MHz"])
        let other = try shell(greeting: "Hello\n") { _ in "" }
        defer { other.close() }
        XCTAssertEqual(
            userMessage { try StatusReader.readConsole("127.0.0.1", operation, port: other.port) }, "The shell server sent no console data. Its version may be too old.")
    }

    // MARK: Disc and errors

    /// The class ``DiscInfo`` has tests of its own.
    func testReadsTheDiscOfTheConsole() throws {
        let server = try TestFtpServer()
        defer { server.close() }
        XCTAssertEqual(
            userMessage { try StatusReader.readDisc(server.address, operation) }, "There is no PS5 game disc in the drive, or the console has not read it yet.")
        server.put(DiscInfo.remotePath, values["disc.0.in"])
        XCTAssertEqual(try StatusReader.readDisc(server.address, operation).map(\.value).prefix(3), ["PPSA01325-01", "install", "1 of 2"])
    }

    func testCountsAndDeletesTheErrorHistory() throws {
        let server = try TestFtpServer()
        defer { server.close() }
        let folder = ErrorHistory.remoteFolder
        server.folder(folder)
        XCTAssertEqual(try ErrorHistory.count(server.address, operation), 0)
        server.put("\(folder)/a.dat", "1").put("\(folder)/b.dat", "2").folder("\(folder)/sub")
        XCTAssertEqual(try ErrorHistory.count(server.address, operation), 2)
        XCTAssertEqual(ErrorHistory.question(2, "console"), "2 files in /system_data/priv/error/history on the PS5 at console will be deleted.")
        XCTAssertNil(ErrorHistory.question(0, "console"))
        XCTAssertEqual(try ErrorHistory.clear(server.address, operation), "The error history was cleared. 2 entries were deleted.")
        XCTAssertEqual(server.paths.filter { $0.hasPrefix(folder + "/") }, ["\(folder)/sub"])
    }

    // MARK: Ports

    func testChecksPorts() throws {
        XCTAssertEqual(ServicePorts.all.count, 13)
        XCTAssertEqual(Set(ServicePorts.all.map(\.port)).count, 13)
        let ports = PortCheck()
        XCTAssertEqual(userMessage { try ports.checkOwn("127.0.0.1", 0, operation) }, "Enter a port from 1 to 65535.")
        let server = try TestTcpServer { _ in }
        defer { server.close() }
        XCTAssertEqual(try ports.checkOwn(" 127.0.0.1 ", server.port, operation), "1 service answers at 127.0.0.1.")
        XCTAssertEqual(ports.results.value.count, 14)
        XCTAssertEqual(ports.results.value.last?.state, .open)
        XCTAssertEqual(ports.results.value.last?.service.name, "Other port")
        XCTAssertEqual(try ports.checkOwn("127.0.0.1", 1, operation), "1 service answers at 127.0.0.1.")
        XCTAssertEqual(ports.results.value.last?.state, .closed)
        ports.reset()
        XCTAssertTrue(ports.results.value.allSatisfy { $0.state == .unknown })
        XCTAssertEqual(try ports.checkOwn("127.0.0.1", 1, operation), "Nothing answers at 127.0.0.1. Check the address and that a payload is running.")
        XCTAssertEqual(ports.results.value.count, 15)
        let cancelled = Operation()
        cancelled.cancel()
        assertThrows(CancellationException.self) { try ports.checkOwn("127.0.0.1", 2, cancelled) }
        XCTAssertEqual(ports.results.value.last?.state, .unknown)
        XCTAssertTrue(ServicePorts.all.allSatisfy { !$0.name.isEmpty && !$0.provider.isEmpty })
        XCTAssertEqual([PortState.unknown, .checking, .open, .closed].map(\.text), ["Not checked", "Checking", "Open", "Closed"])
    }

    func testChecksAllPortsAtTheSameTime() throws {
        let ports = PortCheck()
        let server = try TestTcpServer { _ in }
        defer { server.close() }
        _ = try ports.checkOwn("127.0.0.1", server.port, operation)
        ports.reset()
        XCTAssertTrue(try ports.checkAll("127.0.0.1", operation).contains("127.0.0.1"))
        XCTAssertEqual(ports.results.value.last?.state, .open)
        XCTAssertTrue(ports.results.value.allSatisfy { $0.state == .open || $0.state == .closed })
        userMessage { try ports.checkAll("192.168.1", operation) }
        XCTAssertTrue(ports.results.value.allSatisfy { $0.state != .checking })
    }
}
