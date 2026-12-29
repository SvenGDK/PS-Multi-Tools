package com.psmultitools.core.ps5

import com.psmultitools.core.io.DiskFolder
import com.psmultitools.core.io.Operation
import com.psmultitools.core.io.SqlDatabase
import com.psmultitools.core.io.SqlDatabases
import com.psmultitools.core.io.SqlException
import com.psmultitools.core.io.TestDatabase
import com.psmultitools.core.io.UserException
import com.psmultitools.core.io.readAll
import com.psmultitools.core.net.ConsoleFtp
import com.psmultitools.core.net.TestFtpServer
import org.junit.After
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertThrows
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import java.io.File
import java.util.concurrent.CancellationException

class ConsoleDatabaseTest {
    @get:Rule
    val temporary = TemporaryFolder()

    private val server = TestFtpServer()
    private val log = ArrayList<String>()
    private val operation = Operation { log += it }
    private val ftp by lazy { ConsoleFtp.connect(server.address, operation) }
    private val cache get() = File(temporary.root, "cache").also { it.mkdirs() }
    private val backups get() = ConsoleBackups(DiskFolder(File(temporary.root, "backups")), cache)

    @Before
    fun register() = TestDatabase.register()

    @After
    fun close() {
        ftp.close()
        server.close()
    }

    /** A database with some pages. */
    private fun sample(name: String = "sample.db", rows: Int = 200): ByteArray {
        val file = File(temporary.root, name)
        TestDatabase.create(file, "CREATE TABLE a (id INTEGER PRIMARY KEY, text)", "WITH RECURSIVE n(i) AS (SELECT 1 UNION ALL SELECT i + 1 FROM n WHERE i < $rows) INSERT INTO a SELECT i, 'text ' || i || hex(zeroblob(40)) FROM n")
        return file.readBytes().also { check(file.delete()) }
    }

    /** A database whose last changes are only in its journal, as on a running console. */
    private fun sampleWithJournal(): Pair<ByteArray, ByteArray> {
        val file = File(temporary.root, "journal.db")
        val journal = File(file.path + "-wal")
        TestDatabase(file).use { database ->
            database.query("PRAGMA journal_mode=WAL") {}
            database.query("PRAGMA wal_autocheckpoint=0") {}
            database.execute("CREATE TABLE a (id INTEGER PRIMARY KEY, text)")
            database.query("PRAGMA wal_checkpoint(TRUNCATE)") {}
            database.execute("INSERT INTO a VALUES (1, 'only in the journal')")
            return file.readBytes() to journal.readBytes()
        }
    }

    private fun texts(database: SqlDatabase) = database.query("SELECT text FROM a ORDER BY id") { it.text(0) }

    private fun errorOf(block: () -> Unit): String = assertThrows(UserException::class.java) { block() }.message.orEmpty()

    private fun download() = ConsoleDatabase.download(ftp, PATH, backups.create("console", "tool", "test"), operation)

    private fun ConsoleDatabase.addRow() = change { it.execute("INSERT INTO a VALUES (?, ?)", 1000, "new") }

    @Test
    fun `changes a file on the console and keeps the original`() {
        val original = sample()
        server.put(PATH, original)
        val backup = backups.create("console", "tool", "test")
        ConsoleDatabase.download(ftp, PATH, backup, operation).use { database ->
            assertEquals(200, database.read { texts(it) }.size)
            database.addRow()
            assertArrayEquals(original, server.data(PATH))
            database.upload(ftp, operation)
        }
        assertArrayEquals(original, backup.find("app.db")!!.open().use { it.readAll() })
        assertEquals(listOf(BackupFile("app.db", PATH, true)), backup.files)
        assertEquals("new", ConsoleDatabase.readFrom(ftp, PATH, cache, operation) { texts(it).last() })
        assertEquals(listOf("/a", "/a/app.db"), server.paths)
        assertEquals(emptyList<String>(), cache.list()!!.toList())
        assertEquals(listOf("The original was saved in ${backup.folder.location} (app.db).", "app.db was written to the console and checked."), log)
        // The trial comes before the file in use is touched.
        assertEquals(listOf("STOR $PATH.psmt", "DELE $PATH.psmt", "STOR $PATH"), server.commands.filter { it.startsWith("STOR") || it.startsWith("DELE") })
    }

