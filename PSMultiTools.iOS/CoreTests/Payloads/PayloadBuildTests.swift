import XCTest
@testable import Core

final class PayloadBuildTests: XCTestCase {
    private static let sourcePath = "PS5-SELF-Decrypter/source/main.c"
    private let decrypter = """
        #define PC_IP   "192.168.1.5"
        #define PC_PORT 9023
        int main() {
            SOCK_LOG(sock, "[+] got auth manager: %lu\\n", authmgr_handle);
            dump_queue_add_dir(sock, "/", 0);
            dump(sock, authmgr_handle, &offsets, "/data/dump");
        }
        """
    private var folder: DiskFolder!

    override func setUpWithError() throws { folder = try temporaryFolder() }

    /// Plays the parts of GitHub that a build needs.
    private final class GitHub: @unchecked Sendable {
        let zip = (0..<70_000).map { UInt8(truncatingIfNeeded: $0 * 7) }
        let states = Atomic(0)
        /// So many questions for the state get an error.
        let disturbances = Atomic(0)
        let files: Atomic<[String: String]>
        let storage: TestHttpServer
        private(set) var api: TestHttpServer!
        private let conclusion: String
        private let started = Atomic(0)

        init(_ conclusion: String = "success", _ files: [String: String]) throws {
            self.conclusion = conclusion
            self.files = Atomic(files)
            storage = try TestHttpServer { [zip] _ in TestAnswer(status: 200, body: zip, type: "application/zip") }
            api = try TestHttpServer { [unowned self] in answer($0) }
        }

        var address: String { "http://127.0.0.1:\(api.port)/" }

        func file(_ path: String) -> String? { files.value[path] }

        private func answer(_ request: TestRequest) -> TestAnswer {
            if request.headers["authorization"] != "Bearer secret" { return TestAnswer(status: 401, text: "{\"message\":\"Bad credentials\"}") }
            let path = request.path.removePrefix("/repos/me/payloads/")
            let file = path.substringBefore("?").removePrefix("contents/")
            if request.method == "PUT" {
                guard let body = JsonText.objectOf(request.text), body.text("sha") == "sha-\(file)" else { return TestAnswer(status: 409, text: "{}") }
                files.run { $0[file] = String(decoding: Data(base64Encoded: body.text("content"))!, as: UTF8.self) }
                return TestAnswer(status: 200, text: "{}")
            }
            if path.hasPrefix("contents/") {
                guard let text = files.value[file] else { return TestAnswer(status: 404, text: "{\"message\":\"Not Found\"}") }
                let content = Data(text.utf8).base64EncodedString(options: [.lineLength76Characters, .endLineWithLineFeed]).replacingOccurrences(of: "\n", with: "\\n")
                return TestAnswer(status: 200, text: "{\"sha\":\"sha-\(file)\",\"content\":\"\(content)\"}")
            }
            if path.hasSuffix("/dispatches") {
                started.add(1)
                return TestAnswer(status: 204, text: "")
            }
            if path.contains("status=in_progress") { return TestAnswer(status: 200, text: "{\"workflow_runs\":[]}") }
            if started.value > 0 && path.contains("/runs") && !path.contains("/artifacts") && disturbances.add(-1) >= 0 { return TestAnswer(status: 502, text: "<html>Bad gateway</html>") }
            if path.contains("event=workflow_dispatch") {
                let runs = "https://github.com/me/payloads/actions/runs"
                let new = started.value > 0 ? "{\"id\":78,\"html_url\":\"\(runs)/78\"},{\"id\":77,\"html_url\":\"\(runs)/77\"}," : ""
                return TestAnswer(status: 200, text: "{\"workflow_runs\":[\(new){\"id\":5}]}")
            }
            switch path {
            case "actions/runs/77":
                return TestAnswer(status: 200, text: states.add(1) < 3 ? "{\"status\":\"in_progress\"}" : "{\"status\":\"completed\",\"conclusion\":\"\(conclusion)\"}")
            case "actions/runs/77/artifacts": return TestAnswer(status: 200, text: "{\"artifacts\":[{\"id\":4000000001}]}")
            case "actions/artifacts/4000000001/zip": return TestAnswer(status: 302, body: [], headers: ["Location": "http://127.0.0.1:\(storage.port)/file.zip?sig=1"])
            default: return TestAnswer(status: 404, text: "{}")
            }
        }

        func close() {
            api.close()
            storage.close()
        }
    }

