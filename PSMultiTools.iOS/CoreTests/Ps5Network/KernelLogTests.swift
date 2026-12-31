import XCTest
@testable import Core

final class KernelLogTests: XCTestCase {
    private let operation = Operation()

    private func waitUntil(_ condition: () -> Bool) {
        let end = uptime + 5000
        while !condition() && uptime < end { Thread.sleep(forTimeInterval: 0.005) }
        XCTAssertTrue(condition(), "Nothing happened in time.")
    }

    func testRemovesThePriorityLikeTheDesktopProgram() throws {
        let values = try TestValues("ps5/reference.txt")
        XCTAssertEqual(values.lines("log.in").map(KernelLogReader.withoutPriority).joined(separator: "\n"), values["log.out"])
    }

    func testReceivesCompleteLines() throws {
        let text = "<118>first\r\n<6>gr\u{F6}\u{DF}e\u{0}\n\nend"
        // Letters and line ends are cut in two.
        let server = try TestTcpServer { socket in for byte in Array(text.utf8) { try socket.write([byte]) } }
        defer { server.close() }
        var lines: [String] = []
        var connected = 0
        try KernelLogReader.read(" 127.0.0.1 ", server.port, operation, onConnected: { connected += 1 }) { lines += $0 }
        XCTAssertEqual(connected, 1)
        XCTAssertEqual(lines, ["<118>first", "<6>gr\u{F6}\u{DF}e", "", "end"])
    }

    func testShowsAnUnfinishedLineAfterAMoment() throws {
        let isShown = CountDown()
        let server = try TestTcpServer { socket in
            try socket.write(Array("prompt> ".utf8))
            _ = isShown.wait(milliseconds: 5000)
            try socket.write(Array("more\n".utf8))
        }
        defer { server.close() }
        var lines: [String] = []
        try KernelLogReader.read("127.0.0.1", server.port, operation) {
            lines += $0
            isShown.countDown()
        }
        XCTAssertEqual(lines, ["prompt> ", "more"])
    }

    func testEndsWhenTheJobIsCancelled() throws {
        let server = try TestTcpServer { socket in
            try socket.write(Array("one\n".utf8))
            _ = try socket.input.read()
        }
        defer { server.close() }
        let log = KernelLog()
        let job = Operation()
        let error = Atomic<Error?>(nil)
        let hasEnded = CountDown()
        startThread("Test") {
            do { try log.run("127.0.0.1", server.port, job) } catch let problem { error.value = problem }
            hasEnded.countDown()
        }
        waitUntil { log.view.value.size == 1 }
        XCTAssertEqual(log.connection.value, .connected)
        XCTAssertEqual(log.stateText.value, "Connected to 127.0.0.1:\(server.port)")
        job.cancel()
        XCTAssertTrue(hasEnded.wait(milliseconds: 2000))
        XCTAssertTrue(error.value is CancellationException)
        XCTAssertEqual(log.stateText.value, "Disconnected")
        XCTAssertEqual(log.connection.value, .none)
    }

    func testTellsHowTheConnectionHasEnded() throws {
        let log = KernelLog()
        XCTAssertEqual(log.stateText.value, "Not connected")
        XCTAssertEqual(
            userMessage { try log.run("127.0.0.1", 1, operation) },
            "No connection to 127.0.0.1:1. Turn on the kernel log in etaHEN (port 9081) or send the klogsrv payload (port 3232).")
        XCTAssertEqual(log.stateText.value, "Not connected")
        let server = try TestTcpServer { try $0.write(Array("a\nb".utf8)) }
        defer { server.close() }
        try log.run("127.0.0.1", server.port, operation)
        XCTAssertEqual(log.stateText.value, "The console closed the connection")
        XCTAssertEqual(Array(log.view.value), ["a", "b"])
    }

    func testFiltersLinesByWords() {
        let log = KernelLog()
        log.add(["<118>[Amm] one", "<6>[KERNEL] two", "three"])
        XCTAssertEqual(Array(log.view.value), ["[Amm] one", "[KERNEL] two", "three"])
        XCTAssertEqual(log.view.value.countText, "3 lines")
        let before = log.view.value
        log.filter = LogFilter(showOnly: "[amm], TWO ,")
        XCTAssertEqual(Array(log.view.value), ["[Amm] one", "[KERNEL] two"])
        XCTAssertEqual(log.view.value.countText, "2 of 3 lines")
        log.add(["four", "[Amm] five"])
        XCTAssertEqual(log.view.value.size, 3)
        log.filter = LogFilter(hide: "o\u{3001}thr", hidesPriority: false)
        XCTAssertEqual(Array(log.view.value), ["[Amm] five"])
        XCTAssertEqual(LogFilter(showOnly: "a", hide: "118").shown("<118>a"), "a")
        XCTAssertNil(LogFilter(showOnly: "118").shown("<118>a"))
        XCTAssertEqual(LogFilter(showOnly: "118", hidesPriority: false).shown("<118>a"), "<118>a")
        XCTAssertEqual(LogFilter(showOnly: "ÄRGER").shown("kein ärger"), "kein ärger")
        XCTAssertNil(LogFilter(showOnly: "abc").shown("ab"))
        log.filter = LogFilter(hidesPriority: false)
        XCTAssertEqual(log.view.value[0], "<118>[Amm] one")
        // An earlier view does not change.
        XCTAssertEqual(Array(before), ["[Amm] one", "[KERNEL] two", "three"])
        log.clear()
        XCTAssertEqual(log.view.value.size, 0)
        XCTAssertEqual(log.view.value.countText, "0 lines")
        XCTAssertEqual(userMessage { try log.view.value.requireLines() }, "There are no lines to save.")
    }

