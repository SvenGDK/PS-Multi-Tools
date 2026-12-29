package com.psmultitools.core.ps5

import com.psmultitools.core.TestValues
import com.psmultitools.core.io.DiskFile
import com.psmultitools.core.io.DiskFolder
import com.psmultitools.core.io.Operation
import com.psmultitools.core.io.UserException
import com.psmultitools.core.net.FtpAddress
import com.psmultitools.core.net.TestAnswer
import com.psmultitools.core.net.TestFtpServer
import com.psmultitools.core.net.TestHttpServer
import org.junit.After
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertThrows
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import java.io.File
import java.util.concurrent.CancellationException

class HomebrewTest {
    @get:Rule
    val temporary = TemporaryFolder()

    private val server = TestFtpServer()
    private val operation = Operation()
    private val manager = HomebrewManager()
    private val values = Ps5Samples.values

    @After
    fun close() {
        manager.close()
        server.close()
    }

    private fun errorOf(block: () -> Unit): String = assertThrows(UserException::class.java) { block() }.message.orEmpty()

    private fun HomebrewScript.shown() = listOf(name, description, payload, romFolder, mediaFolder, arguments, environment, pictureExtension).joinToString("\n") { it ?: "null" }

    private fun HomebrewScript.set(property: String, value: String) = when (property) {
        "Name" -> name = value
        "Description" -> description = value
        "Payload" -> payload = value
        "RomFolder" -> romFolder = value
        "MediaFolder" -> mediaFolder = value
        "Arguments" -> arguments = value
        else -> environment = value
    }

    @Test
    fun `reads and changes scripts like the desktop program`() {
        val changes = values.lines("script.changes").map { it.substringBefore('=') to it.substringAfter('=').replace('\u0001', '\n') }
        for (i in values.samples("script")) {
            val script = HomebrewScript.parse(values["script.$i.in"])
            assertEquals(values["script.$i.values"], script.shown())
            assertEquals(values["script.$i.in"], script.toString())
            for ((property, value) in changes) script.set(property, value)
            assertEquals(values["script.$i.out"], script.toString())
            assertEquals(values["script.$i.after"], script.shown())
            assertEquals(values["script.$i.after"], HomebrewScript.parse(script.toBytes()).shown())
        }
        assertEquals(values["script.wrong.out"], values.lines("script.wrong.in").joinToString("\n") { TestValues.result { HomebrewScript.parse("const ARGS = [];").apply { arguments = it }.toString() } })
        assertEquals(values["script.environment"], listOf("", "A: 1", "{A: 1").joinToString("\n") { TestValues.result { HomebrewScript.parse("const ENVVARS = {B: 2};").apply { environment = it }.toString() } })
    }

    @Test
    fun `survives cut off scripts`() {
        val text = values["script.0.in"]
        for (length in 0..text.length) {
            val script = HomebrewScript.parse(text.take(length))
            assertEquals(text.take(length), script.toString())
            assertTrue(script.shown().isNotEmpty())
        }
    }

    private fun putHomebrew() {
        server.put("/data/homebrew/Emulator/homebrew.js", SCRIPT).put("/data/homebrew/Emulator/sce_sys/icon0.png", "icon").put("/data/homebrew/Emulator/eboot.elf", "elf")
            .put("/data/homebrew/Emulator/roms/a.zip", "1").put("/data/homebrew/Emulator/roms/sub/B.zip", "22").put("/data/homebrew/Emulator/roms/a.png", "picture").put("/data/homebrew/Emulator/roms/a.jpg", "other")
            .put("/mnt/usb0/homebrew/Program/eboot.elf", "elf").put("/mnt/usb0/homebrew/Other/readme.txt", "x").put("/mnt/ext1/homebrew/Third/homebrew.js", "return { mainText: '' };")
            .put("/mnt/usb12/homebrew/No/eboot.elf", "x").put("/mnt/disc/homebrew/No/eboot.elf", "x").folder("/mnt/usb1")
    }

