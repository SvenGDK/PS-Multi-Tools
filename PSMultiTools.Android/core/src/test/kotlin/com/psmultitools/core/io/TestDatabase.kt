package com.psmultitools.core.io

import java.io.File
import java.sql.Connection
import java.sql.DriverManager
import java.sql.PreparedStatement
import java.sql.ResultSet
import java.sql.SQLException

/** Opens SQLite files in tests, where the database of Android does not exist. */
class TestDatabase(file: File) : SqlDatabase {
    private val connection: Connection = checked { DriverManager.getConnection("jdbc:sqlite:" + file.path) }

    override fun <R> query(sql: String, vararg values: Any?, read: (SqlRow) -> R): List<R> = checked {
        prepare(sql, values).use { statement ->
            val rows = ArrayList<R>()
            if (statement.execute()) statement.resultSet.use { result ->
                val row = Row(result)
                while (result.next()) rows += read(row)
            }
            rows
        }
    }

    override fun execute(sql: String, vararg values: Any?): Int = checked { prepare(sql, values).use { it.executeUpdate() } }

    override fun <R> transaction(block: () -> R): R {
        checked { connection.autoCommit = false }
        var isDone = false
        try {
            return block().also { isDone = true }
        } finally {
            checked {
                if (isDone) connection.commit() else connection.rollback()
                connection.autoCommit = true
            }
        }
    }

    override fun close() = connection.close()

    private fun prepare(sql: String, values: Array<out Any?>): PreparedStatement = connection.prepareStatement(sql).also { statement ->
        values.forEachIndexed { i, value ->
            require(value == null || value is String || value is Int || value is Long || value is Double || value is ByteArray) { "A value has the wrong type: $value" }
            if (value is ByteArray) statement.setBytes(i + 1, value) else statement.setObject(i + 1, value)
        }
    }

    private class Row(private val result: ResultSet) : SqlRow {
        override fun text(column: Int): String? = result.getString(column + 1)

        override fun long(column: Int): Long? = result.getLong(column + 1).takeIf { !result.wasNull() }

        override fun bytes(column: Int): ByteArray? = result.getBytes(column + 1)
    }

    companion object {
        /** Has to be called before a test opens a database. */
        fun register() = SqlDatabases.register(::TestDatabase)

        /** Creates a file with these statements. */
        fun create(file: File, vararg statements: String): File {
            TestDatabase(file).use { database -> statements.forEach { database.execute(it) } }
            return file
        }

        private inline fun <R> checked(block: () -> R): R = try {
            block()
        } catch (error: SQLException) {
            throw SqlException(error.errorCode, error.message.orEmpty(), error)
        }
    }
}
