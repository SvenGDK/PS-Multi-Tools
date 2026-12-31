import XCTest
@testable import Core

final class ConsoleDatabaseTests: XCTestCase {
    private static let path = "/a/app.db"
    private var path: String { Self.path }
    private var server: TestFtpServer!
    private var folder: DiskFolder!
    private var cache: DiskFolder!
    private var backups: ConsoleBackups!
    private var ftp: ConsoleFtp!
    private var operation: Core.Operation!
    private let log = Ps5Log()

    override func setUpWithError() throws {
        server = try TestFtpServer()
        folder = try temporaryFolder()
        cache = try folder.subfolder("cache")
        backups = ConsoleBackups(root: DiskFolder(folder.path + "/backups"), cache: cache)
        operation = log.operation()
        ftp = try ConsoleFtp.connect(server.address, operation)
    }

    override func tearDown() {
        ftp.close()
        server.close()
    }

    /// A database with some pages.
    private func sample(rows: Int = 200) throws -> [UInt8] {
        let file = folder.path + "/sample.db"
        defer { try? FileManager.default.removeItem(atPath: file) }
        try TestDatabase.create(
            file, "CREATE TABLE a (id INTEGER PRIMARY KEY, text)",
            "WITH RECURSIVE n(i) AS (SELECT 1 UNION ALL SELECT i + 1 FROM n WHERE i < \(rows)) INSERT INTO a SELECT i, 'text ' || i || hex(zeroblob(40)) FROM n"
        )
        return try DiskFile(file).readAll()
    }

    /// A database whose last changes are only in its journal, as on a running console.
    private func sampleWithJournal() throws -> (data: [UInt8], journal: [UInt8]) {
        try TestDatabase.withJournal(folder.path + "/journal.db", ["CREATE TABLE a (id INTEGER PRIMARY KEY, text)"], ["INSERT INTO a VALUES (1, 'only in the journal')"])
    }

    private func texts(_ database: SqlDatabase) throws -> [String] { try database.query("SELECT text FROM a ORDER BY id") { $0.text(0) ?? "null" } }

    private func textsOnConsole(_ path: String = ConsoleDatabaseTests.path) throws -> [String]? { try ConsoleDatabase.readFrom(ftp, path, cache, operation, texts) }

    private func newBackup() throws -> ConsoleBackup { try backups.create("console", "tool", "test") }

    private func download() throws -> ConsoleDatabase { try ConsoleDatabase.download(ftp, path, newBackup(), operation) }

    private func addRow(_ database: ConsoleDatabase) throws { try database.change { try $0.execute("INSERT INTO a VALUES (?, ?)", 1000, "new") } }

    func testChangesAFileOnTheConsoleAndKeepsTheOriginal() throws {
        let original = try sample()
        server.put(path, original)
        let backup = try newBackup()
        try use(ConsoleDatabase.download(ftp, path, backup, operation)) { database in
            XCTAssertEqual(try database.read(texts).count, 200)
            try addRow(database)
            XCTAssertEqual(server.data(path), original)
            try database.upload(ftp, operation)
        }
        XCTAssertEqual(try backup.find("app.db")?.readAll(), original)
        XCTAssertEqual(backup.files, [BackupFile(name: "app.db", remotePath: path, isDatabase: true)])
        XCTAssertEqual(try textsOnConsole()?.last, "new")
        XCTAssertEqual(server.paths, ["/a", "/a/app.db"])
        XCTAssertEqual(cache.entryNames, [])
        XCTAssertEqual(log.lines, ["The original was saved in \(backup.folder.location) (app.db).", "app.db was written to the console and checked."])
        // The trial comes before the file in use is touched.
        XCTAssertEqual(server.commands.filter { $0.hasPrefix("STOR") || $0.hasPrefix("DELE") }, ["STOR \(path).psmt", "DELE \(path).psmt", "STOR \(path)"])
    }