    @Test
    fun `takes over the changes in the journal`() {
        val (data, journal) = sampleWithJournal()
        server.put(PATH, data).put("$PATH-wal", journal).put("$PATH-shm", ByteArray(100)).put("/a/app.db2", "other")
        assertEquals(listOf("only in the journal"), ConsoleDatabase.readFrom(ftp, PATH, cache, operation) { texts(it) })
        val backup = backups.create("console", "tool", "test")
        ConsoleDatabase.download(ftp, PATH, backup, operation).use { database ->
            database.addRow()
            database.upload(ftp, operation)
        }
        // The journal of the old file does not fit the new one.
        assertEquals(listOf("/a", "/a/app.db", "/a/app.db2"), server.paths)
        assertEquals(listOf("only in the journal", "new"), ConsoleDatabase.readFrom(ftp, PATH, cache, operation) { texts(it) })
        assertArrayEquals(journal, backup.find("app.db-wal")!!.open().use { it.readAll() })
        // The console expects the kind of journal that it had.
        assertArrayEquals(byteArrayOf(2, 2), server.data(PATH)!!.copyOfRange(18, 20))

        // The backup has the journal, too, so its last changes come back.
        backup.restore(ftp, operation)
        assertEquals(listOf("only in the journal"), ConsoleDatabase.readFrom(ftp, PATH, cache, operation) { texts(it) })
        assertEquals(emptyList<String>(), cache.list()!!.toList())
    }

    @Test
    fun `keeps the kind of journal when the system changes it`() {
        val (data, _) = sampleWithJournal()
        val file = File(temporary.root, "mode.db").also { it.writeBytes(data) }
        SqlDatabases.register { TestDatabase(it).also { database -> database.query("PRAGMA journal_mode=DELETE") {} } }
        ConsoleDatabase.change(file) { it.execute("INSERT INTO a VALUES (1, 'x')") }
        assertArrayEquals(byteArrayOf(2, 2), file.readBytes().copyOfRange(18, 20))
        TestDatabase.register()
        assertEquals(listOf("x"), ConsoleDatabase.read(file) { texts(it) })

        val other = File(temporary.root, "other.db").also { it.writeBytes(sample()) }
        ConsoleDatabase.change(other) { it.execute("DELETE FROM a") }
        assertArrayEquals(byteArrayOf(1, 1), other.readBytes().copyOfRange(18, 20))
    }

    @Test
    fun `downloads again when the console writes in the meantime`() {
        server.put(PATH, sample(rows = 100))
        val newer = sample(rows = 300)
        var changes = 1
        server.onCommand = { if (it.startsWith("RETR") && changes-- > 0) server.put(PATH, newer) }
        download().use { database -> assertEquals(300, database.read { texts(it) }.size) }
        assertTrue("app.db changed during the download. Downloading it again." in log)

        var count = 0
        server.onCommand = { if (it.startsWith("RETR")) server.put(PATH, sample(rows = 100 + 100 * (count++ % 2))) }
        assertEquals("The console changes app.db all the time. Open the Settings on the console, stay there and try again.", errorOf { download() })
        assertEquals(3, count)
        assertEquals(emptyList<String>(), cache.list()!!.toList())
        server.onCommand = {}
        assertEquals("/a/other.db does not exist on the console.", errorOf { ConsoleDatabase.download(ftp, "/a/other.db", backups.create("console", "tool", "test"), operation) })
        assertNull(ConsoleDatabase.readFrom(ftp, "/a/other.db", cache, operation) { texts(it) })
    }

    @Test
    fun `uploads nothing when the console has written since the download`() {
        server.put(PATH, sample())
        val newer = sample(rows = 201)
        download().use { database ->
            database.addRow()
            server.put(PATH, newer).node(PATH)!!.modified += 2000
            assertEquals("The console has changed app.db since the download. Nothing was uploaded. Open the Settings on the console, stay there and try again.", errorOf { database.upload(ftp, operation) })
            // Also a new journal is a change.
            server.put(PATH, sample()).put("$PATH-wal", "x")
            assertTrue(errorOf { database.upload(ftp, operation) }.startsWith("The console has changed app.db"))
        }
        assertTrue(server.commands.none { it.startsWith("STOR") })
    }

    @Test
    fun `leaves the file alone when the trial fails`() {
        val original = sample()
        server.put(PATH, original)
        download().use { database ->
            database.addRow()
            server.space = original.size + 1000L
            assertTrue(errorOf { database.upload(ftp, operation) }.contains("$PATH.psmt could not be written."))
            server.space = Long.MAX_VALUE
            server.onCommand = { if (it == "RETR $PATH.psmt") server.put("$PATH.psmt", ByteArray(original.size)) }
            assertEquals("app.db.psmt arrived with errors.", errorOf { database.upload(ftp, operation) })
        }
        assertArrayEquals(original, server.data(PATH))
        assertEquals(listOf("/a", "/a/app.db"), server.paths)
        assertTrue(server.commands.none { it == "STOR $PATH" })
    }

