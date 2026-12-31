import XCTest
@testable import Core

final class Ps3RemoteTests: XCTestCase {
    private let operation = Operation()
    private let files: [String: [UInt8]] = [
        "/dev_hdd0/PS3ISO/Game.iso": noise(300_000, seed: 1),
        "/dev_hdd0/PS3ISO/Split.iso.0": noise(5000, seed: 2),
        "/dev_hdd0/PS3ISO/Split.iso.1": noise(400, seed: 3),
        "/dev_hdd0/PS3ISO/Split 2.iso.0": noise(10, seed: 4),
        "/dev_hdd0/PSXISO/A & B.bin": noise(7000, seed: 5),
        "/dev_hdd0/PSXISO/A & B.CUE": "sheet".utf8Bytes,
        "/dev_hdd0/PSXISO/A & B.png": bytes(3),
        "/dev_hdd0/GAMES/Folder/PS3_GAME/a#1.dat": noise(100_000, seed: 6),
        "/dev_hdd0/GAMES/Folder/PS3_GAME/deep/b.dat": [],
        "/dev_hdd0/GAMES/Folder/c.dat": noise(50, seed: 7),
    ]
    private var ftp: TestFtpServer!
    private var web: TestHttpServer!
    private var target: DiskFolder!

    override func setUpWithError() throws {
        target = try temporaryFolder()
        ftp = try TestFtpServer()
        for (path, data) in files { _ = ftp.put(path, data) }
        web = try TestHttpServer { [files] request in
            let path = WebManPath.unescape(request.path)
            if let file = files[path] { return TestAnswer(status: 200, body: file, type: "application/octet-stream") }
            if path == "/" { return TestAnswer(200, "webMAN MOD") }
            let children = files.keys.filter { $0.hasPrefix(path) }.map { String($0.dropFirst(path.count)) }.sorted()
            if children.isEmpty || !path.hasSuffix("/") { return TestAnswer(404) }
            let entries = children.map { (name: $0.substringBefore("/"), isFolder: $0.contains("/")) }.distinctBy(\.name)
            let rows = entries.map { entry in
                let size = entry.isFolder ? "&lt;dir>" : "<label title=\"\(files[path + entry.name]!.count) Byte\">0 KB</label>"
                let label = entry.name.replacingOccurrences(of: "&", with: "&amp;")
                return "<tr><td><a class=\"w\" href=\"\(WebManPath.escape(path + entry.name))\">\(label)</a> <td> \(size)<td> 1-Jan-2024 10:11<td>"
            }
            return TestAnswer(200, rows.joined(separator: "\n"))
        }
    }

    override func tearDown() {
        ftp.close()
        web.close()
    }

    private func remote(_ path: String, isFolder: Bool = false) -> Ps3RemoteFile {
        Ps3RemoteFile(
            name: path.substringAfterLast("/"), path: path, webPath: WebManPath.escape(path), isFolder: isFolder, size: files[path]?.count ?? 0,
            serverPath: path.removePrefix("/dev_hdd0").utf8Bytes)
    }

    /// A port that nobody uses.
    private func closedPort() throws -> Int { try use(TcpServer(port: 0)) { $0.port } }

    /// FTP, webMAN MOD without FTP, and a server on this device.
    private func connections(_ block: (String, Ps3Remote) throws -> Void) throws {
        try block("FTP", Ps3Remote(address: ftp.address, webPort: web.port))
        let closed = FtpAddress(host: "127.0.0.1", port: try closedPort())
        try block("webMAN", Ps3Remote(address: closed, webPort: web.port))
        let shared = try temporaryFolder()
        for (path, data) in files { try shared.testFile(path.removePrefix("/dev_hdd0/"), data) }
        try use(NetServer.start(NetServerOptions(share: NetServerShare(folder: shared), port: 0))) { server in
            try block("server", Ps3Remote(address: closed, webPort: web.port, server: WebManServer(name: "net0", host: "127.0.0.1", port: server.port)))
        }
    }

    private func text(_ folder: StorageFolder) throws -> [String] {
        try XCTUnwrap(folder as? DiskFolder).testTree().compactMap { path, file in file.map { "\(path) \($0.size)" } }.sorted()
    }