    func testTakesOverTheChangesInTheJournal() throws {
        let (data, journal) = try sampleWithJournal()
        server.put(path, data).put(path + "-wal", journal).put(path + "-shm", bytes(100)).put("/a/app.db2", "other")
        XCTAssertEqual(try textsOnConsole(), ["only in the journal"])
        let backup = try newBackup()
        try use(ConsoleDatabase.download(ftp, path, backup, operation)) { database in
            try addRow(database)
            try database.upload(ftp, operation)
        }
        // The journal of the old file does not fit the new one.
        XCTAssertEqual(server.paths, ["/a", "/a/app.db", "/a/app.db2"])
        XCTAssertEqual(try textsOnConsole(), ["only in the journal", "new"])
        XCTAssertEqual(try backup.find("app.db-wal")?.readAll(), journal)
        // The console expects the kind of journal that it had.
        XCTAssertEqual(server.data(path)?.part(18, 2), [2, 2])

        // The backup has the journal, too, so its last changes come back.
        try backup.restore(ftp, operation)
        XCTAssertEqual(try textsOnConsole(), ["only in the journal"])
        XCTAssertEqual(cache.entryNames, [])
    }

    func testKeepsTheFormOfTheFile() throws {
        let home = try folder.subfolder("form")
        let file = home.path + "/mode.db"
        try home.put("mode.db", sampleWithJournal().data)
        try ConsoleDatabase.change(file) { try $0.execute("INSERT INTO a VALUES (1, 'x')") }
        XCTAssertEqual(try DiskFile(file).readAll().part(18, 2), [2, 2])
        XCTAssertEqual(try ConsoleDatabase.read(file, texts), ["x"])
        // SQLite of Apple leaves two more files behind when nobody takes them away.
        XCTAssertEqual(home.entryNames, ["mode.db"])

        try home.put("other.db", sample())
        try ConsoleDatabase.change(home.path + "/other.db") { try $0.execute("DELETE FROM a") }
        XCTAssertEqual(try DiskFile(home.path + "/other.db").readAll().part(18, 2), [1, 1])

        // Consoles have files with other sizes of a page.
        let small = home.path + "/small.db"
        try TestDatabase.create(small, "PRAGMA page_size = 1024", "CREATE TABLE a (id INTEGER PRIMARY KEY, text)", "INSERT INTO a VALUES (1, 'x')")
        let before = try DiskFile(small).readAll().part(0, 100)
        try ConsoleDatabase.change(small) { try $0.execute("UPDATE a SET text = 'y'") }
        let after = try DiskFile(small).readAll().part(0, 100)
        XCTAssertEqual(after.u16be(16), 1024)
        // Behind the size of a page come the kind of journal and the free bytes of a page, at 52 the setting for free pages, at 56 the character set.
        XCTAssertEqual(after.part(16, 8), before.part(16, 8))
        XCTAssertEqual(after.part(44, 24), before.part(44, 24))
        XCTAssertEqual(home.entryNames, ["mode.db", "other.db", "small.db"])
    }

    func testRunsTriggersLikeTheConsole() throws {
        let file = folder.path + "/trigger.db"
        try TestDatabase.create(
            file, "CREATE TABLE a (id INTEGER PRIMARY KEY, text)", "CREATE TABLE deleted (id)", "INSERT INTO a VALUES (1, 'old')",
            "CREATE TRIGGER on_delete AFTER DELETE ON a BEGIN INSERT INTO deleted VALUES (OLD.id); END",
            "CREATE TRIGGER on_update AFTER UPDATE ON a BEGIN UPDATE a SET text = text || '!' WHERE id = NEW.id; END"
        )
        try ConsoleDatabase.change(file) { database in
            // A replaced row does not count as deleted, and a change by a trigger does not start it again.
            try database.execute("INSERT OR REPLACE INTO a VALUES (1, 'new')")
            try database.execute("UPDATE a SET text = 'changed'")
        }
        XCTAssertEqual(try ConsoleDatabase.read(file, texts), ["changed!"])
        XCTAssertEqual(try ConsoleDatabase.read(file) { try $0.query("SELECT * FROM deleted") { $0.int(0) } }.count, 0)
        XCTAssertEqual(try ConsoleDatabase.read(file) { try $0.query("SELECT name FROM sqlite_master WHERE type = 'trigger'") { $0.text(0) } }.count, 2)
    }

