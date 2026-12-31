import XCTest
@testable import Core

final class InstallersTests: XCTestCase {
    private let operation = Operation()
    private let request = InstallRequest(
        url: "http://192.168.0.5:19397/pkg/aabbccddeeff.pkg", name: "Game \"One\"", contentId: "UP0000-CUSA00001_00-GAME000000000000", contentType: "GD",
        size: 123_456_789_012, iconUrl: "http://192.168.0.5:19397/pkg/aabbccddeeff.png")

    override func setUp() { InstallFiles.load.value = InstallSamples.read }

    /// A port that nobody uses.
    private func closedPort() throws -> Int { try TcpServer(port: 0).port }

    // MARK: Remote Package Installer

    /// Remote Package Installer with the answers of the original program.
    private func remoteInstaller(_ task: @escaping (String) -> String) throws -> TestHttpServer {
        try TestHttpServer { request in
            if request.path == "/api" { return TestAnswer(status: 400, text: "{ \"status\": \"fail\", \"error\": \"Unsupported method\" }\n") }
            return request.method == "POST" ? TestAnswer(status: 200, text: task(request.path)) : TestAnswer(status: 404, text: "")
        }
    }

    func testRemotePackageInstallerInstallsAndReportsProgress() throws {
        let server = try remoteInstaller {
            switch $0 {
            case "/api/install": "{ \"status\": \"success\", \"task_id\": 7, \"title\": \"Game One\" }"
            case "/api/get_task_progress":
                "{ \"status\": \"success\", \"bits\": 0x2, \"error\": 0, \"length\": 0x64, \"transferred\": 0x32, "
                    + "\"length_total\": 0x1CBE991A14, \"transferred_total\": 0xE5F4C8D0A, \"num_index\": 0, \"num_total\": 1, "
                    + "\"rest_sec\": 9, \"rest_sec_total\": 99, \"preparing_percent\": 0, \"local_copy_percent\": 0 }"
            default: "{ \"status\": \"success\" }"
            }
        }
        defer { server.close() }
        let installer = RemoteInstaller(host: "127.0.0.1", port: server.port)
        let task = try XCTUnwrap(installer.install(request, operation))
        XCTAssertEqual(server.requests.last?.text, "{\"type\":\"direct\",\"packages\":[\"\(request.url)\"]}")
        XCTAssertEqual(server.requests.last?.headers["content-type"], "application/json")
        XCTAssertEqual(try task.read(operation), TaskState(done: 0xE_5F4C_8D0A, total: 0x1C_BE99_1A14, secondsLeft: 99, isFinished: false, error: 0))
        try task.pause(operation)
        XCTAssertEqual(server.requests.last?.path, "/api/pause_task")
        try task.resume(operation)
        XCTAssertEqual(server.requests.last?.path, "/api/resume_task")
        try task.remove(operation)
        XCTAssertEqual(server.requests.suffix(2).map(\.path), ["/api/stop_task", "/api/unregister_task"])
        XCTAssertEqual(server.requests.last?.text, "{\"task_id\":7}")
        // The app decodes an address once.
        _ = try installer.install(InstallRequest(url: "http://a/My%20Game.pkg", name: "x"), operation)
        XCTAssertEqual(server.requests.last?.text, "{\"type\":\"direct\",\"packages\":[\"http://a/My%2520Game.pkg\"]}")
    }

