package com.psmultitools.core.io

import java.io.Closeable
import java.io.File
import java.io.IOException

/** One row of a result. Columns count from 0, an empty value is null. */
interface SqlRow {
    fun text(column: Int): String?

    fun long(column: Int): Long?

    fun bytes(column: Int): ByteArray?
}

/**
 * An open SQLite file. The question marks of a statement stand for the values. These are texts, whole numbers (Int or Long), Double, ByteArray or null,
 * and each one has to arrive in the file with its own type. All errors are [SqlException]s.
 */
interface SqlDatabase : Closeable {
    /** Runs a statement that returns rows, also a PRAGMA, and reads all of them. */
    fun <R> query(sql: String, vararg values: Any?, read: (SqlRow) -> R): List<R>

    /** Runs a statement without a result and returns the number of changed rows. */
    fun execute(sql: String, vararg values: Any?): Int

    /** Runs the block in one transaction. When it fails, nothing is changed. */
    fun <R> transaction(block: () -> R): R

    /** Checks the whole file and returns the first problems, an empty list for a file without errors. */
    fun problems(): List<String> = query("PRAGMA integrity_check(5)") { it.text(0).orEmpty() }.filter { it != "ok" }
}

/** An error of SQLite. [code] is the number of the library, such as 11 for a damaged file, or 0 when it is not known. */
class SqlException(val code: Int, message: String, cause: Throwable? = null) : IOException(message, cause) {
    companion object {
        private val number = Regex("""\(code (\d+)""")

        /** For Android, which writes the number only into the message: "file is not a database (code 26 SQLITE_NOTADB)". */
        fun of(error: Exception): SqlException {
            val message = error.message.orEmpty()
            // The upper bits of an extended number only give details.
            val code = number.find(message)?.groupValues?.get(1)?.toIntOrNull()?.and(0xFF) ?: 0
            return SqlException(code, message.ifEmpty { error.javaClass.simpleName }, error)
        }
    }
}

/**
 * Opens SQLite files. Core has no SQLite of its own, so the app registers at its start how a file is opened.
 *
 * On Android this has to be SQLiteDatabase.openDatabase with OPEN_READWRITE and NO_LOCALIZED_COLLATORS, because without the second flag Android adds
 * a table to the file, and with an own DatabaseErrorHandler that does nothing, because the usual one deletes damaged files.
 */
object SqlDatabases {
    @Volatile
    private var opener: ((File) -> SqlDatabase)? = null

    fun register(opener: (File) -> SqlDatabase) {
        this.opener = opener
    }

    fun open(file: File): SqlDatabase = (opener ?: throw IllegalStateException("SqlDatabases.register was not called.")).invoke(file)
}