    func testDownloadsAgainWhenTheConsoleWritesInTheMeantime() throws {
        try server.put(path, sample(rows: 100))
        let newer = try sample(rows: 300)
        let changes = Atomic(1)
        server.onCommand = { [server, path] command in if command.hasPrefix("RETR") && changes.add(-1) >= 0 { server!.put(path, newer) } }
        try use(download()) { XCTAssertEqual(try $0.read(texts).count, 300) }
        XCTAssertTrue(log.lines.contains("app.db changed during the download. Downloading it again."))

        let samples = [try sample(rows: 100), try sample(rows: 200)]
        let count = Atomic(0)
        server.onCommand = { [server, path] command in if command.hasPrefix("RETR") { server!.put(path, samples[(count.add(1) - 1) % 2]) } }
        XCTAssertEqual(userMessage { try download() }, "The console changes app.db all the time. Open the Settings on the console, stay there and try again.")
        XCTAssertEqual(count.value, 3)
        XCTAssertEqual(cache.entryNames, [])
        server.onCommand = { _ in }
        XCTAssertEqual(userMessage { try ConsoleDatabase.download(ftp, "/a/other.db", newBackup(), operation) }, "/a/other.db does not exist on the console.")
        XCTAssertNil(try textsOnConsole("/a/other.db"))
    }

    func testUploadsNothingWhenTheConsoleHasWrittenSinceTheDownload() throws {
        try server.put(path, sample())
        let newer = try sample(rows: 201)
        try use(download()) { database in
            try addRow(database)
            server.put(path, newer)
            server.node(path)?.modified += 2000
            XCTAssertEqual(
                userMessage { try database.upload(ftp, operation) },
                "The console has changed app.db since the download. Nothing was uploaded. Open the Settings on the console, stay there and try again."
            )
            // Also a new journal is a change.
            try server.put(path, sample()).put(path + "-wal", "x")
            XCTAssertTrue(userMessage { try database.upload(ftp, operation) }.hasPrefix("The console has changed app.db"))
        }
        XCTAssertFalse(server.commands.contains { $0.hasPrefix("STOR") })
    }

    func testLeavesTheFileAloneWhenTheTrialFails() throws {
        let original = try sample()
        server.put(path, original)
        try use(download()) { database in
            try addRow(database)
            server.space = original.count + 1000
            let message = userMessage { try database.upload(ftp, operation) }
            XCTAssertTrue(message.contains(path + ".psmt could not be written."), message)
            server.space = .max
            server.onCommand = { [server, path] in if $0 == "RETR \(path).psmt" { server!.put(path + ".psmt", bytes(original.count)) } }
            XCTAssertEqual(userMessage { try database.upload(ftp, operation) }, "app.db.psmt arrived with errors.")
        }
        XCTAssertEqual(server.data(path), original)
        XCTAssertEqual(server.paths, ["/a", "/a/app.db"])
        XCTAssertFalse(server.commands.contains("STOR " + path))
    }

    func testWritesTheOriginalBackAfterAFailedUpload() throws {
        let original = try sample()
        server.put(path, original).put(path + "-shm", "memory")
        try use(download()) { database in
            try addRow(database)
            let damages = Atomic(1)
            server.onCommand = { [server, path] in if $0 == "RETR " + path && damages.add(-1) >= 0 { server!.put(path, bytes(original.count)) } }
            XCTAssertEqual(userMessage { try database.upload(ftp, operation) }, "app.db could not be written. app.db arrived with errors. The original is back on the console.")
        }
        XCTAssertEqual(server.data(path), original)
        XCTAssertTrue(server.exists(path + "-shm"))
        XCTAssertEqual(log.lines.last, "app.db arrived with errors. The original is being restored.")
    }