    func testRemotePackageInstallerExplainsErrors() throws {
        func message(_ answer: String) throws -> String {
            let server = try remoteInstaller { _ in answer }
            defer { server.close() }
            return userMessage { try RemoteInstaller(host: "127.0.0.1", port: server.port).install(request, operation) }
        }
        XCTAssertTrue(try message("{ \"status\": \"fail\", \"error_code\": 0x80990015 }").contains("older download"))
        XCTAssertTrue(try message("{ \"status\": \"fail\", \"error_code\": 0x80990033 }").contains("0x80990033"))
        XCTAssertTrue(try message("{ \"status\": \"fail\", \"error\": \"Unable to set up prerequisites for package 'x'.\" }").contains("Unable to set up prerequisites"))
        XCTAssertTrue(try message("<html>").contains("unknown answer"))
        XCTAssertEqual(try message("{ \"status\": \"success\", \"task_id\": -1, \"title\": \"x\" }"), "The console has this package already.")
        let server = try remoteInstaller { _ in "{ \"status\": \"success\", \"exists\": \"true\" }" }
        defer { server.close() }
        let installer = RemoteInstaller(host: "127.0.0.1", port: server.port)
        XCTAssertNil(try installer.install(request, operation))
        XCTAssertTrue(try installer.isInstalled("CUSA00001", operation))
        try installer.uninstall("CUSA00001", operation)
        XCTAssertEqual(server.requests.suffix(2).map(\.path), ["/api/is_exists", "/api/uninstall_game"])
        XCTAssertEqual(server.requests.last?.text, "{\"title_id\":\"CUSA00001\"}")
        let closed = try closedPort()
        XCTAssertTrue(userMessage { try RemoteInstaller(host: "127.0.0.1", port: closed).install(request, operation) }.contains("keep it open"))
    }

    func testErrorCodesHaveTheSameTextWithAndWithoutSign() {
        let text = "The console did not install the package, error -2136801278 (0x80A30002). The console does not have enough free space."
        XCTAssertEqual(InstallErrors.describe(0x80A3_0002), text)
        XCTAssertEqual(InstallErrors.describe(-2_136_801_278), text)
        XCTAssertEqual(InstallErrors.describe(5), "The console did not install the package, error 5 (0x00000005).")
    }

    // MARK: etaHEN and ezRemote

    func testEtaHenVersion2GetsTheFormOfTheOriginalProgram() throws {
        let server = try TestHttpServer { TestAnswer(status: 200, text: $0.text.contains("fail") ? "ERROR: 0x80A30002" : "SUCCESS: started") }
        defer { server.close() }
        let installer = EtaHenInstaller(host: "127.0.0.1", port: server.port)
        XCTAssertNil(try installer.install(request, operation))
        XCTAssertEqual(server.requests.count, 1)
        let sent = try XCTUnwrap(server.requests.first)
        XCTAssertEqual(sent.path, "/upload")
        XCTAssertEqual(sent.headers["content-type"], "multipart/form-data; boundary=\"----DirectPackageInstallerBoundary\"")
        XCTAssertEqual(
            sent.text,
            "------DirectPackageInstallerBoundary\r\nContent-Type: text/plain; charset=utf-8\r\n"
                + "Content-Disposition: form-data; name=\"file\"; filename=\"\"; filename*=utf-8''%22%22\r\n\r\n\r\n"
                + "------DirectPackageInstallerBoundary\r\nContent-Disposition: form-data; name=\"url\"\r\n\r\n\(request.url)\r\n------DirectPackageInstallerBoundary--\r\n")
        let message = userMessage { try installer.install(InstallRequest(url: "http://fail/a.pkg", name: "x"), operation) }
        XCTAssertTrue(message.contains("0x80A30002"), message)
    }

    /// A service that reads one message and answers. Without an answer it only closes the connection.
    private final class Service: @unchecked Sendable {
        let listener: TcpServer
        let messages = Atomic<[String]>([])

        init(_ answer: @escaping (String) -> String?) throws {
            listener = try TcpServer(port: 0, address: IPv4("127.0.0.1")!)
            startThread("Service") { [listener, messages] in
                while let client = try? listener.accept() {
                    var buffer = bytes(2048)
                    let count = max(0, (try? client.input.read(&buffer)) ?? 0)
                    let text = buffer.text(0, count)
                    messages.run { $0.append(text) }
                    if let reply = answer(text) { quietly { try client.write(Array(reply.utf8)) } }
                    client.close()
                }
            }
        }

        deinit { listener.close() }
    }

