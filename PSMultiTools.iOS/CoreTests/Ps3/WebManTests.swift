import XCTest
@testable import Core

final class WebManTests: XCTestCase {
    private let operation = Operation()

    private func resource(_ name: String) throws -> String { try Expected.bytes("ps3/" + name).text().replacingOccurrences(of: "\r\n", with: "\n") }

    private func escape(_ text: String) -> String {
        [("\\", "\\\\"), ("\n", "\\n"), ("\0", "\\0")].reduce(text) { $0.replacingOccurrences(of: $1.0, with: $1.1) }
    }

    private func expected(_ kind: String) throws -> [String] {
        let lines = try resource("webman-expected.txt").components(separatedBy: "\n").filter { $0.hasPrefix(kind + "|") }
        XCTAssertFalse(lines.isEmpty, kind)
        return lines
    }

    /// Runs a block with a client whose console answers with a function.
    private func withClient(_ answer: @escaping (TestRequest) throws -> TestAnswer, _ block: (WebManClient, TestHttpServer) throws -> Void) throws {
        try use(TestHttpServer(answer: answer)) { try block(WebManClient(host: "127.0.0.1", port: $0.port), $0) }
    }

    /// A port that nobody uses.
    private func closedPort() throws -> Int { try use(TcpServer(port: 0)) { $0.port } }

    func testReadsPagesAndListsAsTheDesktopProgramDoes() throws {
        func text(_ kind: String, _ entries: [WebManEntry]) -> [String] { entries.map { "\(kind)|\($0.name)|\($0.path)|\(Ps3Samples.word($0.isFolder))|\($0.size)" } }
        XCTAssertEqual(text("list", WebManPages.parseList(try resource("list.html"), "/net0/PS3ISO")), try expected("list"))
        XCTAssertEqual(text("start", WebManPages.parseList(try resource("start.html"), "")), try expected("start"))
        XCTAssertEqual(WebManPages.parseServers(try resource("start.html")).map { "server|\($0.name)|\($0.host)|\($0.port)" }, try expected("server"))
        let games = WebManPages.parseGames(try resource("games.xml")).sorted { $0.key < $1.key }
        XCTAssertEqual(games.map { "game|\($0.key)|\($0.value.title)|\($0.value.icon)" }, try expected("game"))
        let pages = try resource("pages.txt").components(separatedBy: "----\n")
        XCTAssertEqual(pages.map { "page|\(escape(WebManPages.textOf($0)))|\(WebManPages.mountAnswer($0).map(escape) ?? "null")" }, try expected("page"))
    }

    func testFindsGameByItsPathInUpperOrLowerCase() throws {
        let games = WebManPages.parseGames(try resource("games.xml"))
        XCTAssertEqual(games["/DEV_HDD0/ps2iso/CAFÉ racer.ISO"]?.title, "Café Racer")
        XCTAssertNil(games["/dev_hdd0/none.iso"])
        XCTAssertEqual(games.count, 2)
        // The first of two games with the same path counts.
        func table(_ path: String, _ title: String) -> String {
            "<T key=\"1\"><P key=\"title\"><String>\(title)</String></P><P key=\"module_action\"><String>http://127.0.0.1/mount_ps3/\(path)</String></P></T>"
        }
        let twice = WebManPages.parseGames(table("dev_hdd0/B.iso", "one") + table("dev_hdd0/b.ISO", "two") + table("dev_hdd0/a.iso", "three"))
        XCTAssertEqual(twice.map { "\($0.key) \($0.value.title)" }, ["/dev_hdd0/a.iso three", "/dev_hdd0/B.iso one"])
    }

    func testEscapesAndReadsPathsAsTheDesktopProgramDoes() throws {
        for line in try expected("escape") {
            let parts = line.components(separatedBy: "|")
            XCTAssertEqual(WebManPath.escape(parts[1]), parts[2])
            XCTAssertEqual(WebManPath.escapeValue(parts[1]), parts[3])
        }
        for line in try expected("unescape") {
            let parts = line.components(separatedBy: "|")
            XCTAssertEqual(WebManPath.unescape(parts[1]), parts[2])
        }
        XCTAssertEqual(WebManPath.escape("/PS3ISO/Café +.iso".latin1), "/PS3ISO/Caf%E9%20%2B.iso")
    }

