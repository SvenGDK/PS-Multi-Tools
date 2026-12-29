package com.psmultitools.app.storage

import android.database.Cursor
import android.database.SQLException
import android.database.sqlite.SQLiteCursor
import android.database.sqlite.SQLiteDatabase
import android.database.sqlite.SQLiteProgram
import com.psmultitools.core.io.SqlDatabase
import com.psmultitools.core.io.SqlException
import com.psmultitools.core.io.SqlRow
import java.io.File

/** An SQLite file of a console, opened with the database of Android. */
class AndroidDatabase private constructor(private val database: SQLiteDatabase) : SqlDatabase {
    override fun <R> query(sql: String, vararg values: Any?, read: (SqlRow) -> R): List<R> = checked {
        // The usual functions bind all values as texts. A factory gets the statement before it runs.
        database.rawQueryWithFactory({ _, driver, table, query ->
            bind(query, values)
            SQLiteCursor(driver, table, query)
        }, sql, null, "").use { cursor ->
            val row = Row(cursor)
            buildList { while (cursor.moveToNext()) add(read(row)) }
        }
    }

    override fun execute(sql: String, vararg values: Any?): Int = checked {
        database.compileStatement(sql).use {
            bind(it, values)
            it.executeUpdateDelete()
        }
    }

    override fun <R> transaction(block: () -> R): R {
        checked { database.beginTransaction() }
        try {
            return block().also { checked { database.setTransactionSuccessful() } }
        } finally {
            checked { database.endTransaction() }
        }
    }

    override fun close() = database.close()

    private class Row(private val cursor: Cursor) : SqlRow {
        override fun text(column: Int): String? = if (cursor.getType(column) == Cursor.FIELD_TYPE_BLOB) String(cursor.getBlob(column)) else cursor.getString(column)

        override fun long(column: Int): Long? = if (cursor.isNull(column)) null else cursor.getLong(column)

        // For a text, Android would add its zero at the end.
        override fun bytes(column: Int): ByteArray? = if (cursor.getType(column) == Cursor.FIELD_TYPE_BLOB) cursor.getBlob(column) else cursor.getString(column)?.toByteArray()
    }

    companion object {
        fun open(file: File): AndroidDatabase = checked {
            // Without NO_LOCALIZED_COLLATORS Android adds a table to the file. Its usual reaction to a damaged file is to delete it, so this one does nothing.
            AndroidDatabase(SQLiteDatabase.openDatabase(file.path, null, SQLiteDatabase.OPEN_READWRITE or SQLiteDatabase.NO_LOCALIZED_COLLATORS) { })
        }

        private fun bind(program: SQLiteProgram, values: Array<out Any?>) = values.forEachIndexed { i, value ->
            when (value) {
                null -> program.bindNull(i + 1)
                is String -> program.bindString(i + 1, value)
                is Int -> program.bindLong(i + 1, value.toLong())
                is Long -> program.bindLong(i + 1, value)
                is Double -> program.bindDouble(i + 1, value)
                is ByteArray -> program.bindBlob(i + 1, value)
                else -> throw IllegalArgumentException("A value has the wrong type: $value")
            }
        }

        private inline fun <R> checked(block: () -> R): R = try {
            block()
        } catch (error: SQLException) {
            throw SqlException.of(error)
        }
    }
}