    @Test
    fun `lists homebrew on all drives`() {
        putHomebrew()
        manager.connect(server.address, operation)
        val state = manager.state.value
        assertEquals("Connected to 127.0.0.1:${server.port}", state.text)
        val entries = state.entries!!
        assertEquals(listOf("Emulator One", "Third", "Program"), entries.map { it.name }.sortedBy { listOf("Emulator One", "Third", "Program").indexOf(it) })
        val first = entries.first { it.item.folderName == "Emulator" }
        assertEquals("icon", first.icon!!.toString(Charsets.UTF_8))
        assertEquals(".png", first.pictureExtension)
        assertEquals(mapOf(ScriptField.Name to "Emulator One", ScriptField.Program to "/eboot.elf", ScriptField.RomFolder to "/roms/"), first.values)
        assertEquals("/data/homebrew/Emulator/roms", first.folderOf(HomebrewContent.Roms)!!.trimEnd('/'))
        assertNull(first.folderOf(HomebrewContent.Media))
        assertEquals("/data/homebrew/Emulator/media", Homebrew.contentFolder(first.item, "\${window.workingDir}/media"))
        val program = entries.first { it.name == "Program" }
        assertEquals("/mnt/usb0/homebrew/Program", program.item.path)
        assertTrue(program.values.isEmpty() && program.icon == null)
        assertTrue(errorOf { manager.save(program, mapOf(ScriptField.Name to "x"), operation) }.isNotEmpty())
        manager.close()
        assertFalse(manager.state.value.isConnected)
        assertEquals("Connect to the PS5 first.", errorOf { manager.delete(program, operation) })
    }

    @Test
    fun `installs changes and deletes homebrew`() {
        putHomebrew()
        manager.connect(server.address, operation)
        val folder = temporary.newFolder("New App")
        assertEquals("New App is not homebrew for websrv: it has no homebrew.js and no eboot.elf.", errorOf { manager.install(DiskFolder(folder), operation) })
        File(folder, "homebrew.js").writeText("return { mainText: 'New' };")
        File(folder, "data").mkdir()
        File(folder, "data/file.bin").writeText("content")
        assertNull(manager.updateQuestion(DiskFolder(folder)))
        assertEquals("New App was installed.", manager.install(DiskFolder(folder), operation))
        assertEquals("content", server.text("/data/homebrew/New App/data/file.bin"))
        assertEquals("New App is already on the PS5. Its files are replaced. Other files in the folder are kept.", manager.updateQuestion(DiskFolder(folder)))
        assertEquals("New App was updated.", manager.install(DiskFolder(folder), operation))
        assertEquals(4, manager.state.value.entries!!.size)

        val entry = manager.state.value.entries!!.first { it.name == "New" }
        assertEquals("Nothing has changed.", manager.save(entry, mapOf(ScriptField.Name to " New "), operation))
        assertEquals("Newer: homebrew.js was saved.", manager.save(entry, mapOf(ScriptField.Name to "Newer", ScriptField.RomFolder to "/not there"), operation))
        assertEquals("return { mainText: 'Newer' };", server.text("/data/homebrew/New App/homebrew.js"))
        val changed = manager.state.value.entries!!.first { it.name == "Newer" }
        assertEquals("The icon of Newer was replaced.", manager.replaceIcon(changed, "png".toByteArray(), operation))
        assertEquals("png", server.text("/data/homebrew/New App/sce_sys/icon0.png"))
        assertArrayEquals("png".toByteArray(), manager.state.value.entries!!.first { it.name == "Newer" }.icon)

        assertEquals("/data/homebrew/New App will be deleted from the PS5 with all its files, including ROMs and saved games.", manager.deleteQuestion(changed))
        assertEquals("Newer was deleted.", manager.delete(changed, operation))
        assertFalse(server.exists("/data/homebrew/New App"))
        assertEquals(3, manager.state.value.entries!!.size)
    }