    private func build(
        _ server: GitHub, _ payload: PayloadSource, token: String = "secret", limit: Int = 60_000, operation: Operation = Operation()
    ) throws -> StorageFile {
        let repository = PayloadRepository(name: "me/payloads", branch: "main", token: token)
        return try PayloadBuild(repository: repository, server: server.address, pause: 10, limit: limit).run(payload, folder, "payload.zip", operation)
    }

    private func decrypterSource(host: String? = nil, port: Int? = nil, toUsb: Bool = false, withSystem: Bool = false) -> SelfDecrypterSource {
        SelfDecrypterSource(host: host, port: port, toUsb: toUsb, withSystem: withSystem)
    }

    func testBuildsAPayloadWithNewSettings() throws {
        let server = try GitHub("success", [Self.sourcePath: decrypter, "slot.txt": "free"])
        defer { server.close() }
        let log = Atomic<[String]>([])
        let file = try build(server, decrypterSource(host: "10.0.0.9", port: 9100, toUsb: true), operation: Operation { line in log.run { $0.append(line) } })
        XCTAssertEqual(file.name, "payload.zip")
        XCTAssertTrue(try file.readAll() == server.zip)
        XCTAssertEqual(log.value, ["PS5-SELF-Decrypter/source/main.c was changed.", "Build 77 has started. https://github.com/me/payloads/actions/runs/77"])
        let source = server.file(Self.sourcePath) ?? ""
        XCTAssertTrue(source.contains("#define PC_IP   \"10.0.0.9\"\n#define PC_PORT 9100\n"))
        XCTAssertTrue(source.contains("\"/mnt/usb0/PS5\""))
        XCTAssertFalse(source.contains("dump_queue_add_dir"))
        XCTAssertEqual(server.file("slot.txt"), "free")
        // The other server gets no access token.
        XCTAssertEqual(server.storage.requests.count, 1)
        XCTAssertNil(server.storage.requests[0].headers["authorization"])
    }

    func testLeavesASourceWithTheSameSettingsAlone() throws {
        let server = try GitHub("success", [Self.sourcePath: decrypterSource(withSystem: true).apply(decrypter)])
        defer { server.close() }
        let log = Atomic<[String]>([])
        _ = try build(server, decrypterSource(host: "192.168.1.5", port: 9023, withSystem: true), operation: Operation { line in log.run { $0.append(line) } })
        XCTAssertEqual(log.value.first, "The source already has these settings.")
        XCTAssertFalse(server.api.requests.contains { $0.method == "PUT" })
    }

    func testExplainsWhyThereIsNoPayload() throws {
        let server = try GitHub("failure", [Self.sourcePath: decrypter, "slot.txt": "free"])
        defer { server.close() }
        let payload = decrypterSource()
        XCTAssertThrowsError(try build(server, payload)) { error in
            let error = error as? PayloadBuildException
            XCTAssertEqual(error?.message, "The build on GitHub ended with \"failure\". Its log shows the reason.")
            XCTAssertEqual(error?.logAddress, "https://github.com/me/payloads/actions/runs/77")
        }
        XCTAssertEqual(server.file("slot.txt"), "free")
        XCTAssertEqual(userMessage { try build(server, payload, token: "wrong") }, "GitHub refused the access token. It is wrong or has expired.")
        XCTAssertEqual(
            userMessage { try build(server, AppTitleSource(fontSize: 60, place: .top)) }, "The file app_title/main.c does not exist in me/payloads, branch main.")
        XCTAssertTrue(try folder.list().isEmpty)

        let other = try GitHub("success", [Self.sourcePath: "int main() {}"])
        defer { other.close() }
        XCTAssertEqual(
            userMessage { try build(other, decrypterSource(host: "10.0.0.9")) },
            "The source in the repository does not have the setting \"PC_IP\". It is not the version that this page knows.")
    }

    func testWaitsForTheEndOfADisturbance() throws {
        let server = try GitHub("success", [Self.sourcePath: decrypter])
        defer { server.close() }
        server.disturbances.value = 9
        XCTAssertTrue(try build(server, decrypterSource()).readAll() == server.zip)
        let broken = try GitHub("success", [Self.sourcePath: decrypter])
        defer { broken.close() }
        broken.disturbances.value = 10
        XCTAssertEqual(userMessage { try build(broken, decrypterSource()) }, "The request to GitHub failed. GitHub answered with error 502.")
    }

    func testGivesUpAfterTheLimit() throws {
        let server = try GitHub("success", [Self.sourcePath: decrypter])
        defer { server.close() }
        XCTAssertThrowsError(try build(server, decrypterSource(), limit: 0)) { error in
            XCTAssertEqual((error as? PayloadBuildException)?.message, "The build is still not finished after 0 minutes.")
        }
    }