    func testEtaHenVersion1AndEzRemoteReadTheirNumbers() throws {
        let etaHen = try Service { $0.contains("busy") ? "{\"res\":\"-2136801259\"}\u{0}" : "{\"res\":\"0\"}" }
        let first = EtaHenMessageInstaller(host: "127.0.0.1", port: etaHen.listener.port)
        XCTAssertNil(try first.install(request, operation))
        XCTAssertEqual(etaHen.messages.value, ["{\"url\":\"\(request.url)\"}"])
        let message = userMessage { try first.install(InstallRequest(url: "http://busy/a.pkg", name: "x"), operation) }
        XCTAssertTrue(message.contains("0x80A30015") && message.contains("something else"), message)
        userMessage { try first.install(InstallRequest(url: "http://a/" + String(repeating: "b", count: 1000), name: "x"), operation) }

        let ezRemote = try Service { $0.contains("bad") ? "-2136801277" : "0" }
        let second = EzRemoteInstaller(host: "127.0.0.1", port: ezRemote.listener.port)
        XCTAssertNil(try second.install(request, operation))
        XCTAssertEqual(ezRemote.messages.value, [request.url])
        XCTAssertTrue(userMessage { try second.install(InstallRequest(url: "http://bad", name: "x"), operation) }.contains("0x80A30003"))

        let silent = try Service { _ in nil }
        userMessage { try EzRemoteInstaller(host: "127.0.0.1", port: silent.listener.port).install(request, operation) }
    }

    // MARK: pkg-sender

    private func receiver(_ results: [Int]) throws -> TestHttpServer {
        let calls = Atomic(0)
        return try TestHttpServer { request in
            switch request.path {
            case "/api/install":
                return TestAnswer(status: 200, text: request.text.contains("missing") ? "{\"status\":\"fail\",\"error\":\"no url\"}" : "{\"status\":\"success\"}")
            case "/api/version":
                let result = results.isEmpty ? "" : ",\"last_install_rc\":\(results[min(calls.add(1), results.count) - 1])"
                return TestAnswer(status: 200, text: "{\"build\":\"1\"\(result)}")
            case "/api": return TestAnswer(status: 200, text: "{\"status\":\"fail\",\"error\":\"Unsupported method: use POST /api/install\"}")
            default: return TestAnswer(status: 404, text: "")
            }
        }
    }

    func testTheReceiverOfPkgSenderReportsTheResultAMomentLater() throws {
        let good = try receiver([-998, -998, 0])
        defer { good.close() }
        XCTAssertNil(try ReceiverInstaller(host: "127.0.0.1", port: good.port).install(request, operation))
        let sent = try XCTUnwrap(JsonText.objectOf(good.requests[0].text))
        XCTAssertEqual(sent.text("type"), "direct")
        XCTAssertEqual(sent.text("name"), "Game \"One\"")
        XCTAssertEqual(sent.text("icon_url"), request.iconUrl)
        XCTAssertEqual(good.requests.count, 4)

        let full = try receiver([-998, -2_136_801_278])
        defer { full.close() }
        XCTAssertTrue(userMessage { try ReceiverInstaller(host: "127.0.0.1", port: full.port).install(request, operation) }.contains("free space"))

        let old = try receiver([])
        defer { old.close() }
        XCTAssertNil(try ReceiverInstaller(host: "127.0.0.1", port: old.port).install(request, operation))
        userMessage { try ReceiverInstaller(host: "127.0.0.1", port: old.port).install(InstallRequest(url: "missing", name: "x"), operation) }
    }

    func testTellsTheServicesOnPort12800Apart() throws {
        func kind(_ server: TestHttpServer) throws -> InstallerKind? {
            defer { server.close() }
            return try InstallerFinder.webService("127.0.0.1", server.port, operation)?.kind
        }
        XCTAssertEqual(try kind(remoteInstaller { _ in "" }), .remoteInstaller)
        XCTAssertEqual(try kind(receiver([])), .receiver)
        let etaHen = try TestHttpServer { $0.path == "/" ? TestAnswer(status: 200, text: "<title>etaHEN DPIv2</title>") : TestAnswer(status: 404, text: "Not found") }
        XCTAssertEqual(try kind(etaHen), .etaHen2)
        XCTAssertNil(try kind(TestHttpServer { _ in TestAnswer(status: 200, text: "<title>Router</title>") }))
        XCTAssertNil(try InstallerFinder.webService("127.0.0.1", closedPort(), operation))
    }