    func testListsAndReadsFilesOverAllKindsOfConnections() throws {
        try connections { name, remote in
            try use(remote.open(operation)) { source in
                let list = try XCTUnwrap(source.list(self.remote("/dev_hdd0/PSXISO", isFolder: true), operation))
                XCTAssertEqual(list.map(\.name).sorted(), ["A & B.CUE", "A & B.bin", "A & B.png"], name)
                let image = try XCTUnwrap(list.first { $0.name == "A & B.bin" })
                XCTAssertEqual(image.size, 7000, name)
                XCTAssertEqual(try source.read(image, 10_000, operation), files["/dev_hdd0/PSXISO/A & B.bin"], name)
                XCTAssertNil(try source.read(image, 100, operation), name)
                let game = self.remote("/dev_hdd0/PS3ISO/Game.iso")
                let start = try XCTUnwrap(source.openStart(game, 200_000, operation))
                XCTAssertEqual(try start.readAt(100_000, 50_000), files[game.path]?.part(100_000, 50_000), name)
                start.close()
                let content = try XCTUnwrap(source.open(game, operation))
                XCTAssertEqual(content.length, 300_000, name)
                XCTAssertEqual(try content.stream.readAll(), files[game.path], name)
                content.close()
                XCTAssertEqual(source.hasFastFiles, name == "server", name)
                XCTAssertEqual(try source.sizeOf(self.remote("/dev_hdd0/GAMES", isFolder: true), operation), name == "webMAN" ? 0 : 100_050, name)
            }
            XCTAssertEqual(try remote.read(self.remote("/dev_hdd0/PSXISO", isFolder: true).child("A & B.CUE"), 100, operation)?.text(), "sheet", name)
        }
    }

    func testDownloadsFilesWithEverythingThatBelongsToThem() throws {
        try connections { name, remote in
            let place = try target.folder(name)
            XCTAssertEqual(try remote.download(self.remote("/dev_hdd0/PS3ISO/Game.iso"), place, operation).name, "Game.iso")
            XCTAssertEqual(try remote.download(self.remote("/dev_hdd0/PS3ISO/Split.iso.0"), place, operation).name, "Split.iso.0")
            XCTAssertEqual(try remote.download(self.remote("/dev_hdd0/PSXISO/A & B.bin"), place, operation).name, "A & B.bin")
            XCTAssertEqual(try remote.download(self.remote("/dev_hdd0/GAMES/Folder", isFolder: true), place, operation).name, "Folder")
            XCTAssertEqual(
                try text(place),
                [
                    "A & B.CUE 5", "A & B.bin 7000", "Folder/PS3_GAME/a#1.dat 100000", "Folder/PS3_GAME/deep/b.dat 0", "Folder/c.dat 50", "Game.iso 300000",
                    "Split.iso.0 5000", "Split.iso.1 400",
                ], name)
            for (path, copy) in [("PS3ISO/Game.iso", "Game.iso"), ("PS3ISO/Split.iso.0", "Split.iso.0"), ("GAMES/Folder/PS3_GAME/a#1.dat", "Folder/PS3_GAME/a#1.dat")] {
                XCTAssertEqual(try place.fileAt(copy)?.readAll(), files["/dev_hdd0/" + path], "\(name) \(copy)")
            }
        }
    }

    func testReportsMissingFilesAndLeavesNothingBehind() throws {
        try connections { name, remote in
            let place = try target.folder(name)
            XCTAssertFalse(userMessage { try remote.download(self.remote("/dev_hdd0/PS3ISO/None.iso"), place, operation) }.isEmpty, name)
            XCTAssertEqual(try text(place), [], name)
            XCTAssertNil(try remote.read(self.remote("/dev_hdd0/PS3ISO/None.iso"), 100, operation), name)
        }
    }

    func testExplainsWhenNothingAnswers() throws {
        let closed = try closedPort()
        assertThrows(UserException.self) { try Ps3Remote(address: FtpAddress(host: "127.0.0.1", port: closed), webPort: closed).open(self.operation) }
        // A server that this device cannot reach is read through the console.
        let server = WebManServer(name: "net0", host: "127.0.0.1", port: closed)
        try use(Ps3Remote(address: ftp.address, webPort: web.port, server: server).open(operation)) { XCTAssertFalse($0.hasFastFiles) }
        XCTAssertEqual(userMessage { try NetIsoClient.connect("127.0.0.1", closed, operation) }, "No connection to the ps3netsrv server 127.0.0.1:\(closed).")
    }

    func testCancellingEndsDownload() throws {
        try use(TcpServer(port: 0)) { silent in
            let job = Operation()
            startThread("cancel") {
                Thread.sleep(forTimeInterval: 0.3)
                job.cancel()
            }
            let start = uptime
            let remote = Ps3Remote(address: ftp.address, webPort: silent.port, server: WebManServer(name: "net0", host: "127.0.0.1", port: silent.port))
            assertThrows(CancellationException.self) { try remote.download(self.remote("/dev_hdd0/PS3ISO/Game.iso"), self.target, job) }
            XCTAssertLessThan(uptime - start, 3000)
        }
    }

    func testKnowsWhichFilesBelongTogether() {
        let samples = [
            ("a.iso", "A.ISO", true), ("a.iso", "a.cue", false), ("a.bin", "a.cue", true), ("a.img", "a.sub", true), ("a.mdf", "a.mds", true), ("a.bin", "b.cue", false),
            ("a.iso.0", "a.iso.1", true), ("a.iso.0", "a.iso", false), ("a.iso.0", "b.iso.1", false), ("a.66600", "a.66601", true),
        ]
        for (backup, file, isPart) in samples { XCTAssertEqual(Ps3Remote.belongsTo(backup, file), isPart, "\(backup) \(file)") }
    }
}
