import XCTest
@testable import Core

final class UpdateBlockerTests: XCTestCase {
    private var server: TestFtpServer!
    private var folder: DiskFolder!
    private var cache: DiskFolder!
    private var backups: ConsoleBackups!
    private var operation: Core.Operation!
    private let log = Ps5Log()
    private let values = Ps5Samples.values
    private let titleId = "PPSA01650"

    override func setUpWithError() throws {
        server = try TestFtpServer()
        folder = try temporaryFolder()
        cache = try folder.subfolder("cache")
        backups = ConsoleBackups(root: DiskFolder(folder.path + "/backups"), cache: cache)
        operation = log.operation()
    }

    override func tearDown() { server.close() }

    func testChangesTextsLikeTheDesktopProgram() {
        values.compare("appinfo") { try UpdateBlocker.changeAppInfoJson($0) }
        values.compare("param") { try UpdateBlocker.changeParam(Array($0.utf8)).text() }
    }

    func testChangesDatabasesLikeTheDesktopProgram() throws {
        for name in ["appinfo", "appinfo.other"] { try Ps5Samples.compare(name, folder) { try UpdateBlocker.changeAppInfo($0, titleId, $1) } }
        try Ps5Samples.compare("app", folder) { try UpdateBlocker.changeApp($0, titleId, $1) }
        let file = try Ps5Samples.database("app", folder.path + "/other.db")
        XCTAssertEqual(
            userMessage { try ConsoleDatabase.change(file) { try UpdateBlocker.changeApp($0, "PPSA99999") { _ in } } },
            "app.db has no app information for PPSA99999. Check the title ID and that the app is installed."
        )
    }

    func testChecksTitleIds() {
        for text in ["PPSA01650", " ppsa01650 "] { XCTAssertNil(UpdateBlocker.checkTitleId(text)) }
        for text in ["", "PPSA0165", "PPSA016500", "PP5A01650", "PPSA0165O", "ÄPSA01650", "PPSA01650\nx", "PPSA0165\u{0660}"] {
            XCTAssertEqual(UpdateBlocker.checkTitleId(text), "A title ID has four letters and five digits, for example PPSA01650.", text)
        }
        XCTAssertFalse(UpdateBlocker.isTitleId("ppsa01650"))
        XCTAssertFalse(UpdateBlocker.isTitleId("PPSA01650\n"))
    }

    func testBlocksUpdatesOnTheConsoleAndRestoresTheOriginals() throws {
        let param = "{\n  \"contentVersion\": \"01.000.000\"\n}\n"
        let paramPath = "/user/appmeta/PPSA01650/param.json"
        let appInfo = try Ps5Samples.data("appinfo")
        let app = try Ps5Samples.data("app")
        server.put(UpdateBlocker.appInfoPath, appInfo).put(UpdateBlocker.appPath, app).put(paramPath, param)
        let done = try UpdateBlocker.block(server.address, titleId, Set(BlockedFile.allCases), backups, operation)
        XCTAssertEqual(done.message, "Updates for PPSA01650 are blocked. Restart the PS5 now: press the PS button, choose Power and Restart PS5.")
        XCTAssertEqual(server.data(paramPath), try UpdateBlocker.changeParam(Array(param.utf8)))
        XCTAssertTrue(log.lines.contains("/system_data/priv/appmeta/PPSA01650/param.json does not exist and is left out."))
        for (name, path) in [("appinfo", UpdateBlocker.appInfoPath), ("app", UpdateBlocker.appPath)] {
            try folder.put("result.db", XCTUnwrap(server.data(path)))
            XCTAssertEqual(try Ps5Samples.rows(folder.path + "/result.db"), values["db.\(name).rows"])
        }
        XCTAssertEqual(done.backup.files.map(\.name), ["appinfo.db", "app.db", "user/param.json"])
        let listed = backups.list(UpdateBlocker.toolId)
        XCTAssertEqual(listed.map(\.title), [done.backup.title])
        XCTAssertEqual(done.backup.reason, "updates of PPSA01650 blocked")
        XCTAssertTrue(UpdateBlocker.restoreQuestion(done.backup, "console").hasSuffix("Are the Settings open on the PS5 now?"))

        XCTAssertEqual(try UpdateBlocker.restore(server.address, listed[0], operation), "The original files are back on the PS5. Restart the PS5 now: press the PS button, choose Power and Restart PS5.")
        XCTAssertEqual(server.data(UpdateBlocker.appInfoPath), appInfo)
        XCTAssertEqual(server.data(UpdateBlocker.appPath), app)
        XCTAssertEqual(server.text(paramPath), param)
        XCTAssertEqual(cache.entryNames, [])
    }

