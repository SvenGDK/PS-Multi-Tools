import Foundation
import SQLite3

/// One row of a result. Columns count from 0, an empty value is nil.
struct SqlRow {
    fileprivate let statement: OpaquePointer

    func text(_ column: Int) -> String? {
        guard let text = sqlite3_column_text(statement, Int32(column)) else { return nil }
        return String(decoding: UnsafeBufferPointer(start: text, count: Int(sqlite3_column_bytes(statement, Int32(column)))), as: UTF8.self)
    }

    func int(_ column: Int) -> Int? { isNull(column) ? nil : Int(sqlite3_column_int64(statement, Int32(column))) }

    func double(_ column: Int) -> Double? { isNull(column) ? nil : sqlite3_column_double(statement, Int32(column)) }

    func bytes(_ column: Int) -> [UInt8]? {
        if isNull(column) { return nil }
        let count = Int(sqlite3_column_bytes(statement, Int32(column)))
        guard count > 0, let data = sqlite3_column_blob(statement, Int32(column)) else { return [] }
        return [UInt8](UnsafeRawBufferPointer(start: data, count: count))
    }

    private func isNull(_ column: Int) -> Bool { sqlite3_column_type(statement, Int32(column)) == SQLITE_NULL }
}

/// An error of SQLite. `code` is the number of the library, such as 11 for a damaged file.
final class SqlException: IOException, @unchecked Sendable {
    let code: Int

    init(_ code: Int, _ message: String) {
        self.code = code
        super.init(message)
    }
}

/// An open SQLite file. The question marks of a statement stand for the values: texts, whole numbers, Double, Bool, bytes or nil. All errors are
/// ``SqlException``s. Not for several threads at the same time.
final class SqlDatabase: Closeable {
    private var database: OpaquePointer?

    /// Opens a file that exists.
    init(_ path: String) throws {
        let result = sqlite3_open_v2(path, &database, SQLITE_OPEN_READWRITE | SQLITE_OPEN_NOMUTEX, nil)
        if result != SQLITE_OK {
            let error = SqlException(Int(result & 0xFF), database.map { String(cString: sqlite3_errmsg($0)) } ?? "SQLite \(result)")
            close()
            throw error
        }
    }

    deinit { close() }

    private func fail() -> SqlException { SqlException(Int(sqlite3_errcode(database) & 0xFF), String(cString: sqlite3_errmsg(database))) }

    private func run<R>(_ sql: String, _ values: [Any?], _ block: (OpaquePointer) throws -> R) throws -> R {
        guard database != nil else { throw SqlException(Int(SQLITE_MISUSE), "The database is closed.") }
        var statement: OpaquePointer?
        if sqlite3_prepare_v2(database, sql, -1, &statement, nil) != SQLITE_OK { throw fail() }
        guard let statement else { throw SqlException(Int(SQLITE_MISUSE), "The statement is empty.") }
        defer { sqlite3_finalize(statement) }
        // SQLite makes its own copy of the values.
        let copy = unsafeBitCast(-1, to: sqlite3_destructor_type.self)
        for (i, value) in values.enumerated() {
            let at = Int32(i + 1)
            let result: Int32
            switch value {
            case nil: result = sqlite3_bind_null(statement, at)
            case let value as String: result = sqlite3_bind_text(statement, at, value, Int32(value.utf8.count), copy)
            case let value as Bool: result = sqlite3_bind_int64(statement, at, value ? 1 : 0)
            case let value as Int: result = sqlite3_bind_int64(statement, at, Int64(value))
            case let value as Double: result = sqlite3_bind_double(statement, at, value)
            case let value as [UInt8]: result = value.isEmpty ? sqlite3_bind_zeroblob(statement, at, 0) : sqlite3_bind_blob(statement, at, value, Int32(value.count), copy)
            default: preconditionFailure("SQLite cannot store \(type(of: value!)).")
            }
            if result != SQLITE_OK { throw fail() }
        }
        return try block(statement)
    }

    /// Runs a statement that returns rows, also a PRAGMA, and reads all of them.
    func query<R>(_ sql: String, _ values: Any?..., read: (SqlRow) throws -> R) throws -> [R] {
        try run(sql, values) { statement in
            var rows: [R] = []
            while true {
                switch sqlite3_step(statement) {
                case SQLITE_ROW: rows.append(try read(SqlRow(statement: statement)))
                case SQLITE_DONE: return rows
                default: throw fail()
                }
            }
        }
    }

    /// Runs a statement without a result and returns the number of changed rows.
    @discardableResult
    func execute(_ sql: String, _ values: Any?...) throws -> Int { try execute(sql, values: values) }

    /// The same with a list of values, for example a complete row.
    @discardableResult
    func execute(_ sql: String, values: [Any?]) throws -> Int {
        try run(sql, values) { statement in
            var result = sqlite3_step(statement)
            while result == SQLITE_ROW { result = sqlite3_step(statement) }
            if result != SQLITE_DONE { throw fail() }
            return Int(sqlite3_changes(database))
        }
    }

    /// Runs the block in one transaction. When it fails, nothing is changed.
    func transaction<R>(_ block: () throws -> R) throws -> R {
        try execute("BEGIN IMMEDIATE")
        do {
            let result = try block()
            try execute("COMMIT")
            return result
        } catch {
            quietly { try execute("ROLLBACK") }
            throw error
        }
    }

    /// Checks the whole file and returns the first problems, an empty list for a file without errors.
    func problems() throws -> [String] { try query("PRAGMA integrity_check(5)") { $0.text(0) ?? "" }.filter { $0 != "ok" } }

    func close() {
        if database != nil { sqlite3_close_v2(database) }
        database = nil
    }
}
