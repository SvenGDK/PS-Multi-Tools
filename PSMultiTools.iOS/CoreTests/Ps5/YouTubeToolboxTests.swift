import XCTest
@testable import Core

/// Release pages in memory: the version and the file of every project.
private final class ReleasePages: ReleaseSource {
    var files: [String: (version: String, data: [UInt8])] = [
        "itsPLK/ps5-y2jb-autoloader": ("v1.2", Array("autoloader".utf8)),
        "Gezine/Y2JB": ("v3", archive([("readme.txt", "text"), ("download0.dat", "y2jb")])),
        "etaHEN/etaHEN": ("2.5B", Array("etahen".utf8)),
    ]
    /// Fails with this error when the newest version is looked up.
    var problem: Error?

    func find(_ repo: String, _ asset: String, _ operation: Core.Operation) throws -> ReleaseFile? {
        if let problem { throw problem }
        return files[repo].map { ReleaseFile(name: asset.replacingOccurrences(of: "*", with: "x"), url: "https://example.org/" + repo, version: $0.version) }
    }

    func load(_ file: ReleaseFile, _ folder: StorageFolder, _ name: String, _ operation: Core.Operation) throws -> StorageFile {
        try folder.write(name, XCTUnwrap(files[file.url.removePrefix("https://example.org/")]).data)
    }

    /// A ZIP archive whose files are not packed.
    private static func archive(_ files: [(name: String, text: String)]) -> [UInt8] {
        var data: [UInt8] = []
        var list: [UInt8] = []
        for (name, text) in files {
            let content = Array(text.utf8)
            var values = bytes(26)
            values.putU16le(0, 20)
            values.putI32le(10, crc32(content))
            values.putI32le(14, content.count)
            values.putI32le(18, content.count)
            values.putU16le(22, name.utf8.count)
            var place = bytes(14)
            place.putI32le(10, data.count)
            list += [0x50, 0x4B, 1, 2, 20, 0] + values + place + Array(name.utf8)
            data += [0x50, 0x4B, 3, 4] + values + Array(name.utf8) + content
        }
        var end = bytes(18)
        end.putU16le(4, files.count)
        end.putU16le(6, files.count)
        end.putI32le(8, list.count)
        end.putI32le(12, data.count)
        return data + list + [0x50, 0x4B, 5, 6] + end
    }
}

final class YouTubeToolboxTests: XCTestCase {
    private static let host = "127.0.0.1"
    private let releases = ReleasePages()
    private let log = Ps5Log()
    private var folder: DiskFolder!
    private var toolbox: YouTubeToolbox!
    private var operation: Core.Operation!

    override func setUpWithError() throws {
        folder = try temporaryFolder()
        toolbox = try YouTubeToolbox(store: PayloadStore(root: folder.subfolder("store"), source: releases), releases: releases)
        operation = log.operation()
    }

    func testReplacesTheDataFileOfTheApp() throws {
        let server = try TestFtpServer()
        defer { server.close() }
        let remote = "/user/download/PPSA01650/download0.dat"
        server.put("/user/appmeta/PPSA01650/icon0.png", "icon").put(remote, "old")
        @discardableResult
        func replace(_ source: YouTubeData, own: StorageFile? = nil, id: String = " ppsa01650 ") throws -> String { try toolbox.replaceData(source, own, id, server.address, operation) }

        XCTAssertEqual(try replace(.autoloader), "download0.dat was replaced. Start YouTube on the PS5.")
        XCTAssertEqual(server.text(remote), "autoloader")
        XCTAssertTrue(log.lines.contains("/user/download/PPSA01650/download0.dat was replaced."))
        try replace(.y2jb)
        XCTAssertEqual(server.text(remote), "y2jb")
        let own = [UInt8](repeating: 7, count: 300_000)
        try replace(.ownFile, own: folder.put("own.dat", own))
        XCTAssertEqual(server.data(remote), own)

        XCTAssertEqual(userMessage { try replace(.ownFile) }, "Choose a file.")
        XCTAssertEqual(userMessage { try replace(.autoloader, id: "PPSA99999") }, "The app PPSA99999 is not installed on the PS5. Check the title ID, or install YouTube first.")
        XCTAssertFalse(userMessage { try replace(.autoloader, id: "../x") }.isEmpty)
        XCTAssertEqual(Set(server.paths.filter { $0.hasPrefix("/user/download/") }.map { $0.components(separatedBy: "/")[3] }), ["PPSA01650"])
        XCTAssertEqual(toolbox.replaceQuestion("PPSA01650", "console"), "The data file of PPSA01650 on the PS5 at console will be replaced. YouTube must be closed.")

        // The app gets its folder for data only when it has been started once.
        server.put("/user/appmeta/PPSA01651/icon0.png", "icon")
        try replace(.autoloader, id: "PPSA01651")
        XCTAssertEqual(server.text("/user/download/PPSA01651/download0.dat"), "autoloader")
    }