    func testFreesTheSlotAfterACancellation() throws {
        let server = try GitHub("success", [Self.sourcePath: decrypter, "slot.txt": "free"])
        defer { server.close() }
        let operation = Operation()
        let slot = Atomic<String?>(nil)
        server.states.value = -1_000_000
        startThread("Test") {
            while server.states.value < -999_990 { Thread.sleep(forTimeInterval: 0.005) }
            slot.value = server.file("slot.txt")
            operation.cancel()
        }
        assertThrows(CancellationException.self) { try build(server, decrypterSource(), operation: operation) }
        XCTAssertEqual(slot.value, "reserved")
        XCTAssertEqual(server.file("slot.txt"), "free")
    }

    func testChangesTheSourcesLikeTheDesktopVersion() throws {
        let system = try decrypterSource(withSystem: true).apply(decrypter.replacingOccurrences(of: "\n", with: "\r\n"))
        XCTAssertEqual(Pattern("dump_queue_add_dir").findAll(system).count, 6)
        XCTAssertGreaterThanOrEqual(system.utf8Bytes.indexOf("authmgr_handle);\r\n    dump_queue_add_dir(sock, \"/\", 0);\r\n".utf8Bytes), 0)
        XCTAssertEqual(try decrypterSource(withSystem: true).apply(system), system)

        let titles = "float scale = stbtt_ScaleForPixelHeight(&fi, 40);\nint x = (w - total_w)/2, y = ascent + 10;\ndraw_text(img,w,h,e->d_name);"
        XCTAssertEqual(
            try AppTitleSource(fontSize: 72, place: .top).apply(titles),
            "float scale = stbtt_ScaleForPixelHeight(&fi, 72);\nint x = (w - total_w)/2, y = 10;\ndraw_text(img,w,h,e->d_name);")
        let left = try AppTitleSource(fontSize: 40, place: .left).apply(titles)
        XCTAssertTrue(left.hasSuffix("draw_text_left(img,w,h,e->d_name);"))
        XCTAssertTrue(try AppTitleSource(fontSize: 40, place: .right).apply(left).hasSuffix("draw_text_right(img,w,h,e->d_name);"))
        XCTAssertEqual(try AppTitleSource(fontSize: 40, place: .bottom).apply(left), titles)
    }

    func testReadsNamesOfRepositories() {
        for text in ["me/payloads", " https://github.com/me/payloads ", "https://www.github.com/me/payloads.git", "http://github.com/me/payloads/"] {
            XCTAssertEqual(PayloadRepository.parseName(text), "me/payloads", text)
        }
        for text in ["", "me", "me/", "/payloads", "me/pay loads", "https://example.com/me/payloads", "me/a/b", "-me/a"] {
            XCTAssertNil(PayloadRepository.parseName(text), text)
        }
        let repository = PayloadRepository(name: "me/payloads", branch: "main", token: "secret")
        XCTAssertEqual(String(describing: repository), "me/payloads (main)")
        var dumped = ""
        dump(repository, to: &dumped)
        XCTAssertFalse((dumped + String(reflecting: repository) + "\(PayloadBuild(repository: repository))").contains("secret"))
    }

    func testRestoresTheIconsOfApps() throws {
        let server = try TestFtpServer()
        defer { server.close() }
        let dds = try Expected.bytes("media/bc7.dds")
        let png = try DdsImage.decode(dds).toPng()
        server.put("/user/appmeta/PPSA00001/icon0.dds", dds)
        server.put("/user/appmeta/PPSA00001/icon0.png", [1, 2, 3])
        server.put("/user/appmeta/PPSA00002/icon0.dds", dds)
        server.put("/user/appmeta/PPSA00002/icon0.png", png)
        server.put("/user/appmeta/PPSA00003/icon0.dds", bytes(20))
        try use(ConsoleFtp.connect(server.address, Operation())) { console in
            let log = Atomic<[String]>([])
            let icons = try OriginalIcons.find(console, Operation())
            XCTAssertEqual(icons.count, 3)
            let result = try OriginalIcons.restore(console, icons, Operation { line in log.run { $0.append(line) } })
            XCTAssertEqual(result.message, "1 icon was restored. Restart the PS5 to see it. 1 icon could not be restored. See the log.")
            XCTAssertEqual(result.state, .warning)
            XCTAssertEqual(Array(log.value.prefix(2)), ["PPSA00001: restored", "PPSA00002: already restored"])
            XCTAssertEqual(server.data("/user/appmeta/PPSA00001/icon0.png"), png)
            XCTAssertEqual(try OriginalIcons.restore(console, Array(icons.prefix(2)), Operation()).message, "All icons are already the originals.")
        }
    }
}
