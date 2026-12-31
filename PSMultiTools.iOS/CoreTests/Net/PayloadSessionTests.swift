import XCTest
@testable import Core

final class PayloadSessionTests: XCTestCase {
    private let operation = Operation()

    func testSendsAPayloadAndReturnsWhatItPrints() throws {
        let payload = noise(300_000)
        for resets in [false, true] {
            let received = Atomic<[UInt8]>([])
            let server = try TestTcpServer { socket in
                received.value = try socket.input.readAll()
                try socket.output.write("one\r\ntwo \u{E4}\nend")
                if resets {
                    Thread.sleep(forTimeInterval: 0.2)
                    socket.resetOnClose()
                }
            }
            defer { server.close() }
            var lines: [String] = []
            XCTAssertEqual(try PayloadSession.run("127.0.0.1", server.port, "a.elf", MemorySource(payload), operation) { lines.append($0) }, "one\ntwo \u{E4}\nend")
            XCTAssertEqual(lines, ["one", "two \u{E4}", "end"])
            XCTAssertEqual(received.value, payload)
        }
        XCTAssertEqual(userMessage { try PayloadSession.run("127.0.0.1", 1, "a.elf", MemorySource([]), operation) { _ in } }, "a.elf is empty.")
        XCTAssertEqual(
            userMessage { try PayloadSession.run("127.0.0.1", 1, "a.elf", MemorySource(payload), operation) { _ in } }, "No connection to 127.0.0.1:1. Start the payload loader on the console first."
        )
    }

    func testEndsWhenTheJobIsCancelled() throws {
        let server = try TestTcpServer { socket in
            _ = try socket.input.readAll()
            try socket.output.write("started\n")
            Thread.sleep(forTimeInterval: 5)
        }
        defer { server.close() }
        let job = Operation()
        let start = uptime
        assertThrows(CancellationException.self) { try PayloadSession.run("127.0.0.1", server.port, "a.elf", MemorySource(bytes(10)), job) { _ in job.cancel() } }
        XCTAssertLessThan(uptime - start, 2000)
    }

    func testCutsTextIntoLines() {
        let splitter = LineSplitter(maxLength: 10)
        func add(_ text: String) -> [String] { splitter.add(text.utf8Bytes, text.utf8.count) }
        XCTAssertEqual(add("abc"), [])
        XCTAssertTrue(splitter.hasRest)
        XCTAssertEqual(add("d\n\ne\r\nf"), ["abcd", "", "e"])
        XCTAssertEqual(splitter.takeRest(), "f")
        XCTAssertFalse(splitter.hasRest)
        // Text without line ends does not fill the memory.
        XCTAssertEqual(add("0123456789" + "0123456789" + "01"), ["0123456789", "0123456789"])
        XCTAssertEqual(add("\n"), ["01"])
        XCTAssertEqual(splitter.takeRest(), "")
        // A letter that is cut in two stays whole.
        let letter = "\u{30B2}\n".utf8Bytes
        XCTAssertEqual(splitter.add(letter, 2), [])
        XCTAssertEqual(splitter.add(Array(letter[2...]), 2), ["\u{30B2}"])
    }

    func testReturnsTheAnswerToAFile() throws {
        let data = noise(200_000, seed: 2)
        let received = Atomic<[UInt8]>([])
        let server = try TestTcpServer { socket in
            received.value = try socket.input.readAll()
            try socket.output.write("Loaded\0 ")
            Thread.sleep(forTimeInterval: 0.1)
            try socket.output.write("and started\n")
        }
        defer { server.close() }
        var pieces: [String] = []
        let answer = try PayloadSender.send(" 127.0.0.1 ", server.port, "a.elf", MemorySource(data), operation, header: [1, 2, 3]) { pieces.append($0) }
        XCTAssertEqual(answer, "Loaded and started")
        XCTAssertEqual(pieces.joined(), "Loaded and started\n")
        XCTAssertEqual(received.value, [1, 2, 3] + data)
        XCTAssertEqual(try PayloadSender.send("127.0.0.1", server.port, "a.elf", MemorySource(data), operation, wait: 0), "")
        XCTAssertEqual(userMessage { try PayloadSender.send("127.0.0.1", server.port, "a.elf", MemorySource([]), operation) }, "a.elf is empty.")
        XCTAssertEqual(
            userMessage { try PayloadSender.send("127.0.0.1", 1, "a.elf", MemorySource(data), operation) },
            "No connection to 127.0.0.1:1. Check the address and that the service on the console is running."
        )
    }

    func testWaitsOnlyForAWhileForAnAnswer() throws {
        let server = try TestTcpServer { socket in
            _ = try socket.input.readAll()
            try socket.output.write("busy")
            Thread.sleep(forTimeInterval: 3)
        }
        defer { server.close() }
        let start = uptime
        XCTAssertEqual(try PayloadSender.send("127.0.0.1", server.port, "a.elf", MemorySource([1]), operation, wait: 300), "busy")
        XCTAssertTrue((250...1500).contains(uptime - start))
    }

    func testNamesTheReasonWhenAServiceRefusesAFile() throws {
        let server = try TestTcpServer { socket in
            _ = try socket.input.readExactly(1000)
            try socket.output.write("Not enough memory")
            Thread.sleep(forTimeInterval: 0.1)
        }
        defer { server.close() }
        let message = userMessage { try PayloadSender.send("127.0.0.1", server.port, "a.elf", MemorySource(bytes(50_000_000)), operation) }
        XCTAssertTrue(message.hasPrefix("127.0.0.1:\(server.port) ended the connection after ") && message.contains(" of 47.7 MB."), message)
    }
}