    @Test
    fun `manages ROMs and their pictures`() {
        putHomebrew()
        manager.connect(server.address, operation)
        val entry = manager.state.value.entries!!.first { it.item.folderName == "Emulator" }
        val roms = manager.files(entry, HomebrewContent.Roms, operation)
        assertEquals(listOf("a.zip", "B.zip"), roms.map { it.name })
        assertEquals(emptyList<Any>(), manager.files(entry, HomebrewContent.Media, operation))
        assertEquals("picture", manager.picture(entry, roms[0], operation)!!.toString(Charsets.UTF_8))
        assertNull(manager.picture(entry, roms[1], operation))
        manager.replacePicture(entry, roms[1], "new".toByteArray(), operation)
        assertEquals("new", server.text("/data/homebrew/Emulator/roms/sub/B.png"))

        val files = listOf("a.zip", "c.zip").map { name -> DiskFile(temporary.newFile(name).also { it.writeText("content of $name") }) }
        assertEquals("Already on the console: a.zip. Files with the same name are replaced.", manager.replaceQuestion(entry, HomebrewContent.Roms, roms, files))
        assertNull(manager.replaceQuestion(entry, HomebrewContent.Roms, roms, files.drop(1)))
        assertEquals("2 files were uploaded to the console.", manager.upload(entry, HomebrewContent.Roms, files, operation))
        assertEquals("c.zip was uploaded to the console.", manager.upload(entry, HomebrewContent.Roms, files.drop(1), operation))
        assertEquals("content of a.zip", server.text("/data/homebrew/Emulator/roms/a.zip"))

        assertEquals("${roms[0].path} will be deleted from the PS5 together with its picture.", manager.deleteQuestion(roms[0], HomebrewContent.Roms))
        manager.delete(roms[0], HomebrewContent.Roms, operation)
        val folder = "/data/homebrew/Emulator/roms/"
        assertEquals(listOf("c.zip", "sub", "sub/B.png", "sub/B.zip"), server.paths.filter { it.startsWith(folder) }.map { it.removePrefix(folder) })
    }

    @Test
    fun `skips a file that cannot be read`() {
        putHomebrew()
        server.refused += "/data/homebrew/Emulator/homebrew.js"
        manager.connect(server.address, operation)
        assertEquals(setOf("Emulator", "Third", "Program"), manager.state.value.entries!!.map { it.name }.toSet())
        server.password = "other"
        assertEquals("The FTP server at 127.0.0.1:${server.port} refused the user name or password.", errorOf { manager.connect(FtpAddress("127.0.0.1", server.port), operation) })
        assertFalse(manager.state.value.isConnected)
    }

    @Test
    fun `starts programs through websrv`() {
        var status = 200
        TestHttpServer { TestAnswer(status, "") }.use { web ->
            WebSrv.start("127.0.0.1", "/data/homebrew/My App/eboot.elf", "/data/homebrew/My App", listOf("/roms/a b.zip", "back\\slash", "ä&=+*~()'!"), operation, web.port)
            assertEquals(values["websrv.start"], web.requests.last().path)
            WebSrv.launch(" 127.0.0.1 ", "PPSA01650", operation, web.port)
            assertEquals(values["websrv.launch"], web.requests.last().path)
            assertEquals("http://127.0.0.1:${web.port}/fs/", WebSrv.pageAddress("127.0.0.1", WebSrv.FILE_BROWSER, web.port))
            status = 503
            assertEquals("eboot.elf could not be started. Check that the file is on the console and not already running.", errorOf { WebSrv.start("127.0.0.1", "/a/eboot.elf", "/a", emptyList(), operation, web.port) })
            assertEquals("The console could not start PPSA01650. Check that it is installed.", errorOf { WebSrv.launch("127.0.0.1", "PPSA01650", operation, web.port) })
            status = 404
            assertEquals("The program that answers is not websrv, or its version is too old.", errorOf { WebSrv.launch("127.0.0.1", "PPSA01650", operation, web.port) })
            status = 500
            assertEquals("websrv answered with error 500.", errorOf { WebSrv.launch("127.0.0.1", "PPSA01650", operation, web.port) })
            assertEquals("a b is not a valid IP address.", errorOf { WebSrv.launch("a b", "PPSA01650", operation, web.port) })
        }
        val missing = "websrv does not answer at 127.0.0.1:1. Send the websrv payload to the PS5 first."
        assertEquals(missing, errorOf { WebSrv.launch("127.0.0.1", "PPSA01650", operation, 1) })
        assertEquals(missing, errorOf { WebSrv.pageAddress("127.0.0.1", WebSrv.START_PAGE, 1) })
        val cancelled = Operation().also { it.cancel() }
        assertThrows(CancellationException::class.java) { WebSrv.launch("127.0.0.1", "PPSA01650", cancelled, 1) }
    }

    private companion object {
        const val SCRIPT = "const PAYLOAD = window.workingDir + '/eboot.elf';\nconst ROMDIR = window.workingDir + '/roms/';\nreturn { mainText: \"Emulator One\", secondaryText: text(), imgPath: '/icon.png' };\n"
    }
}
