import XCTest
@testable import Core

/// Creates SQLite files as the consoles and the other versions of this program have them.
enum TestDatabase {
    /// Opens a file, which is created when it is missing.
    static func open(_ path: String) throws -> SqlDatabase {
        let isNew = !FileManager.default.fileExists(atPath: path)
        if isNew { XCTAssertTrue(FileManager.default.createFile(atPath: path, contents: nil)) }
        let database = try SqlDatabase(path)
        // SQLite of Apple has another setting for new files.
        if isNew { try database.execute("PRAGMA auto_vacuum = NONE") }
        return database
    }

    /// Creates a file with these statements.
    @discardableResult
    static func create(_ path: String, _ statements: String...) throws -> String { try create(path, statements) }

    static func create(_ path: String, _ statements: [String]) throws -> String {
        try use(open(path)) { database in for statement in statements { try database.execute(statement) } }
        return path
    }

    /// The content of a database file with these statements and of its journal, as they are on a running console: the changes are only in the journal.
    static func withJournal(_ path: String, _ first: [String], _ later: [String]) throws -> (data: [UInt8], journal: [UInt8]) {
        try use(open(path)) { database in
            try database.execute("PRAGMA journal_mode = WAL")
            try database.execute("PRAGMA wal_autocheckpoint = 0")
            for statement in first { try database.execute(statement) }
            try database.execute("PRAGMA wal_checkpoint(TRUNCATE)")
            for statement in later { try database.execute(statement) }
            return (try DiskFile(path).readAll(), try DiskFile(path + "-wal").readAll())
        }
    }
}

/// Databases and texts with the results of the desktop program.
enum Ps5Samples {
    static let values = try! TestValues("ps5/reference.txt")

    /// Creates the database of a sample and returns its path.
    static func database(_ name: String, _ path: String) throws -> String { try TestDatabase.create(path, values.lines("db.\(name).sql")) }

    /// The content of the database of a sample.
    static func data(_ name: String) throws -> [UInt8] {
        let path = NSTemporaryDirectory() + UUID().uuidString + ".db"
        defer { try? FileManager.default.removeItem(atPath: path) }
        return try DiskFile(database(name, path)).readAll()
    }

    /// Creates the database of a sample, changes it and compares the log and all rows.
    @discardableResult
    static func compare(_ name: String, _ folder: DiskFolder, _ change: (SqlDatabase, (String) -> Void) throws -> Void) throws -> String {
        let path = try database(name, folder.path + "/" + name + ".db")
        var log: [String] = []
        let problem = TestValues.result {
            try ConsoleDatabase.change(path) { try change($0) { log.append($0) } }
            return ""
        }
        if !problem.isEmpty { log.append(problem) }
        XCTAssertEqual(log.joined(separator: "\n"), values["db.\(name).log"], name)
        XCTAssertEqual(try rows(path), values["db.\(name).rows"], name)
        return path
    }

    /// All rows of all tables with the type of each value.
    static func rows(_ path: String) throws -> String {
        try use(SqlDatabase(path)) { database in
            let tables = try database.query("SELECT name FROM sqlite_master WHERE type = 'table' ORDER BY name") { $0.text(0) ?? "" }
            return try tables.flatMap { table in
                let quoted = NotificationDatabase.quote(table)
                let columns = try database.query("PRAGMA table_info(\(quoted))") { NotificationDatabase.quote($0.text(1) ?? "") }
                let values = columns.flatMap { ["typeof(\($0))", $0] }.joined(separator: ", ")
                return try database.query("SELECT \(values) FROM \(quoted) ORDER BY rowid") { row in ([table] + columns.indices.map { shown(row, $0 * 2) }).joined(separator: "|") }
            }.joined(separator: "\n")
        }
    }

    private static func shown(_ row: SqlRow, _ column: Int) -> String {
        switch row.text(column) {
        case "integer": "i:\(row.int(column + 1) ?? 0)"
        case "real": "r:\(row.double(column + 1) ?? 0)"
        case "blob": "b:" + (row.bytes(column + 1) ?? []).text()
        case "text": "t:" + (row.text(column + 1) ?? "")
        default: "null"
        }
    }
}

/// The lines that a job writes into its log.
final class Ps5Log: @unchecked Sendable {
    private let all = Atomic<[String]>([])

    var lines: [String] { all.value }

    func operation() -> Operation { Operation { [all] line in all.run { $0.append(line) } } }

    func clear() { all.value = [] }
}

extension DiskFolder {
    /// The names of everything in the folder.
    var entryNames: Set<String> { Set((try? list().map(\.name)) ?? []) }

    /// The content of a file as text, nil when it does not exist.
    func text(_ path: String) throws -> String? { try fileAt(path)?.readAll().text() }

    /// Writes a file and creates its folders.
    @discardableResult
    func put(_ path: String, _ text: String) throws -> StorageFile { try FolderWriter(self).write(path, Array(text.utf8)) }

    @discardableResult
    func put(_ path: String, _ data: [UInt8]) throws -> StorageFile { try FolderWriter(self).write(path, data) }

    /// A folder below this one.
    func subfolder(_ name: String) throws -> DiskFolder { try XCTUnwrap(folder(name) as? DiskFolder) }
}
