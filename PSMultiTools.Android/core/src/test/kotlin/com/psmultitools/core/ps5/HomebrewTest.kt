package com.psmultitools.core.ps5

import com.psmultitools.core.TestValues
import com.psmultitools.core.io.DiskFile
import com.psmultitools.core.io.DiskFolder
import com.psmultitools.core.io.Operation
import com.psmultitools.core.io.UserException
import com.psmultitools.core.net.ConsoleFtp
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

    /** Text with backticks can contain code such as "${window.workingDir}". Only the text behind it is the value, and the code stays when it changes. */
    @Test
    fun `leaves code in paths alone`() {
        val cases = listOf(
            Triple("`${D}{window.workingDir}/media`", "/media", "`${D}{window.workingDir}/new`"),
            Triple("`${D}{window.workingDir}/media/${D}{name}`", "/media/", "`${D}{window.workingDir}/new${D}{name}`"),
            Triple("`${D}{window.workingDir}` + '/media'", "/media", "`${D}{window.workingDir}` + '/new'"),
            Triple("'/media' + `${D}{name}`", "/media", "'/new' + `${D}{name}`"),
            Triple("window.workingDir + `/media`", "/media", "window.workingDir + `/new`"),
            Triple("`${D}{window.workingDir}`", "", "`${D}{window.workingDir}/new`"),
            Triple("`${D}{a ? `${D}{b}/x` : { c: '}' }.c}/media`", "/media", "`${D}{a ? `${D}{b}/x` : { c: '}' }.c}/new`"),
            Triple("`${D}{a /* } it's */ + \"`\"}/media`", "/media", "`${D}{a /* } it's */ + \"`\"}/new`"),
            Triple("`${D}{a}/\\${D}{b}\\`c`", "/${D}{b}`c", "`${D}{a}/new`"),
            Triple("a /* it's */ + '/media'", "/media", "a /* it's */ + '/new'"),
            Triple("a + ''", "", "a + '/new'"),
        )
        for ((code, value, changed) in cases) {
            val text = "const MEDIADIR = $code;\nreturn { mainText: 'x' };\n"
            val script = HomebrewScript.parse(text)
            assertEquals(code, value to "x", script.mediaFolder to script.name)
            script.mediaFolder = value
            assertEquals(code, text, script.toString())
            script.mediaFolder = "/new"
            assertEquals(code, text.replace(code, changed) to "/new", script.toString() to script.mediaFolder)
            // What is typed is only text. It must not become code.
            script.mediaFolder = "/${D}{x}`\\'"
            for (again in listOf(script, HomebrewScript.parse(script.toBytes()))) assertEquals(code, "/${D}{x}`\\'" to "x", again.mediaFolder to again.name)
            script.mediaFolder = "/new"
            assertEquals(code, text.replace(code, changed), script.toString())
        }
    }

    /** A name that the script puts together cannot be edited as text. The names of other entries, which are deeper in the code, do not take its place. */
    @Test
    fun `leaves calculated names alone`() {
        for (code in listOf("`Doom ${D}{version}`", "title", "'Doom ' + version", "version > 1 ? 'Doom' : 'Doom 2'")) {
            val text = "function a() { return list.map(e => { return { mainText: 'inner' }; }); }\nreturn { mainText: $code, secondaryText: `Text` };"
            val script = HomebrewScript.parse(text)
            assertEquals(code, null to "Text", script.name to script.description)
            script.name = "New"
            assertEquals(code, text, script.toString())
            script.description = "`${D}{new}`"
            assertEquals(code, text.replace("`Text`", "`\\`\\${D}{new}\\``"), script.toString())
            assertEquals(code, "`${D}{new}`", script.description)
        }
    }

    private fun nameOf(code: String): String? = HomebrewScript.parse(code).name

    /** The word "mainText" can also be a value. Of several entries on the same level the first one with a fixed name counts. */
    @Test
    fun `takes no value for the name`() {
        val script = HomebrewScript.parse("return { icon: x ? mainText : 'other', mainText: 'Right' };")
        assertEquals("Right", script.name)
        script.name = "New"
        assertEquals("return { icon: x ? mainText : 'other', mainText: 'New' };", script.toString())
        assertEquals("Name", nameOf("const a = b ? mainText : 'x';\nreturn { info: { mainText: 'Name' } };"))
        assertEquals("Name", nameOf("function entry(rom) { return { mainText: rom.name }; }\nfunction main() { return { /* first */ mainText: 'Name' }; }"))
    }

    @Test
    fun `reads codes of characters`() {
        assertEquals("\uD83C\uDFAE \uD83C\uDFAE \uFFFD äA u{} u{110000} uXY", nameOf("return { mainText: '\\u{1F3AE} \\ud83c\\udfae \\ud83c \\u00e4\\x41 \\u{} \\u{110000} \\uXY' };"))
    }

    private fun argumentsOf(code: String): String = HomebrewScript.parse("const ARGS = ['-a'];\nreturn {};").apply { arguments = code }.toString()

    /** Without a new line the bracket would be a part of the comment, and the script would not start any more. */
    @Test
    fun `closes the arguments behind a comment`() {
        assertEquals("const ARGS = ['-b' // big\n];\nreturn {};", argumentsOf("'-b' // big"))
        val script = HomebrewScript.parse("const ARGS = [\n    '-a', // two\n    '-b' // last\n];\nreturn { mainText: 'x' };\n")
        assertEquals("'-a', // two\n    '-b' // last", script.arguments)
        script.arguments = "'-c', // two\n    '-b' // last"
        assertEquals("const ARGS = ['-c', // two\n    '-b' // last\n];\nreturn { mainText: 'x' };\n", script.toString())
        assertEquals("'-c', // two\n    '-b' // last", script.arguments)
        val variables = HomebrewScript.parse("let ENV = {A: 1}, B = 2;")
        variables.environment = "{A: 3} // {}"
        assertEquals("let ENV = {A: 3} // {}\n, B = 2;", variables.toString())
    }

    /** Only texts in backticks can go over several lines. */
    @Test
    fun `refuses line breaks in texts`() {
        for (code in listOf("'a\nb'", "\"a\nb\"", "'a', 'b\n'")) assertEquals("Arguments: A quotation mark is not closed.", errorOf { argumentsOf(code) })
        for (code in listOf("`a\nb`", "'a',\n'b'", "'a\\\nb'")) assertEquals("const ARGS = [$code];\nreturn {};", argumentsOf(code))
    }

    /** What a comment says does not have to be code. */
    @Test
    fun `takes any comment in the arguments`() {
        for (code in listOf("'-b' /* don't */", "'-b' /* :-) */", "// [1\n'-b'", "'-b', /* \" */ '-c'")) assertEquals("const ARGS = [$code];\nreturn {};", argumentsOf(code))
        assertEquals("Arguments: A bracket is not closed.", errorOf { argumentsOf("'-b' /* open") })
        assertEquals("Environment variables: A bracket is not closed.", errorOf { HomebrewScript.parse("const ENV = {};").environment = "{A: 1 // }" })
    }

    /** The file of another program can have a byte order mark, other line ends and letters that are not UTF-8. Only the new value may differ after a change. */
    @Test
    fun `keeps every byte of the file`() {
        fun latin(text: String): String = String(text.toByteArray(), Charsets.ISO_8859_1)
        val before = latin("\uFEFF// gr") + "\u00F6\u00DF" + latin("e\r\nconst\u00A0PAYLOAD\u00A0=\u00A0`${D}{window.workingDir}/ä.elf`;\r\nreturn { mainText: 'Player' }; // \uD83C\uDFAE ") + "\u00F0\u009F"
        val path = "/data/homebrew/Player/homebrew.js"
        server.put(path, before.toByteArray(Charsets.ISO_8859_1))
        val script = HomebrewScript.parse(server.data(path)!!)
        assertArrayEquals(server.data(path), script.toBytes())
        assertEquals("/ä.elf" to "Player", script.payload to script.name)
        // Outside of the file nobody sees the bytes that are no text.
        assertTrue(script.toString().startsWith("// gr\uFFFD\uFFFDe"))

        manager.connect(server.address, operation)
        val entry = manager.state.value.entries!!.single()
        assertEquals("Nothing has changed.", manager.save(entry, entry.values, operation))
        manager.save(entry, mapOf(ScriptField.Program to "/ö.elf"), operation)
        assertEquals(before.replace(latin("ä"), latin("ö")), server.data(path)!!.toString(Charsets.ISO_8859_1))
    }

    /** A script can also have the complete path of a place on the console. In that case nothing stands in front of it, and it begins like one of these places. */
    @Test
    fun `finds folders outside of the homebrew`() {
        val item = HomebrewItem("/data/homebrew/App", true)
        val cases = listOf(
            "'/mnt/usb0/roms/'" to "/mnt/usb0/roms",
            "\"/user/data/roms\"" to "/user/data/roms",
            "`/system_data/roms`" to "/system_data/roms",
            "/* the drive */ '/mnt/ext1//roms' // M.2" to "/mnt/ext1/roms",
            "'/data/homebrew/Other/roms'" to "/data/homebrew/Other/roms",
            // Everything else is in the folder of the homebrew.
            "window.workingDir + '/mnt/usb0/roms'" to "/data/homebrew/App/mnt/usb0/roms",
            "`${D}{window.workingDir}/mnt/usb0/roms`" to "/data/homebrew/App/mnt/usb0/roms",
            "`${D}{''}/mnt/usb0/roms`" to "/data/homebrew/App/mnt/usb0/roms",
            "DRIVE + '/mnt/roms'" to "/data/homebrew/App/mnt/roms",
            "'/mnt/usb0' + '/user/roms'" to "/data/homebrew/App/user/roms",
            "'/roms'" to "/data/homebrew/App/roms",
            "'/data/roms'" to "/data/homebrew/App/data/roms",
            "'/data/homebrew'" to "/data/homebrew/App/data/homebrew",
            "'mnt/usb0/roms'" to "/data/homebrew/App/mnt/usb0/roms",
        )
        for ((code, folder) in cases) {
            val script = HomebrewScript.parse("const PAYLOAD = $code;\nconst ROMDIR = $code;\nlet MEDIADIR = $code;")
            val entry = HomebrewEntry(item, script, null)
            assertEquals(code, listOf(folder, folder), HomebrewContent.entries.map { entry.folderOf(it) })
            assertEquals(code, folder, Homebrew.contentFolder(item, script.payload!!, script.isPayloadComplete))
            val help = if (folder.startsWith("/data/homebrew/App/")) INSIDE else ""
            for (field in listOf(ScriptField.Program, ScriptField.RomFolder, ScriptField.MediaFolder)) assertEquals(code, help, entry.helpOf(field, entry.values[field]!!))
        }
        // The help follows what the user types.
        val entry = HomebrewEntry(item, HomebrewScript.parse("const ROMDIR = '/roms';\nconst MEDIADIR = window.workingDir + '/media';\nconst ARGS = [];"), null)
        assertEquals(listOf(INSIDE, "", INSIDE), listOf("/roms", " /mnt/usb0/roms ", "/mnt").map { entry.helpOf(ScriptField.RomFolder, it) })
        assertEquals(INSIDE, entry.helpOf(ScriptField.MediaFolder, "/mnt/usb0/media"))
        assertEquals(ScriptField.Arguments.help, entry.helpOf(ScriptField.Arguments, "/mnt/usb0/roms"))
    }

    @Test
    fun `manages ROMs on a USB drive`() {
        server.put("/data/homebrew/Stick/homebrew.js", "const ROMDIR = '/mnt/usb0/roms/';\nreturn { mainText: 'Stick' };").put("/mnt/usb0/roms/a.zip", "1").put("/mnt/usb0/roms/a.jpg", "picture")
        manager.connect(server.address, operation)
        val entry = manager.state.value.entries!!.single()
        val roms = manager.files(entry, HomebrewContent.Roms, operation)
        assertEquals(listOf("/mnt/usb0/roms/a.zip"), roms.map { it.path })
        assertEquals("picture", manager.picture(entry, roms[0], operation)!!.toString(Charsets.UTF_8))
        val files = listOf("a.zip", "b.zip").map { name -> DiskFile(temporary.newFile(name).also { it.writeText("content of $name") }) }
        assertEquals("Already on the console: a.zip. Files with the same name are replaced.", manager.replaceQuestion(entry, HomebrewContent.Roms, roms, files))
        manager.upload(entry, HomebrewContent.Roms, files, operation)
        assertEquals("content of b.zip", server.text("/mnt/usb0/roms/b.zip"))
        assertFalse(server.exists("/data/homebrew/Stick/mnt"))
    }

    /** Most of the scripts that come with websrv call the variables ENV. */
    @Test
    fun `knows both names of the environment variables`() {
        val text = "const DIR = window.workingDir;\nconst ENV = {HOME: DIR,\n    LEVEL: \"1\"};\nreturn { mainText: 'x', onclick: async () => { return { env: ENV }; } };"
        val script = HomebrewScript.parse(text)
        assertEquals("{HOME: DIR,\n    LEVEL: \"1\"}", script.environment)
        script.environment = "{HOME: '/data'}"
        assertEquals("const DIR = window.workingDir;\nconst ENV = {HOME: '/data'};\nreturn { mainText: 'x', onclick: async () => { return { env: ENV }; } };", script.toString())
        assertEquals("{A: 1}", HomebrewScript.parse("const ENV = {B: 2};\nconst ENVVARS = {A: 1};").environment)
        assertNull(HomebrewScript.parse("const ENVIRONMENT = {B: 2};").environment)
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
        val player = HomebrewScript.parse("const MEDIADIR = `${D}{window.workingDir}/media`;")
        assertEquals("/data/homebrew/Emulator/media", Homebrew.contentFolder(first.item, player.mediaFolder!!, player.isMediaFolderComplete))
        val program = entries.first { it.name == "Program" }
        assertEquals("/mnt/usb0/homebrew/Program", program.item.path)
        assertTrue(program.values.isEmpty() && program.icon == null)
        assertEquals("/mnt/usb0/homebrew/Program/eboot.elf" to null, program.command?.program to first.command)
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

    /** The backup needs the file that the console has at this moment. The list can show an older icon, or none because it could not be read. */
    @Test
    fun `saves the original of the console before a change`() {
        putHomebrew()
        server.refused += "/data/homebrew/Emulator/sce_sys/icon0.png"
        manager.connect(server.address, operation)
        val entry = manager.state.value.entries!!.first { it.item.folderName == "Emulator" }
        assertNull(entry.icon)
        server.refused.clear()
        server.put(entry.item.iconPath, "newer icon")
        val backups = ConsoleBackups(DiskFolder(temporary.newFolder("backups")), temporary.newFolder("cache"))
        manager.keepOriginal(entry.item.iconPath, "test", "icon replaced", backups, operation)
        manager.replaceIcon(entry, "png".toByteArray(), operation)
        val backup = backups.list("test").single()
        assertEquals(listOf(BackupFile("icon0.png", entry.item.iconPath)) to "icon replaced", backup.files to backup.reason)
        ConsoleFtp.connect(server.address, operation).use { backup.restore(it, operation) }
        assertEquals("newer icon", server.text(entry.item.iconPath))
        // A new file has no original, so there is no empty backup.
        manager.keepOriginal("/data/homebrew/Emulator/roms/sub/B.png", "test", "picture replaced", backups, operation)
        assertEquals(1, backups.list("test").size)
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
            val program = "/data/homebrew/My App/eboot.elf"
            WebSrv.start("127.0.0.1", HomebrewCommand(program, listOf(program, "/roms/a b.zip", "back\\slash", "ä&=+*~()'!"), folder = "/data/homebrew/My App", isBackground = true), operation, web.port)
            assertEquals(values["websrv.start"], web.requests.last().path)
            WebSrv.launch(" 127.0.0.1 ", "PPSA01650", operation, web.port)
            assertEquals(values["websrv.launch"], web.requests.last().path)
            assertEquals("http://127.0.0.1:${web.port}/fs/", WebSrv.pageAddress("127.0.0.1", WebSrv.FILE_BROWSER, web.port))
            status = 503
            assertEquals("eboot.elf could not be started. Check that the file is on the console and not already running.", errorOf { WebSrv.start("127.0.0.1", HomebrewCommand("/a/eboot.elf"), operation, web.port) })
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
        const val D = "$"
        const val INSIDE = "Path inside the homebrew folder."
        const val SCRIPT = "const PAYLOAD = window.workingDir + '/eboot.elf';\nconst ROMDIR = window.workingDir + '/roms/';\nreturn { mainText: \"Emulator One\", secondaryText: text(), imgPath: '/icon.png' };\n"
    }
}