    func testSavesTheUpdateToADrive() throws {
        let drive = try folder.subfolder("drive")
        XCTAssertNil(try toolbox.saveQuestion(drive))
        let (message, file) = try toolbox.saveUpdate(drive, operation)
        XCTAssertEqual(message, "y2jb_update.zip v1.2 was saved.")
        XCTAssertEqual(file.name, "y2jb_update.zip")
        XCTAssertEqual(try drive.text("y2jb_update.zip"), "autoloader")
        XCTAssertEqual(try toolbox.saveQuestion(drive), "\(file.location) already exists.")
        releases.files["itsPLK/ps5-y2jb-autoloader"] = nil
        XCTAssertEqual(userMessage { try toolbox.saveUpdate(drive, operation) }, "The project has no y2jb_update.zip at the moment.")
        releases.problem = IOException("no internet")
        assertThrows(IOException.self) { try toolbox.saveUpdate(drive, operation) }
    }

    func testLetsTheConsoleInstallTheApp() throws {
        let answer = Atomic("SUCCESS: started")
        let console = try TestHttpServer { _ in TestAnswer(200, answer.value) }
        defer { console.close() }
        let address = try YouTubeToolbox.packageAddress("", "http://server:8080/")
        XCTAssertEqual(address, "http://server:8080/ps5/hb/UP4381-PPSA01650_00-YOUTUBESIEA00000.pkg")
        XCTAssertEqual(try toolbox.reinstall(address, " 127.0.0.1 ", operation, port: console.port), "The PS5 is installing YouTube. The download list of the console shows the progress.")
        let request = try XCTUnwrap(console.requests.last { $0.method == "POST" })
        XCTAssertEqual(request.path, "/upload")
        XCTAssertTrue(request.text.contains("name=\"url\"") && request.text.contains(address), request.text)
        answer.value = "ERROR: no space"
        XCTAssertFalse(userMessage { try toolbox.reinstall(address, Self.host, operation, port: console.port) }.isEmpty)

        XCTAssertEqual(try YouTubeToolbox.packageAddress(" https://a/b.pkg ", "http://server"), "https://a/b.pkg")
        for server in [nil, ""] { XCTAssertEqual(userMessage { try YouTubeToolbox.packageAddress(" ", server) }, "Enter the address of the YouTube package.") }
        XCTAssertEqual(userMessage { try YouTubeToolbox.packageAddress("ftp://a/b.pkg", nil) }, "Enter an address that starts with http:// or https://.")
        XCTAssertEqual(toolbox.reinstallQuestion("console"), "The PS5 at console will download and install the YouTube package.")
        XCTAssertNotEqual(YouTubeToolbox.packageHelp(""), YouTubeToolbox.packageHelp("http://server"))
    }

    func testSendsPayloadsToTheLoader() throws {
        let server = try TestTcpServer.receiver()
        defer { server.close() }
        XCTAssertEqual(try toolbox.sendEtaHen(Self.host, server.port, operation), "etaHEN-x.bin was sent to port \(server.port).")
        XCTAssertEqual(try toolbox.send(folder.put("own.elf", "own"), Self.host, server.port, operation), "own.elf was sent to port \(server.port).")
        XCTAssertEqual(server.awaitReceived(2).map { $0.text() }, ["etahen", "own"])
    }

    func testHasTextsForEverything() {
        for task in YouTubeTask.allCases { XCTAssertFalse([task.label, task.help, task.button, task.jobName].contains(""), "\(task)") }
        for data in YouTubeData.allCases { XCTAssertFalse(data.label.isEmpty) }
        XCTAssertEqual(YouTubeTask.sendLapse.jobName, "Send Lapse")
        XCTAssertFalse(YouTubeToolbox.loaderNote.isEmpty || YouTubeToolbox.updateNote.isEmpty)
    }
}
