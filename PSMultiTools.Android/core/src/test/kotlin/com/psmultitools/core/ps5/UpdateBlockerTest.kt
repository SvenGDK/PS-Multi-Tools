package com.psmultitools.core.ps5

import com.psmultitools.core.io.DiskFolder
import com.psmultitools.core.io.Operation
import com.psmultitools.core.io.TestDatabase
import com.psmultitools.core.io.UserException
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

class UpdateBlockerTest {
    @get:Rule
    val temporary = TemporaryFolder()

    private val server = TestFtpServer()
    private val log = ArrayList<String>()
    private val operation = Operation { log += it }
    private val values = Ps5Samples.values
    private val cache by lazy { temporary.newFolder("cache") }
    private val backups by lazy { ConsoleBackups(DiskFolder(File(temporary.root, "backups")), cache) }

    @Before
    fun register() = TestDatabase.register()

    @After
    fun close() = server.close()

    private fun errorOf(block: () -> Unit): String = assertThrows(UserException::class.java) { block() }.message.orEmpty()

    private fun sample(name: String): ByteArray {
        val file = File(temporary.root, "sample.db")
        return Ps5Samples.database(name, file).readBytes().also { check(file.delete()) }
    }

    @Test
    fun `changes texts like the desktop program`() {
        values.compare("appinfo") { UpdateBlocker.changeAppInfoJson(it) }
        values.compare("param") { UpdateBlocker.changeParam(it.toByteArray()).toString(Charsets.UTF_8) }
    }

    @Test
    fun `changes databases like the desktop program`() {
        for (name in listOf("appinfo", "appinfo.other")) Ps5Samples.compare(name, temporary.root) { database, log -> UpdateBlocker.changeAppInfo(database, "PPSA01650", log) }
        Ps5Samples.compare("app", temporary.root) { database, log -> UpdateBlocker.changeApp(database, "PPSA01650", log) }
        val file = Ps5Samples.database("app", File(temporary.root, "other.db"))
        assertEquals("app.db has no app information for PPSA99999. Check the title ID and that the app is installed.", errorOf { ConsoleDatabase.change(file) { UpdateBlocker.changeApp(it, "PPSA99999") {} } })
    }

    @Test
    fun `checks title IDs`() {
        for (text in listOf("PPSA01650", " ppsa01650 ")) assertNull(UpdateBlocker.checkTitleId(text))
        for (text in listOf("", "PPSA0165", "PPSA016500", "PP5A01650", "PPSA0165O", "ÄPSA01650", "PPSA01650\nx")) {
            assertEquals("A title ID has four letters and five digits, for example PPSA01650.", UpdateBlocker.checkTitleId(text))
        }
        assertFalse(UpdateBlocker.isTitleId("ppsa01650"))
        assertFalse(UpdateBlocker.isTitleId("PPSA01650\n"))
    }

    @Test
    fun `blocks updates on the console and restores the originals`() {
        val param = "{\n  \"contentVersion\": \"01.000.000\"\n}\n"
        val appInfo = sample("appinfo")
        val app = sample("app")
        server.put(UpdateBlocker.APP_INFO_PATH, appInfo).put(UpdateBlocker.APP_PATH, app).put("/user/appmeta/PPSA01650/param.json", param)
        val done = UpdateBlocker.block(server.address, "PPSA01650", BlockedFile.entries.toSet(), backups, operation)
        assertEquals("Updates for PPSA01650 are blocked. Restart the PS5 now: press the PS button, choose Power and Restart PS5.", done.message)
        assertEquals(UpdateBlocker.changeParam(param.toByteArray()).toString(Charsets.UTF_8), server.text("/user/appmeta/PPSA01650/param.json"))
        assertTrue("/system_data/priv/appmeta/PPSA01650/param.json does not exist and is left out." in log)
        for ((name, path) in listOf("appinfo" to UpdateBlocker.APP_INFO_PATH, "app" to UpdateBlocker.APP_PATH)) {
            val file = File(temporary.root, "result.db").also { it.writeBytes(server.data(path)!!) }
            assertEquals(values["db.$name.rows"], Ps5Samples.rows(file))
        }
        assertEquals(listOf("appinfo.db", "app.db", "user/param.json"), done.backup.files.map { it.name })
        assertEquals(done.backup.title, backups.list(UpdateBlocker.TOOL_ID).single().title)
        assertTrue(done.backup.reason == "updates of PPSA01650 blocked" && UpdateBlocker.restoreQuestion(done.backup, "console").endsWith("Are the Settings open on the PS5 now?"))

        assertEquals("The original files are back on the PS5. Restart the PS5 now: press the PS button, choose Power and Restart PS5.", UpdateBlocker.restore(server.address, backups.list(UpdateBlocker.TOOL_ID).single(), operation))
        assertArrayEquals(appInfo, server.data(UpdateBlocker.APP_INFO_PATH))
        assertArrayEquals(app, server.data(UpdateBlocker.APP_PATH))
        assertEquals(param, server.text("/user/appmeta/PPSA01650/param.json"))
        assertEquals(emptyList<String>(), cache.list()!!.toList())
    }

