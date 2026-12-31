import XCTest
@testable import Core

final class ConsoleBackupTests: XCTestCase {
    private var temporary: DiskFolder!
    private var root: DiskFolder!
    private var backups: ConsoleBackups!

    override func setUpWithError() throws {
        temporary = try temporaryFolder()
        root = DiskFolder(temporary.path + "/backups")
        backups = ConsoleBackups(root: root, cache: temporary)
    }

    func testReadsABackupOfTheDesktopProgramAndWritesTheSameForm() throws {
        let values = try TestValues("ps5/reference.txt")
        try FolderWriter(root).write(values["backup.folder"] + "/backup.json", values["backup.json"].utf8Bytes)
        let found = backups.list("ps5.test")
        XCTAssertEqual(found.count, 1)
        let backup = try XCTUnwrap(found.first)
        XCTAssertEqual(backup.host, "192.168.1.20")
        XCTAssertEqual(backup.reason, "a \"test\" ä")
        XCTAssertEqual(backup.files, [
            BackupFile(name: "user/param.json", remotePath: "/user/appmeta/PPSA01650/param.json"),
            BackupFile(name: "app.db", remotePath: "/system_data/priv/mms/app.db", isDatabase: true),
        ])
        // The text of the file is "2026-12-29T10:20:39.7585246+01:00".
        let text = try XCTUnwrap(Pattern("\"date\": \"(.*?)\"").find(values["backup.json"]))[1]
        let format = ISO8601DateFormatter()
        let seconds = try XCTUnwrap(format.date(from: String(text.prefix(19)) + text.suffix(6)))
        let fraction = try XCTUnwrap(Double("0." + text.substringAfter(".").prefix(7)))
        XCTAssertEqual(backup.date.timeIntervalSince(seconds), fraction, accuracy: 0.000_001)

        let own = try backups.create(backup.host, backup.tool, backup.reason)
        try own.add("user/param.json", "/user/appmeta/PPSA01650/param.json", Array("{}".utf8))
        try own.register("app.db", "/system_data/priv/mms/app.db", true)
        let written = try XCTUnwrap(own.folder.fileAt("backup.json")).readAll().text()
        func withoutDate(_ json: String) throws -> Json { try JsonText.parse(Pattern("\"date\": \".*?\"").replace(json, with: "\"date\": \"\"")) }
        XCTAssertEqual(try withoutDate(written), try withoutDate(values["backup.json"]))
        XCTAssertTrue(Pattern("PS5 192\\.168\\.1\\.20/\\d{4}-\\d\\d-\\d\\d \\d\\d-\\d\\d-\\d\\d$").isIn(own.folder.location), own.folder.location)
        // The own date can be read again.
        XCTAssertEqual(try XCTUnwrap(backups.list("ps5.test").first).date.timeIntervalSince1970, own.date.timeIntervalSince1970, accuracy: 0.002)
    }

    func testListsTheBackupsOfATool() throws {
        XCTAssertTrue(backups.list("a").isEmpty)
        XCTAssertEqual(ConsoleBackups.helpFor([]), "There is no backup yet. One is made before every change.")
        let first = try backups.create("one", "a", "first")
        try first.add("x", "/x", bytes(1))
        Thread.sleep(forTimeInterval: 0.005)
        let second = try backups.create("one", "a", "second")
        try second.add("x", "/x", bytes(1))
        XCTAssertNotEqual(first.folder.location, second.folder.location)
        try backups.create("two", "b", "other tool").add("x", "/x", bytes(1))
        XCTAssertNil(try backups.create("two", "a", "empty").find("x"))
        let file = "\"files\":[{\"name\":\"x\",\"remotePath\":\"/x\"}]"
        let damaged = [
            "", "{", "[]", "{\"tool\":\"a\",\"date\":\"yesterday\",\(file)}", "{\"tool\":\"a\",\"date\":\"2026-01-01T00:00:00\",\"files\":[1,{}]}",
            "{\"tool\":\"a\",\"date\":\"2026-02-30T00:00:00Z\",\(file)}",
        ]
        for (i, text) in damaged.enumerated() { try FolderWriter(root).write("PS5 two/\(i)/backup.json", Array(text.utf8)) }
        let found = backups.list("a")
        XCTAssertEqual(found.map(\.reason), ["second", "first"])
        XCTAssertTrue(found[0].title.hasSuffix(", second"))
        XCTAssertTrue(found[0].label.hasSuffix(", second (one)"))
        XCTAssertEqual(ConsoleBackups.helpFor(found), "The original files from before the change.")
    }

