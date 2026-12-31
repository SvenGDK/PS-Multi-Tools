import SQLite3
import XCTest
@testable import Core

final class SqlDatabaseTests: XCTestCase {
    private func newDatabase() throws -> (path: String, database: SqlDatabase) {
        let path = try temporaryFolder().path + "/a.db"
        FileManager.default.createFile(atPath: path, contents: nil)
        let database = try SqlDatabase(path)
        try database.execute("CREATE TABLE items (id INTEGER PRIMARY KEY, name TEXT, size INTEGER, part REAL, data BLOB)")
        return (path, database)
    }

    func testStoresAndReadsAllKindsOfValues() throws {
        let (path, database) = try newDatabase()
        defer { database.close() }
        XCTAssertEqual(try database.execute("INSERT INTO items VALUES (?, ?, ?, ?, ?)", 1, "Käse '1'", Int.max, 0.5, [0, 1, 255] as [UInt8]), 1)
        XCTAssertEqual(try database.execute("INSERT INTO items VALUES (?, ?, ?, ?, ?)", 2, nil, true, nil, [] as [UInt8]), 1)
        let rows = try database.query("SELECT name, size, part, data FROM items ORDER BY id") { "\($0.text(0) ?? "nil") \($0.int(1) ?? -1) \($0.double(2) ?? -1) \($0.bytes(3)?.toHex() ?? "nil")" }
        XCTAssertEqual(rows, ["Käse '1' \(Int.max) 0.5 0001FF", "nil 1 -1.0 "])
        XCTAssertEqual(try database.query("SELECT id FROM items WHERE name = ?", "Käse '1'") { $0.int(0) }, [1])
        XCTAssertEqual(try database.execute("UPDATE items SET size = 5"), 2)
        XCTAssertEqual(try database.query("SELECT ?", "a\0b") { $0.text(0) }, ["a\0b"])
        XCTAssertEqual(try database.problems(), [])
        XCTAssertEqual(try database.query("PRAGMA user_version") { $0.int(0) }, [0])
        let other = try SqlDatabase(path)
        XCTAssertEqual(try other.query("SELECT count(*) FROM items") { $0.int(0) }, [2])
        other.close()
        assertThrows(SqlException.self) { try other.query("SELECT 1") { $0.int(0) } }
    }

    func testChangesNothingWhenATransactionFails() throws {
        let (_, database) = try newDatabase()
        defer { database.close() }
        XCTAssertEqual(
            userMessage {
                try database.transaction {
                    try database.execute("INSERT INTO items (id) VALUES (1)")
                    throw UserException("stop")
                }
            },
            "stop"
        )
        XCTAssertEqual(try database.query("SELECT count(*) FROM items") { $0.int(0) }, [0])
        XCTAssertEqual(try database.transaction { try database.execute("INSERT INTO items (id) VALUES (1)") }, 1)
        do {
            try database.execute("INSERT INTO items (id) VALUES (1)")
            XCTFail("The ID exists already.")
        } catch let error as SqlException {
            XCTAssertEqual(error.code, Int(SQLITE_CONSTRAINT))
        }
    }

    func testRefusesOtherFiles() throws {
        let folder = try temporaryFolder()
        assertThrows(SqlException.self) { try SqlDatabase(folder.path + "/none.db") }
        try folder.write("a.db", noise(5000))
        let database = try SqlDatabase(folder.path + "/a.db")
        defer { database.close() }
        do {
            _ = try database.query("SELECT * FROM sqlite_master") { $0.text(0) }
            XCTFail("The file is no database.")
        } catch let error as SqlException {
            XCTAssertEqual(error.code, Int(SQLITE_NOTADB))
        }
    }
}