    func testDropsTheOldestLinesAndKeepsTheNumbers() {
        let log = KernelLog(maxLines: 1000)
        for block in 0..<10 { log.add((0..<100).map { "line \(block * 100 + $0)" }) }
        XCTAssertEqual(log.view.value.size, 1000)
        let number: Int = log.view.value.first + 900
        XCTAssertEqual(log.view.value[number - log.view.value.first], "line 900")
        log.add((0..<50).map { "line \(1000 + $0)" })
        let view = log.view.value
        XCTAssertEqual(view.size, 500)
        XCTAssertEqual(view.last, "line 1049")
        XCTAssertEqual(view[number - view.first], "line 900")
        log.filter = LogFilter(showOnly: "5")
        for block in 0..<20 { log.add((0..<100).map { "line \(2000 + block * 100 + $0)" }) }
        let filtered = log.view.value
        XCTAssertTrue(!filtered.isEmpty && filtered.allSatisfy { $0.contains("5") } && (500...1000).contains(filtered.total))
        // One very large block does not break the limit.
        log.add([String](repeating: "5", count: 5000))
        XCTAssertEqual(log.view.value.total, 500)
    }

    /// The page reads its lines while new ones arrive.
    func testViewsCanBeReadWhileTheLogGrows() {
        let log = KernelLog(maxLines: 5000)
        let isDone = Atomic(false)
        let hasEnded = CountDown(2)
        for _ in 0..<2 {
            startThread("Reader") {
                while !isDone.value {
                    let view = log.view.value
                    for i in 0..<view.size where !view[i].hasPrefix("line ") { XCTFail(view[i]) }
                }
                hasEnded.countDown()
            }
        }
        for i in 0..<3000 { log.add(["line \(i)", "<6>line with a longer text that does not fit into the text itself \(i)"]) }
        isDone.value = true
        XCTAssertTrue(hasEnded.wait(milliseconds: 5000))
        XCTAssertEqual(log.view.value.last, "line with a longer text that does not fit into the text itself 2999")
    }

    func testSavesAndCopiesTheVisibleLines() throws {
        let log = KernelLog()
        log.add(["<1>first", "second \u{E4}", "third"])
        let output = ByteArrayOutput()
        try log.save(output)
        XCTAssertEqual(output.data.text(), "first\nsecond \u{E4}\nthird\n")
        XCTAssertEqual(log.text(), "first\nsecond \u{E4}\nthird\n")
        XCTAssertEqual(log.text(maxLength: 17), "second \u{E4}\nthird\n")
        XCTAssertEqual(log.text(maxLength: 3), "")
        let time = Calendar(identifier: .gregorian).date(from: DateComponents(year: 2026, month: 2, day: 3, hour: 4, minute: 5, second: 6))!
        XCTAssertEqual(KernelLog.fileName(time: time), "PS5 log 2026-02-03 04-05.txt")
        XCTAssertEqual(KernelLog.knownWords.count, 46)
        // More than the size of one block.
        log.add((0..<20_000).map { "line \($0)" })
        output.reset()
        try log.save(output)
        XCTAssertTrue(output.data.text() == log.text(maxLength: .max))
    }

    func testColorsWords() {
        var rules = LogRules()
        rules = rules.plus(" [Amm] ", rules.nextColor).plus("err", rules.nextColor).plus("", 1)
        XCTAssertEqual(rules.rules.map(\.word), ["[Amm]", "err"])
        XCTAssertEqual(rules.nextColor, LogRules.palette[2])
        let first = LogRules.palette[0]
        let colors = [(0, 5), (6, 9), (10, 13)].map { LogColor(start: $0.0, end: $0.1, color: first) }
        XCTAssertEqual(rules.colorsIn("[Amm] err err Err"), colors)
        XCTAssertEqual(rules.colorsIn("\u{1F3AE} err"), [LogColor(start: 3, end: 6, color: first)])
        XCTAssertEqual(rules.plus("err", 0x1122_3344).rules[1].color, 0x1122_3344)
        XCTAssertEqual(rules.toJson(), "[{\"Word\":\"[Amm]\",\"Color\":\"#fff07672\"},{\"Word\":\"err\",\"Color\":\"#fff07672\"}]")
        XCTAssertEqual(LogRules.parse(rules.toJson()), rules)
        XCTAssertEqual(rules.minus("[Amm]").rules.map(\.word), ["err"])
        XCTAssertEqual(
            LogRules.parse("[{\"Word\":\"a\",\"Color\":\"#010203\"},{\"Word\":\"b\",\"Color\":\"red\"},{\"Word\":\"\"},5,{\"Color\":\"#010203\"}]"),
            LogRules(rules: [LogRule(word: "a", color: 0xFF01_0203)]))
        for text in [nil, "", "{", "{}", "5"] { XCTAssertEqual(LogRules.parse(text), LogRules()) }
        for text in ["", "#", "#12345", "010203", "#GG0000", "#+12345"] { XCTAssertNil(LogRules.colorOf(text), text) }
        XCTAssertEqual(LogRules.colorOf("#80F07672"), 0x80F0_7672)
    }
}