    func testBuildsTheSameCommandsAsTheDesktopProgram() throws {
        let commands = WebManCommands.all.map { command in
            let values = command.inputs.map { $0.kind == .consolePath ? " /dev_hdd0/packages/A b.pkg " : "http://192.168.1.2:8080/a b.pkg?x=1" }
            return [
                "command", command.id, "\(command.topic)".capitalizedFirst, command.label, command.description, command.sendLabel, command.question ?? "",
                Ps3Samples.word(command.endsConnection), Ps3Samples.word(command.takesLong), command.pathFor(values: values),
            ].joined(separator: "|")
        }
        XCTAssertEqual(commands, try expected("command"))
        XCTAssertEqual(WebManCommands.find("exit").confirmation, "Ends the running game and shows the XMB. A running game ends without saving.")
        XCTAssertNil(WebManCommands.find("play").confirmation)
        XCTAssertEqual(WebManCommands.mostUsed.map(\.id), ["play", "exit", "refresh", "info", "restart", "shutdown"])
        XCTAssertEqual(WebManCommands.withInputs.first?.id, "download-package")
        XCTAssertEqual(WebManCommands.withInputs.count + WebManTopic.allCases.reduce(0) { $0 + WebManCommands.buttonsOf($1).count }, WebManCommands.all.count)
        XCTAssertEqual(WebManCommands.find("refresh").jobName, "Scan for games")
        XCTAssertEqual(WebManPage.allCases.map(\.path), ["/", "/tempc.html", "/tempf.html", "/setup.ps3"])
    }

    func testChecksTheValuesOfTheCommands() {
        let package = WebManCommands.find("download-package").inputs[0]
        XCTAssertNil(package.check(" https://example.com/a.pkg "))
        XCTAssertNotNil(package.check("example.com/a.pkg"))
        XCTAssertNil(package.check("http://example.com/My Game.pkg"))
        XCTAssertEqual(package.check("http://example.com/a.pkg?a=1&b=2")?.contains("&"), true)
        XCTAssertNil(WebManCommands.find("browser").inputs[0].check("http://example.com/?a=1&b=2"))
        let folder = WebManCommands.find("download-file").inputs[1]
        XCTAssertNil(folder.check("/dev_hdd0/packages"))
        for wrong in ["", "/", "dev_hdd0", "/dev_hdd0/"] { XCTAssertNotNil(folder.check(wrong)) }
    }

    func testSendsCommandAndReadsTheAnswer() throws {
        try withClient({ _ in TestAnswer(200, "<html><body>webMAN MOD<br>12 games found<br>Done</body></html>") }) { client, server in
            let reply = try client.send(WebManCommands.find("refresh"), [], operation)
            XCTAssertTrue(reply.isAccepted)
            XCTAssertEqual(reply.text, "12 games found\nDone")
            XCTAssertEqual(WebManCommands.find("refresh").resultOf(reply), "Scan for games: 12 games found, Done")
            XCTAssertEqual(server.requests.map(\.path), ["/refresh.ps3?xmb"])
        }
        XCTAssertEqual(WebManCommands.find("eject").resultOf(WebManReply(isAccepted: true, text: "")), "Eject the disc: sent to the PS3.")
        XCTAssertEqual(WebManClient(host: " fe80::1 ", port: 81).addressOf("/setup.ps3"), "http://[fe80::1]:81/setup.ps3")
        XCTAssertEqual(WebManClient(host: "192.168.1.5").address, "http://192.168.1.5/")
    }

    func testExplainsRefusedCommands() throws {
        try withClient({ TestAnswer(Int($0.path.dropFirst())!, "") }) { client, _ in
            XCTAssertEqual(try client.send("/501", operation).text, "This version of webMAN MOD does not know the command.")
            XCTAssertEqual(try client.send("/503", operation).text, "webMAN MOD is busy. Try again when it has finished.")
            XCTAssertEqual(try client.send("/404", operation).text, "The path does not exist on the PS3.")
            XCTAssertEqual(try client.send("/500", operation).text, "The console answered with error 500.")
            XCTAssertFalse(try client.send("/403", operation).isAccepted)
        }
        try withClient({ _ in TestAnswer(200, "ERROR: Not in XMB!") }) { client, _ in
            XCTAssertEqual(try client.send("/xmb.ps3", operation), WebManReply(isAccepted: false, text: "ERROR: Not in XMB!"))
        }
    }

