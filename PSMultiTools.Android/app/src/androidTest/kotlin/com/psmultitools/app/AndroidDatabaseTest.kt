package com.psmultitools.app

import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import com.psmultitools.app.storage.AndroidDatabase
import com.psmultitools.core.io.SqlException
import org.junit.After
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertThrows
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Test
import org.junit.runner.RunWith
import java.io.File
import java.io.IOException

/** Runs on a device, because the database belongs to Android. */
@RunWith(AndroidJUnit4::class)
class AndroidDatabaseTest {
    private val folder = File(InstrumentationRegistry.getInstrumentation().targetContext.cacheDir, "database-test")
    private val file = File(folder, "app.db")

    @Before
    fun create() {
        folder.deleteRecursively()
        assertTrue(folder.mkdirs() && file.createNewFile())
        AndroidDatabase.open(file).use { it.execute("CREATE TABLE t (id INTEGER PRIMARY KEY, name TEXT, size INTEGER, part REAL, data BLOB)") }
    }

    @After
    fun remove() {
        folder.deleteRecursively()
    }

    @Test
    fun valuesKeepTheirTypes() = AndroidDatabase.open(file).use { database ->
        assertEquals(1, database.execute("INSERT INTO t VALUES (?, ?, ?, ?, ?)", 1, "Größe 日本", 5_000_000_000L, 0.5, byteArrayOf(0, 1, -1)))
        assertEquals(1, database.execute("INSERT INTO t VALUES (?, ?, ?, ?, ?)", 2, null, null, null, null))
        assertEquals(listOf("integer", "text", "integer", "real", "blob"), database.query("SELECT typeof(id), typeof(name), typeof(size), typeof(part), typeof(data) FROM t WHERE id = ?", 1) { row -> List(5) { row.text(it) } }.single())
        database.query("SELECT name, size, data, name FROM t ORDER BY id") { row -> Triple(row.text(0), row.long(1), row.bytes(2)) to row.bytes(3) }.let { (full, empty) ->
            assertEquals("Größe 日本" to 5_000_000_000L, full.first.first to full.first.second)
            assertArrayEquals(byteArrayOf(0, 1, -1), full.first.third)
            assertArrayEquals("Größe 日本".toByteArray(), full.second)
            assertEquals(Triple(null, null, null) to null, empty)
        }
        // A number does not find a text and the other way round, so the type of the value matters.
        assertEquals(0, database.query("SELECT 1 FROM t WHERE typeof(?) = 'text'", 1) { }.size)
    }

    @Test
    fun aFailedTransactionChangesNothing() = AndroidDatabase.open(file).use { database ->
        assertThrows(IOException::class.java) {
            database.transaction {
                database.execute("INSERT INTO t (id) VALUES (1)")
                throw IOException("stop")
            }
        }
        assertEquals(0L, database.query("SELECT count(*) FROM t") { it.long(0) }.single())
        assertEquals(7, database.transaction { database.execute("INSERT INTO t (id) VALUES (1)").let { 7 } })
        assertEquals(1L, database.query("SELECT count(*) FROM t") { it.long(0) }.single())
    }

    @Test
    fun theFileGetsNoTablesOfAndroid() {
        assertEquals(listOf("t"), AndroidDatabase.open(file).use { database -> database.query("SELECT name FROM sqlite_master") { it.text(0) } })
        assertEquals(emptyList<String>(), AndroidDatabase.open(file).use { it.problems() })
    }

    @Test
    fun statementsWithoutRowsWork() = AndroidDatabase.open(file).use { database ->
        assertEquals(1, database.query("PRAGMA wal_checkpoint(TRUNCATE)") { it.long(0) }.size)
        assertEquals(5, database.query("PRAGMA table_info(t)") { it.text(1) }.size)
        assertNull(database.query("SELECT NULL") { it.long(0) }.single())
        assertThrows(SqlException::class.java) { database.query("SELECT nothing FROM t") { } }
        assertThrows(SqlException::class.java) { database.execute("INSERT INTO missing VALUES (1)") }
        assertEquals(0, database.execute("PRAGMA user_version = 7"))
        assertEquals(7L, database.query("PRAGMA user_version") { it.long(0) }.single())
    }

    @Test
    fun damagedFilesStay() {
        val text = File(folder, "text.db").apply { writeText("This is no database, only a long text. ".repeat(200)) }
        val error = assertThrows(SqlException::class.java) { AndroidDatabase.open(text).use { it.problems() } }
        assertEquals(26, error.code)
        assertTrue(text.isFile && text.length() == 7800L)

        AndroidDatabase.open(file).use { database -> database.transaction { repeat(500) { database.execute("INSERT INTO t (name) VALUES (?)", "Name $it ".repeat(20)) } } }
        val size = file.length()
        val data = file.readBytes()
        for (i in 4096 until data.size step 4096) data.fill(0x55, i, i + 2000)
        file.writeBytes(data)
        val hasProblem = try {
            AndroidDatabase.open(file).use { it.problems() }.isNotEmpty()
        } catch (error: SqlException) {
            error.code == 11
        }
        assertTrue(hasProblem)
        assertEquals(size, file.length())
        assertFalse(File(folder, "missing.db").exists())
        assertThrows(SqlException::class.java) { AndroidDatabase.open(File(folder, "missing.db")) }
    }
}