    func testNamesTheBackupWhenAlsoTheOriginalCannotBeWritten() throws {
        try server.put(path, sample())
        let backup = try newBackup()
        try use(ConsoleDatabase.download(ftp, path, backup, operation)) { database in
            try addRow(database)
            server.onCommand = { [server, path] in if $0 == "RETR " + path { server!.put(path, "damaged") } }
            let expected = "app.db could not be written, and the original could not be restored. app.db arrived with errors. "
                + "Do not restart the console. Check the connection and choose \"Restore a backup\". The original is \(backup.folder.location)/app.db."
            XCTAssertEqual(userMessage { try database.upload(ftp, operation) }, expected)
        }
        server.onCommand = { _ in }
        try backup.restore(ftp, operation)
        XCTAssertEqual(try textsOnConsole()?.count, 200)
    }

    func testCanBeCancelledOnlyBeforeTheFileInUseIsTouched() throws {
        let original = try sample()
        server.put(path, original)
        try use(download()) { database in
            try addRow(database)
            server.onCommand = { [operation, path] in if $0 == "STOR \(path).psmt" { operation!.cancel() } }
            assertThrows(CancellationException.self) { try database.upload(ftp, operation) }
            XCTAssertEqual(server.data(path), original)
            XCTAssertFalse(server.exists(path + ".psmt"))

            let second = Operation()
            server.onCommand = { [path] in if $0 == "STOR " + path { second.cancel() } }
            try use(ConsoleFtp.connect(server.address, Operation())) { try database.upload($0, second) }
        }
        server.onCommand = { _ in }
        try use(ConsoleFtp.connect(server.address, Operation())) { XCTAssertEqual(try ConsoleDatabase.readFrom($0, path, cache, Operation(), texts)?.last, "new") }
    }

    func testRefusesDamagedFiles() throws {
        let good = try sample()
        let home = try folder.subfolder("damaged")
        func problem(_ data: [UInt8]) throws -> String {
            try home.put("app.db", data)
            return userMessage { try ConsoleDatabase.change(home.path + "/app.db") { try $0.execute("DELETE FROM a") } }
        }
        let text = Array(String(repeating: "no database, but a text that is long enough to be read", count: 40).utf8)
        XCTAssertEqual(try problem(text), "app.db: This is not an SQLite database.")
        // The second page belongs to the table. Its type is not valid any more.
        var damaged = good
        damaged.replaceSubrange(4096..<4296, with: [UInt8](repeating: 0x55, count: 200))
        for data in [damaged, Array(good.dropLast(5000))] {
            let message = try problem(data)
            XCTAssertTrue(message.hasPrefix("app.db is damaged: ") || message == "app.db: The database is damaged.", message)
        }
        XCTAssertEqual(userMessage { try ConsoleDatabase.read(home.path + "/missing.db") { _ in } }, "The file missing.db does not exist.")

        server.put(path, damaged)
        XCTAssertTrue(userMessage { try download() }.hasPrefix("app.db"))
        XCTAssertEqual(cache.entryNames, [])
    }

    func testChangesNothingWhenTheWorkFails() throws {
        try folder.put("app.db", sample())
        let file = folder.path + "/app.db"
        XCTAssertEqual(userMessage {
            try ConsoleDatabase.change(file) {
                try $0.execute("DELETE FROM a")
                throw UserException("stop")
            }
        }, "stop")
        XCTAssertEqual(try ConsoleDatabase.read(file, texts).count, 200)
        XCTAssertTrue(userMessage { try ConsoleDatabase.change(file) { try $0.execute("DELETE FROM missing") } }.hasPrefix("app.db: "))
    }
}