    func testConsoleThatRestartsDoesNotAnswer() throws {
        try use(TestTcpServer { _ = try $0.input.read() }) { server in
            let client = WebManClient(host: "127.0.0.1", port: server.port)
            XCTAssertEqual(try client.send(WebManCommands.find("restart"), [], operation), WebManReply(isAccepted: true, text: ""))
            assertThrows(UserException.self) { try client.send(WebManCommands.find("eject"), [], self.operation) }
        }
        // Nobody is there at all.
        let nobody = WebManClient(host: "127.0.0.1", port: try closedPort())
        XCTAssertEqual(
            userMessage { try nobody.send(WebManCommands.find("restart"), [], operation) },
            "No answer from 127.0.0.1. Check the address and that webMAN MOD is running on the PS3.")
        XCTAssertFalse(try nobody.isReachable(operation))
    }

    func testReadsTheStateFoldersServersAndGames() throws {
        let pages = [
            "/cpursx_ps3": "<html><body>CPU: 58°C (MAX: 68°C)<br>RSX: 61°C</body></html>", "/net0/PS3ISO/": try resource("list.html"), "/": try resource("start.html"),
            "/dev_hdd0/xmlhost/game_plugin/mygames.xml": try resource("games.xml"),
        ]
        try withClient({ request in pages[request.path].map { TestAnswer(200, $0) } ?? TestAnswer(404) }) { client, _ in
            XCTAssertEqual(try client.readStatus(operation), WebManStatus(cpu: 58, rsx: 61))
            XCTAssertEqual(WebManCommands.statusText(try client.readStatus(operation)), "CPU 58 °C, RSX 61 °C")
            XCTAssertEqual(try client.list("/net0/PS3ISO/", operation)?.count, 7)
            XCTAssertNil(try client.list("/net0/NONE", operation))
            XCTAssertEqual(try client.listServers(operation).first, WebManServer(name: "net0", host: "192.168.1.20", port: 38008))
            XCTAssertEqual(try client.readGames(operation).count, 2)
            XCTAssertTrue(try client.isReachable(operation))
        }
        try withClient({ _ in TestAnswer(404) }) { client, _ in XCTAssertTrue(try client.readGames(operation).isEmpty) }
        XCTAssertEqual(WebManCommands.statusText(nil), "webMAN MOD answers, but sends no temperatures.")
    }

    func testReadsFilesFromTheStartAndInParts() throws {
        let data = noise(700_000)
        try withClient({ $0.path == "/dev_hdd0/a.iso" ? TestAnswer(status: 200, body: data, type: "application/octet-stream") : TestAnswer(404) }) { client, _ in
            XCTAssertEqual(try client.get("/dev_hdd0/a.iso", data.count, operation), data)
            XCTAssertNil(try client.get("/dev_hdd0/a.iso", data.count - 1, operation))
            XCTAssertNil(try client.get("/dev_hdd0/b.iso", 100, operation))
            XCTAssertNil(try client.open("/dev_hdd0/b.iso", operation))
            let start = try XCTUnwrap(client.openStart("/dev_hdd0/a.iso", 600_000, operation))
            XCTAssertEqual(start.size, data.count)
            XCTAssertEqual(try start.readAt(400_000, 100_000), data.part(400_000, 100_000))
            XCTAssertEqual(try start.readAt(10, 10), data.part(10, 10))
            XCTAssertEqual(try start.readAt(599_990, 10), data.part(599_990, 10))
            assertThrows(EOFException.self) { try start.readAt(599_999, 2) }
            start.close()
            let content = try XCTUnwrap(client.open("/dev_hdd0/a.iso", operation))
            XCTAssertEqual(try content.stream.readAll(), data)
            content.close()
        }
    }

    func testReportsFileThatEndsTooEarly() throws {
        try withClient({ _ in TestAnswer(status: 200, body: bytes(1000), type: "application/octet-stream", cutAfter: 500) }) { client, _ in
            assertThrows(UserException.self) { try client.get("/a", 1000, self.operation) }
            let content = try XCTUnwrap(client.open("/a", operation))
            assertThrows(EOFException.self) { try content.stream.readAll() }
            content.close()
        }
    }