    @Test
    fun `writes nothing when one file does not fit`() {
        val appInfo = sample("appinfo")
        server.put(UpdateBlocker.APP_INFO_PATH, appInfo).put(UpdateBlocker.APP_PATH, "no database at all, only a text which is long enough".repeat(20))
        assertEquals("app.db: This is not an SQLite database.", errorOf { UpdateBlocker.block(server.address, "PPSA01650", BlockedFile.entries.toSet(), backups, operation) })
        assertEquals("The console has no param.json for PPSA01650. Check the title ID.", errorOf { UpdateBlocker.block(server.address, "PPSA01650", setOf(BlockedFile.AppInfo, BlockedFile.Param), backups, operation) })
        assertEquals("Choose at least one file to change.", errorOf { UpdateBlocker.block(server.address, "PPSA01650", emptySet(), backups, operation) })
        assertArrayEquals(appInfo, server.data(UpdateBlocker.APP_INFO_PATH))
        assertTrue(server.commands.none { it.startsWith("STOR") })
        assertEquals(emptyList<String>(), cache.list()!!.toList())
    }

    @Test
    fun `changes the files of a folder`() {
        val folder = temporary.newFolder("files")
        val app = sample("app")
        File(folder, "App.db").writeBytes(app)
        File(folder, "app.db-shm").writeText("memory")
        File(folder, "param.json").writeText("{}")
        val message = UpdateBlocker.blockInFolder(DiskFolder(folder), "PPSA01650", BlockedFile.entries.toSet(), cache, operation)
        val backup = folder.listFiles()!!.single { it.isDirectory }
        assertEquals("Updates for PPSA01650 are blocked in the files. The originals are in ${backup.name}.", message)
        assertArrayEquals(app, File(backup, "App.db").readBytes())
        assertEquals("{}", File(backup, "param.json").readText())
        assertEquals("""{"contentVersion":"99.999.999","versionFileUri":"http://127.0.0.2"}""", File(folder, "param.json").readText())
        assertEquals(values["db.app.rows"], Ps5Samples.rows(File(folder, "App.db")))
        assertEquals(setOf("App.db", "param.json", backup.name), folder.list()!!.toSet())
        assertTrue("appinfo.db is not in the folder and is left out." in log)
        assertEquals(emptyList<String>(), cache.list()!!.toList())

        val empty = temporary.newFolder("empty")
        val error = errorOf { UpdateBlocker.blockInFolder(DiskFolder(empty), "PPSA01650", setOf(BlockedFile.App), cache, operation) }
        assertTrue(error, error.startsWith("There is no appinfo.db, app.db or param.json in ") && empty.list()!!.isEmpty())
    }

    @Test
    fun `takes over the journal of a file in a folder`() {
        val folder = temporary.newFolder("files")
        val source = File(temporary.root, "source.db")
        TestDatabase(source).use { database ->
            database.query("PRAGMA journal_mode=WAL") {}
            database.query("PRAGMA wal_autocheckpoint=0") {}
            for (statement in values.lines("db.appinfo.sql")) database.execute(statement)
            source.copyTo(File(folder, "appinfo.db"))
            File(source.path + "-wal").copyTo(File(folder, "appinfo.db-wal"))
        }
        UpdateBlocker.blockInFolder(DiskFolder(folder), "PPSA01650", setOf(BlockedFile.AppInfo), cache, operation)
        assertEquals(values["db.appinfo.rows"], Ps5Samples.rows(File(folder, "appinfo.db")))
        val backup = folder.listFiles()!!.single { it.isDirectory }
        assertEquals(setOf("appinfo.db", "appinfo.db-wal"), backup.list()!!.toSet())
        assertFalse(File(folder, "appinfo.db-wal").exists())
    }
}