    // MARK: GoldHEN

    /// The PS4 side of the GoldHEN way: the BinLoader Server and the program that connects back.
    private final class FakePs4: @unchecked Sendable {
        struct Package {
            let url: String
            let name: String
            let id: String
            let type: String
            let size: Int
            let icon: [UInt8]
        }

        let listener: TcpServer
        let packages = Atomic<[Package]>([])
        let programs = Atomic(0)
        /// The program that has arrived last.
        let program = Atomic<[UInt8]>([])
        private let end = CountDown()

        init() throws {
            listener = try TcpServer(port: 0, address: IPv4("127.0.0.1")!)
            startThread("PS4") { [self] in
                while let client = try? listener.accept() {
                    guard let data = try? client.input.readAll() else { break }
                    client.close()
                    program.value = data
                    programs.add(1)
                    let place = InstallSamples.place
                    let address = data[place..<place + 4].map(String.init).joined(separator: ".")
                    quietly { try run(address, data.u16be(place + 4)) }
                }
            }
        }

        /// Waits until the program has got the number 0.
        func hasEnded() -> Bool { end.wait(milliseconds: 5000) }

        private func run(_ address: String, _ port: Int) throws {
            while true {
                let socket = try Operation().connect(address, port)
                defer { socket.close() }
                let input = BufferedInput(socket.input)
                if try input.readExactly(4).i32le(0) != 1 { return end.countDown() }
                func data() throws -> [UInt8] { try input.readExactly(input.readExactly(4).i32le(0)) }
                let texts = try (0..<4).map { _ in try data().text() }
                let package = Package(url: texts[0], name: texts[1], id: texts[2], type: texts[3], size: try input.readExactly(8).i64le(0), icon: try data())
                packages.run { $0.append(package) }
                Thread.sleep(forTimeInterval: 0.1)
            }
        }
    }

    func testGoldHenTakesSeveralPackagesWithOneProgram() throws {
        let console = try FakePs4()
        defer { console.listener.close() }
        let icon = (0..<100_000).map { UInt8(truncatingIfNeeded: $0) }
        try use(GoldHenInstaller(host: "127.0.0.1", ownAddress: "127.0.0.1", ports: [console.listener.port])) { installer in
            let game = InstallRequest(
                url: "http://a/1.pkg", name: "Überraschung", contentId: "ID1", contentType: "GD", size: 5_000_000_000, icon: icon, manifestUrl: "http://a/1.json")
            _ = try installer.install(game, operation)
            _ = try installer.install(InstallRequest(url: "http://a/2.pkg", name: "", contentId: "ID2", contentType: "AC", size: 7), operation)
        }
        XCTAssertEqual(console.programs.value, 1)
        XCTAssertEqual(console.program.value.count, try InstallSamples.read("ps4-installer.bin").count)
        XCTAssertTrue(console.hasEnded())
        let packages = console.packages.value
        XCTAssertEqual(packages.count, 2)
        let (first, second) = (packages[0], packages[1])
        XCTAssertEqual([first.url, first.name, first.id, first.type], ["http://a/1.json", "Überraschung", "ID1", "PS4GD"])
        XCTAssertEqual(first.size, 5_000_000_000)
        XCTAssertEqual(first.icon, icon)
        XCTAssertEqual([second.url, second.name, second.id, second.type], ["http://a/2.pkg", "ID2", "ID2", "PS4AC"])
        XCTAssertEqual(second.icon.count, 0)
    }

    func testGoldHenErrorsHaveAReason() throws {
        let installer = GoldHenInstaller(host: "127.0.0.1", ownAddress: "127.0.0.1", ports: [try closedPort()])
        XCTAssertTrue(userMessage { try installer.install(request, operation) }.contains("BinLoader Server"))
    }