    func testReadsAnswersWithoutLengthAndInParts() throws {
        func serve(_ answer: String, reset: Bool = false) throws -> TestTcpServer {
            try TestTcpServer { socket in
                var request = bytes(4096)
                _ = try socket.input.read(&request)
                if reset { socket.resetOnClose() }
                try socket.output.write(answer)
                if reset { Thread.sleep(forTimeInterval: 0.2) }
            }
        }
        let answers = [
            try serve("HTTP/1.0 200 OK\r\nContent-Type: text/html\r\n\r\nUnmounted OK"),
            try serve("HTTP/1.0 200 OK\r\nContent-Type: text/html\r\n\r\nUnmounted OK", reset: true),
            try serve("HTTP/1.1 200 OK\r\nTransfer-Encoding: chunked\r\n\r\n9\r\nUnmounted\r\n3;x=y\r\n OK\r\n0\r\n\r\n"),
            try serve("HTTP/1.1 100 Continue\r\n\r\nHTTP/1.1 200 OK\r\nContent-Length: 12\r\n\r\nUnmounted OK"),
        ]
        func unmount(_ server: TestTcpServer) throws -> WebManReply { try WebManClient(host: "127.0.0.1", port: server.port).send("/mount.ps3/unmount", operation) }
        for server in answers { try use(server) { XCTAssertEqual(try unmount($0).text, "Unmounted OK") } }
        for wrong in ["nonsense\r\n\r\n", "HTTP/1.1 200 OK\r\nTransfer-Encoding: chunked\r\n\r\nzz\r\n", "HTTP/1.1 200 OK\r\nTransfer-Encoding: chunked\r\n\r\n9\r\nUnm"] {
            try use(serve(wrong)) { server in assertThrows(UserException.self) { try unmount(server) } }
        }
    }

    func testCancellingEndsTheWaitingForAnAnswer() throws {
        try use(TcpServer(port: 0)) { silent in
            let job = Operation()
            startThread("cancel") {
                Thread.sleep(forTimeInterval: 0.3)
                job.cancel()
            }
            let start = uptime
            assertThrows(CancellationException.self) { try WebManClient(host: "127.0.0.1", port: silent.port).send(WebManCommands.find("restart"), [], job) }
            XCTAssertLessThan(uptime - start, 3000)
        }
    }

    func testDecodesTextsOfOldPrograms() throws {
        XCTAssertEqual(ConsoleText.decode("Größe".utf8Bytes), "Größe")
        XCTAssertEqual(ConsoleText.decode("Größe".latin1), "Größe")
        XCTAssertEqual(ConsoleText.decodeHtml("a &amp; b &lt; c"), "a & b < c")
        for line in try resource("entities.txt").components(separatedBy: "\n") where !line.isEmpty {
            let parts = line.components(separatedBy: " ")
            XCTAssertEqual(ConsoleText.decodeHtml("&\(parts[0]);").unicodeScalars.map { Int($0.value) }, [Int(parts[1])!], parts[0])
        }
    }

    func testDamagedPagesGiveEmptyLists() throws {
        let page = Array(try resource("list.html").utf16)
        for cut in stride(from: 0, to: page.count, by: 37) { _ = WebManPages.parseList(String(decoding: page[..<cut], as: UTF16.self), "/net0/PS3ISO") }
        let games = Array(try resource("games.xml").utf16)
        for cut in stride(from: 0, to: games.count, by: 23) { _ = WebManPages.parseGames(String(decoding: games[cut...], as: UTF16.self)) }
        let answers = Array(try resource("pages.txt").utf16)
        for cut in stride(from: 0, to: answers.count, by: 7) {
            let text = String(decoding: answers[cut...], as: UTF16.self)
            _ = WebManPages.mountAnswer(text)
            _ = WebManPages.textOf(text)
        }
        XCTAssertEqual(WebManPages.parseList("<tr><td><a class=\"", ""), [])
    }

    func testFindsSharedFilesOnTheConsole() throws {
        let page = "<html><a class=\"d\" href=\"/net0\">net0 (192.0.2.1:38008)</a><a class=\"d\" href=\"/net1\">net1 (127.0.0.1:38123)</a></html>"
        try withClient({ _ in TestAnswer(200, page) }) { client, _ in
            XCTAssertEqual(try NetServer.findOnConsole(client, 38123, "/PS3ISO/A b.iso", operation), "/net1/PS3ISO/A%20b.iso")
            XCTAssertNil(try NetServer.findOnConsole(client, 38008, "/PS3ISO/A b.iso", operation))
        }
    }
}
