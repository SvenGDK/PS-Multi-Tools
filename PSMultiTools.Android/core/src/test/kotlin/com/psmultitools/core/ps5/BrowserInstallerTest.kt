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

class BrowserInstallerTest {
    @get:Rule
    val temporary = TemporaryFolder()

    private val server = TestFtpServer()
    private val log = ArrayList<String>()
    private val operation = Operation { log += it }
    private val values = Ps5Samples.values
    private val backups by lazy { ConsoleBackups(DiskFolder(File(temporary.root, "backups")), temporary.newFolder("cache")) }
    private val files by lazy { temporary.newFolder("files") }

    @Before
    fun register() = TestDatabase.register()

    @After
    fun close() = server.close()

    private fun errorOf(block: () -> Unit): String = assertThrows(UserException::class.java) { block() }.message.orEmpty()

    private fun installer(hasSystem: Boolean = true, hasApp: Boolean = true) = BrowserInstaller(server.address, backups, DiskFolder(files).takeIf { hasSystem }, DiskFolder(files).takeIf { hasApp })

    /** Creates all files of both kinds below one folder. */
    private fun putFiles() {
        for (kind in BrowserFiles.entries) {
            while (true) {
                val name = kind.missingIn(DiskFolder(File(files, kind.id))) ?: break
                val file = File(files, "${kind.id}/$name")
                assertTrue(file.parentFile!!.isDirectory || file.parentFile!!.mkdirs())
                file.writeText(if (name.endsWith("param.json")) values["browser.param.in"] else name)
            }
        }
    }

    private fun putDatabase(name: String) {
        val file = File(temporary.root, "sample.db")
        server.put(UpdateBlocker.APP_PATH, Ps5Samples.database(name, file).readBytes())
        assertTrue(file.delete())
    }

    @Test
    fun `adds the same rows as the desktop program`() {
        for (name in listOf("browser.old", "browser.new")) Ps5Samples.compare(name, temporary.root) { database, log -> BrowserInstaller.addRows(database, "https://start.example/", log) }
        for (name in listOf("browser.unknown", "browser.missing")) Ps5Samples.compare(name, temporary.root) { database, log -> BrowserInstaller.addRows(database, "x", log) }
        assertEquals(values["browser.param.out"], BrowserInstaller.withStartPage(values["browser.param.in"].toByteArray(), "https://new.example/?a=1&b=ä").toString(Charsets.UTF_8))
        for (text in listOf("[]", "{", "")) assertEquals("The param.json of the browser has an unknown format.", errorOf { BrowserInstaller.withStartPage(text.toByteArray(), "x") })
    }

    @Test
    fun `installs the system app`() {
        putFiles()
        server.folder("/system_ex/rnps/apps")
        server.answers["MTRW"] = "200 Done."
        val (message, backup) = installer().install(BrowserMethod.Automatic, " https://new.example/?a=1&b=ä ", operation)
        assertEquals("The web browser is installed. If it does not appear on the home screen, restart the PS5.", message)
        assertNull(backup)
        val root = "/system_ex/rnps/apps/NPXS40169"
        val expected = File(files, "NPXS40169").walk().filter { it.isFile }.map { root + "/" + it.relativeTo(File(files, "NPXS40169")).path.replace('\\', '/') }.toSet()
        assertEquals(expected, server.paths.filter { it.startsWith(root) && server.data(it) != null }.toSet())
        assertTrue(expected.size > 2 && expected.any { it.endsWith("param.json") })
        assertEquals(values["browser.param.out"], server.text(expected.first { it.endsWith("param.json") }))
        assertTrue("/system_ex is writable." in log)

        val check = installer().check(operation)
        assertTrue(check.isReady)
        assertEquals("The system app is already installed. Installing it again replaces its files.", check.message)
    }

    @Test
    fun `adds the entry to the database`() {
        putFiles()
        putDatabase("browser.new")
        val original = server.data(UpdateBlocker.APP_PATH)
        val (message, backup) = installer().install(BrowserMethod.Automatic, "https://start.example/", operation)
        assertEquals("The web browser was added to the home screen of all users. Restart the PS5 now: press the PS button, choose Power and Restart PS5.", message)
        assertTrue(log.any { it.startsWith("/system_ex cannot be made writable: ") })
        val file = File(temporary.root, "result.db").also { it.writeBytes(server.data(UpdateBlocker.APP_PATH)!!) }
        assertEquals(values["db.browser.new.rows"], Ps5Samples.rows(file))
        assertEquals("icon0.png", server.text("/data/apps/NPXS20102/icon0.png"))
        assertEquals("web browser added", backup!!.reason)
        assertTrue(BrowserInstaller.restoreQuestion(backup, "console").startsWith("The app.db from the backup"))
        BrowserInstaller.restore(server.address, backup, operation)
        assertArrayEquals(original, server.data(UpdateBlocker.APP_PATH))
    }

    @Test
    fun `changes nothing when a layout is unknown`() {
        putFiles()
        putDatabase("browser.unknown")
        val error = errorOf { installer().install(BrowserMethod.Database, "", operation) }
        assertTrue(error, error.startsWith("The firmware of this console uses a different layout of app.db: "))
        assertTrue(server.commands.none { it.startsWith("STOR") })
        assertEquals("The FTP server cannot make /system_ex writable. Use the ftpsrv payload, or add the browser to app.db.", errorOf { installer().install(BrowserMethod.System, "", operation) })
    }

    @Test
    fun `names missing files before it starts`() {
        fun missing(name: String, id: String) = "The file $name is missing. It is part of PS Multi Tools 16. Choose its folder $id."
        assertEquals(missing("icon0.png", "NPXS20102"), installer().problem(BrowserMethod.Database))
        assertTrue(installer().problem(BrowserMethod.System)!!.endsWith("Choose its folder NPXS40169."))
        assertTrue(installer(hasSystem = false, hasApp = false).problem(BrowserMethod.Automatic)!!.endsWith("Choose its folder NPXS40169."))
        assertFalse(installer().check(operation).isReady)
        assertTrue("The FTP server has no access to app.db." in log)
        putFiles()
        for (method in BrowserMethod.entries) assertNull(installer().problem(method))
        assertNull(installer(hasSystem = false).problem(BrowserMethod.Automatic))
        assertEquals("Enter an address that starts with http:// or https://.", errorOf { installer().install(BrowserMethod.Automatic, "file:///x", operation) })
        // The folder of the entry can also be chosen itself.
        assertNull(BrowserInstaller(server.address, backups, null, DiskFolder(File(files, "NPXS20102"))).problem(BrowserMethod.Database))
        assertEquals("The web browser cannot be installed yet. The log shows what is missing.", installer().check(operation).message)
        putDatabase("browser.new")
        assertEquals("The web browser can be installed.", installer().check(operation).message)
    }
}