    /// The loader takes the program, but nothing connects back or the PS4 does not start the download.
    func testGoldHenWaitsOnlyALimitedTime() throws {
        let loader = try TestTcpServer { socket in
            let program = try socket.input.readAll()
            let console = try Operation().connect("127.0.0.1", program.u16be(InstallSamples.place + 4))
            _ = try console.input.read()
            console.close()
        }
        defer { loader.close() }
        let installer = GoldHenInstaller(host: "127.0.0.1", ownAddress: "127.0.0.1", ports: [loader.port], confirmTime: 500)
        XCTAssertEqual(userMessage { try installer.install(request, operation) }, "The PS4 did not start the download. Look at its messages.")
        // The console has loaded something, so everything is fine even without another connection.
        var started = request
        started.hasStarted = { true }
        XCTAssertNil(try installer.install(started, operation))
        installer.close()
    }

    func testTheProgramGetsTheOwnAddress() throws {
        let original = try InstallSamples.read("ps4-installer.bin")
        XCTAssertEqual(original.count, 16396)
        let program = try GoldHenInstaller.program("192.168.1.250", 50123)
        XCTAssertEqual(program.part(InstallSamples.place, 6), [192, 168, 1, 250, 0xC3, 0xCB])
        XCTAssertNotEqual(program, original)
        XCTAssertThrowsError(try GoldHenInstaller.program("ps4.local", 1))
    }

    func testTextsForThePs4FitItsBuffers() {
        let long = InstallRequest(url: String(repeating: "u", count: 3000), name: String(repeating: "ü", count: 150), contentId: String(repeating: "c", count: 60))
        let data = GoldHenInstaller.message(long)
        XCTAssertEqual(data.i32le(4), 2047)
        let name = 8 + 2047
        // 200 bytes are 100 letters. No letter is cut in two.
        XCTAssertEqual(data.i32le(name), 200)
        XCTAssertEqual(data.text(name + 4, 200), String(repeating: "ü", count: 100))
        XCTAssertEqual(data.i32le(name + 204), 47)
        let odd = GoldHenInstaller.message(InstallRequest(url: "u", name: "x" + String(repeating: "ü", count: 150)))
        XCTAssertEqual(odd.i32le(9), 199)
    }

    // MARK: Packages from the internet

    func testAPackageFromTheInternetIsReadInParts() throws {
        let data = (0..<300_000).map { UInt8(truncatingIfNeeded: $0 * 31) }
        let cuts = Atomic(3)
        let server = try TestHttpServer { TestHttpServer.file($0, data, cutAfter: $0.headers["range"] != "bytes=0-0" && cuts.add(-1) > 0 ? 1000 : nil) }
        defer { server.close() }
        try use(HttpSource.open("http://127.0.0.1:\(server.port)/files/My%20Game.pkg?x=1")) { source in
            XCTAssertEqual(source.size, 300_000)
            XCTAssertEqual(source.name, "My Game.pkg")
            XCTAssertEqual(try source.readAt(100_000, 50_000), data.part(100_000, 50_000))
            XCTAssertEqual(try source.readAt(150_000, 50_000), data.part(150_000, 50_000))
            var one = bytes(1)
            XCTAssertEqual(try source.read(300_000, &one), -1)
        }
        // Reading on uses the same connection: one test, one request, two after lost connections.
        XCTAssertLessThanOrEqual(server.requests.count, 4)

        let simple = try TestHttpServer { _ in TestAnswer(status: 200, body: data) }
        defer { simple.close() }
        userMessage { try HttpSource.open("http://127.0.0.1:\(simple.port)/a.pkg") }
    }

    func testInstallersFitTheirConsoles() {
        XCTAssertEqual(InstallerKind.of(.ps4), [.remoteInstaller, .goldHen])
        XCTAssertEqual(InstallerKind.of(.ps5), [.etaHen2, .etaHen1, .receiver, .ezRemote])
        XCTAssertEqual(FoundInstaller(kind: .ezRemote).port, 9040)
        for kind in InstallerKind.allCases {
            XCTAssertFalse(kind.label.isEmpty || kind.help.isEmpty)
            XCTAssertTrue(InstallerKind.of(kind.console).contains(kind))
        }
    }
}
