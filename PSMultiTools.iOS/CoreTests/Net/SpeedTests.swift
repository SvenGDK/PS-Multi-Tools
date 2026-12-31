import XCTest
@testable import Core

/// Measures how much the connections manage on this computer. Only on demand, because other work of the computer changes the numbers:
/// PSMT_SPEED=1 swift test -c release --filter SpeedTests
final class SpeedTests: XCTestCase {
    private static let megabyte = 1 << 20
    private let block = noise(1 << 20)

    override func setUpWithError() throws { try XCTSkipUnless(ProcessInfo.processInfo.environment["PSMT_SPEED"] != nil, "Only on demand.") }

    /// Runs a transfer three times and shows the best speed.
    private func measure(_ name: String, _ megabytes: Int, _ work: () throws -> Void) throws {
        var best = 0
        for _ in 0..<3 {
            let start = DispatchTime.now().uptimeNanoseconds
            try work()
            best = max(best, Int(Double(megabytes) * 1e9 / Double(DispatchTime.now().uptimeNanoseconds - start)))
        }
        print("Speed of \(name): \(best) MB/s")
        XCTAssertGreaterThan(best, 300, name)
    }

    private func startServer(_ megabytes: Int) throws -> TestTcpServer {
        try TestTcpServer { [block] socket in
            _ = try TestRequest.read(BufferedInput(socket.input))
            try socket.output.write("HTTP/1.1 200 OK\r\nContent-Length: \(megabytes << 20)\r\nConnection: close\r\n\r\n")
            for _ in 0..<megabytes { try socket.output.write(block) }
        }
    }

    private func readAll(_ input: ByteInput, _ megabytes: Int) throws {
        var buffer = bytes(1 << 18)
        var done = 0
        while case let read = try input.read(&buffer), read >= 0 { done += read }
        XCTAssertEqual(done, megabytes << 20)
    }

    func testRequests() throws {
        let server = try startServer(2000)
        defer { server.close() }
        try measure("Web", 2000) { try readAll(Web.open("http://127.0.0.1:\(server.port)/").stream(), 2000) }
        try measure("HttpStream", 2000) { try use(HttpStream.open("127.0.0.1", server.port, "/", Operation())) { try readAll($0.content, 2000) } }
        let folder = try temporaryFolder()
        try measure("FileDownload", 2000) { try FileDownload().download("http://127.0.0.1:\(server.port)/", folder, "a.bin", Operation()).delete() }
    }

    func testTransfers() throws {
        let server = try TestFtpServer()
        defer { server.close() }
        let data = Array(repeating: block, count: 400).flatMap { $0 }
        server.put("/data/game.pkg", data)
        let operation = Operation()
        let ftp = try ConsoleFtp.connect(server.address, operation)
        defer { ftp.close() }
        let folder = try temporaryFolder()
        try measure("ConsoleFtp download", 400) { try ftp.downloadFile("/data/game.pkg", folder, "a.pkg", operation) }
        let source = try FileTarget(folder.path + "/a.pkg")
        defer { source.close() }
        try measure("ConsoleFtp upload", 400) { try ftp.uploadFile(source, "/data/copy.pkg", operation) }
        XCTAssertTrue(server.data("/data/copy.pkg") == data)
    }

    func testPayloads() throws {
        let server = try TestTcpServer { socket in
            var buffer = bytes(1 << 18)
            while try socket.input.read(&buffer) >= 0 {}
        }
        defer { server.close() }
        let source = MemorySource(Array(repeating: block, count: 400).flatMap { $0 })
        try measure("PayloadSender", 400) { try PayloadSender.send("127.0.0.1", server.port, "a.elf", source, Operation()) }
    }
}