    func testReadsTimesWithAndWithoutZone() throws {
        for (i, time) in ["2026-01-02T03:04:05Z", "2026-01-02T04:04:05+01:00", "2026-01-01T21:34:05.000-05:30", "2026-01-02T03:04:05.0000000+00:00"].enumerated() {
            let text = "{\"tool\":\"zone\",\"date\":\"\(time)\",\"files\":[{\"name\":\"x\",\"remotePath\":\"/x\"}]}"
            try FolderWriter(root).write("PS5 a/\(i)/backup.json", Array(text.utf8))
        }
        XCTAssertEqual(backups.list("zone").map { $0.date.timeIntervalSince1970 }, [1_767_323_045, 1_767_323_045, 1_767_323_045, 1_767_323_045])
        let text = "{\"tool\":\"local\",\"date\":\"2026-01-02T03:04\",\"files\":[{\"name\":\"x\",\"remotePath\":\"/x\"}]}"
        try FolderWriter(root).write("PS5 a/local/backup.json", Array(text.utf8))
        let local = Calendar(identifier: .gregorian).date(from: DateComponents(year: 2026, month: 1, day: 2, hour: 3, minute: 4))
        XCTAssertEqual(backups.list("local").first?.date, local)
    }

    func testWritesFilesBackToTheConsole() throws {
        let operation = Operation()
        let backup = try backups.create("console", "a", "test")
        try backup.add("user/param.json", "/user/param.json", Array("old 1".utf8))
        try backup.add("system/param.json", "/system/param.json", Array("old 2".utf8))
        try backup.add("system/param.json", "/system/param.json", Array("old 3".utf8))
        XCTAssertEqual(backup.files.count, 2)
        let server = try TestFtpServer()
        defer { server.close() }
        server.put("/user/param.json", "new").put("/system/param.json", "new")
        try use(ConsoleFtp.connect(server.address, operation)) { ftp in
            try backup.restore(ftp, operation)
            XCTAssertEqual(server.text("/user/param.json"), "old 1")
            XCTAssertEqual(server.text("/system/param.json"), "old 3")

            server.put("/user/param.json", "new")
            try XCTUnwrap(backup.find("system/param.json")).delete()
            XCTAssertEqual(userMessage { try backup.restore(ftp, operation) }, "The backup is incomplete: \(backup.folder.location)/system/param.json is missing.")
            XCTAssertEqual(server.text("/user/param.json"), "new")
        }
    }

    func testFindsNothingOutsideOfItsFolder() throws {
        let backup = try backups.create("console", "a", "test")
        try temporary.write("secret", Array("x".utf8))
        for name in ["../../../secret", "/secret", "C:/secret", ".."] {
            let found = Result { try backup.find(name) }
            switch found {
            case let .success(file): XCTAssertNil(file, name)
            case let .failure(error): XCTAssertTrue(error is UserException, name)
            }
        }
    }

    func testDoesNotCreateAFolderToLookForBackups() {
        let asked = Atomic<[Bool]>([])
        let lazy = ConsoleBackups(cache: temporary) { isNeeded in
            asked.run { $0.append(isNeeded) }
            return isNeeded ? self.root : nil
        }
        XCTAssertTrue(lazy.list("a").isEmpty)
        XCTAssertNoThrow(try lazy.create("one", "a", "b"))
        XCTAssertEqual(asked.value, [false, true])
        XCTAssertTrue(ConsoleBackups(cache: temporary) { _ in throw UserException("no access") }.list("a").isEmpty)
    }
}