    @Test
    fun `writes the original back after a failed upload`() {
        val original = sample()
        server.put(PATH, original).put("$PATH-shm", "memory")
        download().use { database ->
            database.addRow()
            var isDamaged = false
            server.onCommand = {
                if (it == "RETR $PATH" && !isDamaged) {
                    isDamaged = true
                    server.put(PATH, ByteArray(original.size))
                }
            }
            assertEquals("app.db could not be written. app.db arrived with errors. The original is back on the console.", errorOf { database.upload(ftp, operation) })
        }
        assertArrayEquals(original, server.data(PATH))
        assertTrue(server.exists("$PATH-shm"))
        assertEquals("app.db arrived with errors. The original is being restored.", log.last())
    }

    @Test
    fun `names the backup when also the original cannot be written`() {
        server.put(PATH, sample())
        val backup = backups.create("console", "tool", "test")
        ConsoleDatabase.download(ftp, PATH, backup, operation).use { database ->
            database.addRow()
            server.onCommand = { if (it == "RETR $PATH") server.put(PATH, "damaged") }
            val expected = "app.db could not be written, and the original could not be restored. app.db arrived with errors. " +
                "Do not restart the console. Check the connection and choose \"Restore a backup\". The original is ${backup.folder.location}/app.db."
            assertEquals(expected, errorOf { database.upload(ftp, operation) })
        }
        server.onCommand = {}
        backup.restore(ftp, operation)
        assertEquals(200, ConsoleDatabase.readFrom(ftp, PATH, cache, operation) { texts(it) }!!.size)
    }

    @Test
    fun `can be cancelled only before the file in use is touched`() {
        val original = sample()
        server.put(PATH, original)
        download().use { database ->
            database.addRow()
            server.onCommand = { if (it == "STOR $PATH.psmt") operation.cancel() }
            assertThrows(CancellationException::class.java) { database.upload(ftp, operation) }
            assertArrayEquals(original, server.data(PATH))
            assertFalse(server.exists("$PATH.psmt"))

            val second = Operation()
            server.onCommand = { if (it == "STOR $PATH") second.cancel() }
            ConsoleFtp.connect(server.address, Operation()).use { database.upload(it, second) }
        }
        server.onCommand = {}
        ConsoleFtp.connect(server.address, Operation()).use { other -> assertEquals("new", ConsoleDatabase.readFrom(other, PATH, cache, Operation()) { texts(it).last() }) }
    }

    @Test
    fun `refuses damaged files`() {
        val good = sample()
        val folder = temporary.newFolder("damaged")
        fun problem(data: ByteArray) = errorOf { ConsoleDatabase.change(File(folder, "app.db").also { it.writeBytes(data) }) { it.execute("DELETE FROM a") } }
        assertEquals("app.db: This is not an SQLite database.", problem("no database, but a text that is long enough to be read".repeat(40).toByteArray()))
        // The second page belongs to the table. Its type is not valid any more.
        val problem = problem(good.copyOf().also { it.fill(0x55, 4096, 4096 + 200) })
        assertTrue(problem, problem.startsWith("app.db is damaged: ") || problem == "app.db: The database is damaged.")
        val short = problem(good.copyOf(good.size - 5000))
        assertTrue(short, short.startsWith("app.db is damaged: ") || short == "app.db: The database is damaged.")
        assertEquals("The file missing.db does not exist.", errorOf { ConsoleDatabase.read(File(folder, "missing.db")) {} })

        server.put(PATH, good.copyOf().also { it.fill(0x55, 4096, 4096 + 200) })
        assertTrue(errorOf { download() }.startsWith("app.db"))
        assertEquals(emptyList<String>(), cache.list()!!.toList())
    }

    @Test
    fun `changes nothing when the work fails`() {
        val file = File(temporary.root, "app.db").also { it.writeBytes(sample()) }
        assertEquals("stop", errorOf {
            ConsoleDatabase.change(file) {
                it.execute("DELETE FROM a")
                throw UserException("stop")
            }
        })
        assertEquals(200, ConsoleDatabase.read(file) { texts(it) }.size)
        assertTrue(errorOf { ConsoleDatabase.change(file) { it.execute("DELETE FROM missing") } }.startsWith("app.db: "))
    }

    @Test
    fun `reads the number of an error of Android`() {
        assertEquals(26, SqlException.of(IllegalStateException("file is not a database (code 26 SQLITE_NOTADB): , while compiling: PRAGMA x")).code)
        assertEquals(11, SqlException.of(IllegalStateException("database disk image is malformed (code 267 SQLITE_CORRUPT_VTAB)")).code)
        assertEquals(0, SqlException.of(IllegalStateException()).code)
        assertEquals("IllegalStateException", SqlException.of(IllegalStateException()).message)
    }

    private companion object {
        const val PATH = "/a/app.db"
    }
}
