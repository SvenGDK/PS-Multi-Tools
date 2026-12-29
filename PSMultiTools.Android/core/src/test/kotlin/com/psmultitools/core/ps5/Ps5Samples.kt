package com.psmultitools.core.ps5

import com.psmultitools.core.TestValues
import com.psmultitools.core.io.SqlDatabase
import com.psmultitools.core.io.TestDatabase
import org.junit.Assert.assertEquals
import java.io.File
import java.sql.DriverManager

/** Databases and texts with the results of the desktop program. */
internal object Ps5Samples {
    val values = TestValues("ps5/reference.txt")

    /** Creates the database of a sample. */
    fun database(name: String, file: File): File = TestDatabase.create(file, *values.lines("db.$name.sql").toTypedArray())

    /** Creates the database of a sample, changes it and compares the log and all rows. */
    fun compare(name: String, folder: File, change: (SqlDatabase, (String) -> Unit) -> Unit): File {
        TestDatabase.register()
        val file = database(name, File(folder, "$name.db"))
        val log = ArrayList<String>()
        val problem = TestValues.result { ConsoleDatabase.change(file) { change(it) { line -> log += line } }.let { "" } }
        if (problem.isNotEmpty()) log += problem
        assertEquals(values["db.$name.log"], log.joinToString("\n"))
        assertEquals(values["db.$name.rows"], rows(file))
        return file
    }

    /** All rows of all tables with the type of each value. */
    fun rows(file: File): String = DriverManager.getConnection("jdbc:sqlite:" + file.path).use { connection ->
        val tables = connection.createStatement().use { statement ->
            statement.executeQuery("SELECT name FROM sqlite_master WHERE type = 'table' ORDER BY name").use { result -> buildList { while (result.next()) add(result.getString(1)) } }
        }
        tables.flatMap { table ->
            connection.createStatement().use { statement ->
                statement.executeQuery("SELECT * FROM $table ORDER BY rowid").use { result ->
                    buildList {
                        while (result.next()) add(table + "|" + (1..result.metaData.columnCount).joinToString("|") { shown(result.getObject(it)) })
                    }
                }
            }
        }.joinToString("\n")
    }

    private fun shown(value: Any?): String = when (value) {
        null -> "null"
        is Int, is Long -> "i:$value"
        is Double -> "r:$value"
        is ByteArray -> "b:" + value.toString(Charsets.UTF_8)
        else -> "t:$value"
    }
}