    func testWritesNothingWhenOneFileDoesNotFit() throws {
        let appInfo = try Ps5Samples.data("appinfo")
        server.put(UpdateBlocker.appInfoPath, appInfo).put(UpdateBlocker.appPath, String(repeating: "no database at all, only a text which is long enough", count: 20))
        func message(_ files: Set<BlockedFile>) -> String { userMessage { try UpdateBlocker.block(server.address, titleId, files, backups, operation) } }
        XCTAssertEqual(message(Set(BlockedFile.allCases)), "app.db: This is not an SQLite database.")
        XCTAssertEqual(message([.appInfo, .param]), "The console has no param.json for PPSA01650. Check the title ID.")
        XCTAssertEqual(message([]), "Choose at least one file to change.")
        XCTAssertEqual(server.data(UpdateBlocker.appInfoPath), appInfo)
        XCTAssertFalse(server.commands.contains { $0.hasPrefix("STOR") })
        XCTAssertEqual(cache.entryNames, [])
    }

    func testChangesTheFilesOfAFolder() throws {
        let files = try folder.subfolder("files")
        let app = try Ps5Samples.data("app")
        try files.put("App.db", app)
        try files.put("app.db-shm", "memory")
        try files.put("param.json", "{}")
        let message = try UpdateBlocker.blockInFolder(files, titleId, Set(BlockedFile.allCases), cache, operation)
        let backup = try XCTUnwrap(files.list().first { $0 is StorageFolder } as? DiskFolder)
        XCTAssertEqual(message, "Updates for PPSA01650 are blocked in the files. The originals are in \(backup.name).")
        XCTAssertTrue(Pattern("Backup \\d{4}-\\d\\d-\\d\\d \\d\\d-\\d\\d-\\d\\d").matches(backup.name), backup.name)
        XCTAssertEqual(try backup.fileAt("App.db")?.readAll(), app)
        XCTAssertEqual(try backup.text("param.json"), "{}")
        XCTAssertEqual(try files.text("param.json"), "{\"contentVersion\":\"99.999.999\",\"versionFileUri\":\"http://127.0.0.2\"}")
        XCTAssertEqual(try Ps5Samples.rows(files.path + "/App.db"), values["db.app.rows"])
        XCTAssertEqual(files.entryNames, ["App.db", "param.json", backup.name])
        XCTAssertTrue(log.lines.contains("appinfo.db is not in the folder and is left out."))
        XCTAssertEqual(cache.entryNames, [])

        let empty = try folder.subfolder("empty")
        let error = userMessage { try UpdateBlocker.blockInFolder(empty, titleId, [.app], cache, operation) }
        XCTAssertTrue(error.hasPrefix("There is no appinfo.db, app.db or param.json in "), error)
        XCTAssertEqual(empty.entryNames, [])
    }

    func testTakesOverTheJournalOfAFileInAFolder() throws {
        let files = try folder.subfolder("files")
        let (data, journal) = try TestDatabase.withJournal(folder.path + "/source.db", [], values.lines("db.appinfo.sql"))
        try files.put("appinfo.db", data)
        try files.put("appinfo.db-wal", journal)
        _ = try UpdateBlocker.blockInFolder(files, titleId, [.appInfo], cache, operation)
        let backup = try XCTUnwrap(files.list().first { $0 is StorageFolder } as? DiskFolder)
        XCTAssertEqual(backup.entryNames, ["appinfo.db", "appinfo.db-wal"])
        XCTAssertEqual(files.entryNames, ["appinfo.db", backup.name])
        XCTAssertEqual(try Ps5Samples.rows(files.path + "/appinfo.db"), values["db.appinfo.rows"])
    }
}
