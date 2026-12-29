package com.psmultitools.core.ps5

import com.psmultitools.core.ConsoleId
import com.psmultitools.core.io.DiskFile
import com.psmultitools.core.io.DiskFolder
import com.psmultitools.core.io.Operation
import com.psmultitools.core.io.StorageFile
import com.psmultitools.core.io.UserException
import com.psmultitools.core.io.readAll
import com.psmultitools.core.net.TestTcpServer
import com.psmultitools.core.ps5.TestReleases.Companion.zip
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
import java.io.IOException
import java.util.concurrent.CancellationException
import kotlin.concurrent.thread

@OptIn(ExperimentalStdlibApi::class)
class PayloadTest {
    @get:Rule
    val temporary = TemporaryFolder()

    private val log = ArrayList<String>()
    private val operation = Operation { log += it }
    private val values = Ps5Samples.values

    private fun errorOf(block: () -> Unit): String = assertThrows(UserException::class.java) { block() }.message.orEmpty()

    private fun file(name: String, data: ByteArray = name.toByteArray()): DiskFile = DiskFile(File(temporary.root, name).also { file ->
        file.parentFile!!.mkdirs().let { file.writeBytes(data) }
    })

    /** The start of an ELF file for a processor. */
    private fun elf(machine: Int) = ByteArray(64).also { data ->
        byteArrayOf(0x7F, 'E'.code.toByte(), 'L'.code.toByte(), 'F'.code.toByte()).copyInto(data)
        data[18] = machine.toByte()
    }

    @Test
    fun `knows payloads like the desktop program`() {
        val names = listOf("a.elf", "a.BIN", "a.jar", "a.Js", "a.lua", "a.txt", "elf")
        assertEquals(values["payloads.out"], names.joinToString("|") { name -> "$name:${PayloadFiles.isPayload(name).toString().replaceFirstChar { it.uppercase() }}:${PayloadFiles.defaultPort(name, 9021)}" })
        assertEquals(values["payloads.header"], PayloadFiles.mast1coreHeader(0x123456789A).toHexString(HexFormat.UpperCase))
    }

    @Test
    fun `finds payloads and warns about wrong ones`() {
        file("files/a.elf").file.setLastModified(1_000_000).let(::assertTrue)
        file("files/sub/b.bin").file.setLastModified(3_000_000).let(::assertTrue)
        file("files/sub/c.txt")
        file("files/d.lua").file.setLastModified(2_000_000).let(::assertTrue)
        assertEquals(listOf("b.bin", "d.lua", "a.elf"), PayloadFiles.find(DiskFolder(File(temporary.root, "files")), operation).map { it.name })
        assertNull(PayloadFiles.warning(file("good.elf", elf(0x3E)), ConsoleId.PS5))
        assertNull(PayloadFiles.warning(file("any.bin"), ConsoleId.PS5))
        assertEquals("The file has the extension .elf but is not an ELF file.", PayloadFiles.warning(file("short.elf"), ConsoleId.PS5))
        assertEquals("This is a program for the PS2. Send it to the mast1c0re loader on port 9045.", PayloadFiles.warning(file("ps2.elf", elf(8)), ConsoleId.PS5))
        assertEquals("This ELF file is not made for the PS4.", PayloadFiles.warning(file("arm.elf", elf(0xB7)), ConsoleId.PS4))
    }

    @Test
    fun `sends the list in its order`() {
        TestTcpServer.receiver().use { first ->
            TestTcpServer.receiver().use { second ->
                val files = listOf("a.elf" to elf(0x3E), "b.bin" to ByteArray(200_000) { it.toByte() }, "game.elf" to elf(8)).associate { (name, data) -> name to file(name, data) }
                var saved = ""
                val queue = PayloadQueue({ files[it] }) { saved = it }
                assertEquals("a.txt is not a payload. ELF, BIN, JAR, JS and LUA files can be sent.", queue.add("x", file("a.txt"), ConsoleId.PS5))
                assertEquals("Add a payload first.", errorOf { queue.run("127.0.0.1", first.port, ConsoleId.PS5, operation) })
                files.forEach { (name, file) -> assertNull(queue.add(name, file, ConsoleId.PS5)) }
                val items = queue.items.value
                assertEquals(listOf(null, null, "This is a program for the PS2. Send it to the mast1c0re loader on port 9045."), items.map { it.hint })
                queue.setPort(items[2].id, PayloadFiles.MAST1CORE_PORT)
                assertTrue(queue.items.value[2].usesHeader)
                queue.setPort(items[2].id, second.port)
                queue.setDelay(items[1].id, 1)
                queue.move(items[1].id, down = false)
                queue.move(items[1].id, down = false)
                queue.move(items[2].id, down = true)
                fun line(name: String, delay: Int, port: Int, header: Boolean) = """{"Path":"$name","Name":"$name","Delay":$delay,"Port":$port,"Header":$header}"""
                assertEquals("[${line("b.bin", 1, 0, false)},${line("a.elf", 0, 0, false)},${line("game.elf", 0, second.port, true)}]", saved)

                assertEquals("3 payloads were sent.", queue.run(" 127.0.0.1 ", first.port, ConsoleId.PS5, operation))
                assertTrue(queue.items.value.all { it.state == PayloadState.Sent })
                assertArrayEquals(files.getValue("b.bin").file.readBytes(), first.awaitReceived(2)[0])
                assertArrayEquals(elf(0x3E), first.awaitReceived(2)[1])
                assertArrayEquals(PayloadFiles.mast1coreHeader(64) + elf(8), second.awaitReceived(1)[0])
                assertTrue("b.bin was sent to 127.0.0.1:${first.port}." in log)

                val other = PayloadQueue({ key -> if (key == "a.elf") throw IOException("gone") else files[key] })
                other.load(saved, ConsoleId.PS5)
                assertEquals(listOf("b.bin", "a.elf", "game.elf"), other.items.value.map { it.name })
                assertEquals(listOf(1, 0, 0), other.items.value.map { it.delay })
                assertEquals(listOf(null, null, second.port), other.items.value.map { it.port })
                assertEquals("This file does not exist anymore.", other.items.value[1].hint)
                assertEquals("a.elf does not exist anymore. Remove the line or choose the file again.", errorOf { other.run("127.0.0.1", first.port, ConsoleId.PS5, operation) })
                assertEquals(2, first.connections.get())
                other.remove(other.items.value[1].id)
                assertEquals("b.bin: enter a port from 1 to 65535.", errorOf { other.run("127.0.0.1", 0, ConsoleId.PS5, operation) })
                assertTrue(files.getValue("b.bin").file.delete())
                other.check(ConsoleId.PS5)
                assertEquals("This file does not exist anymore.", other.items.value[0].hint)
                for (text in listOf(null, "", "{", "{}", "[1,{}]")) assertTrue(other.also { it.load(text, ConsoleId.PS5) }.items.value.isEmpty())
            }
        }
    }

    @Test
    fun `stops at the first error and asks again for GoldHEN`() {
        val queue = PayloadQueue({ null })
        listOf("a.bin", "b.bin").forEach { assertNull(queue.add(it, file(it), ConsoleId.PS4)) }
        val port = TestTcpServer { }.use { it.port }
        val error = errorOf { queue.run("127.0.0.1", port, ConsoleId.PS4, operation) }
        assertEquals("a.bin: No connection to 127.0.0.1:$port. Check the address and that the service on the console is running. The payloads after it were not sent.", error)
        assertEquals(listOf(PayloadState.Failed, PayloadState.Waiting), queue.items.value.map { it.state })

        var server: TestTcpServer? = null
        var questions = 0
        try {
            val message = queue.run("127.0.0.1", port, ConsoleId.PS4, operation) { question ->
                questions++
                assertTrue(question, question.startsWith("The PS4 refuses the connection for a.bin. GoldHEN turns its BinLoader off"))
                server = TestTcpServer.receiver(port)
                true
            }
            assertEquals("2 payloads were sent.", message)
            assertEquals(1, questions)
            assertEquals(listOf("a.bin", "b.bin"), server!!.awaitReceived(2).map { it.toString(Charsets.UTF_8) })
        } finally {
            server?.close()
        }
        // The question is only for the PS4.
        assertThrows(UserException::class.java) { queue.run("127.0.0.1", port, ConsoleId.PS5, operation) { error("asked") } }
    }

    @Test
    fun `can be cancelled while it waits`() {
        val queue = PayloadQueue({ null })
        assertNull(queue.add("a.bin", file("a.bin"), ConsoleId.PS5))
        queue.setDelay(queue.items.value[0].id, 99_999)
        assertEquals(PayloadQueue.MAX_DELAY, queue.items.value[0].delay)
        val job = Operation()
        thread { Thread.sleep(200); job.cancel() }
        val start = System.nanoTime()
        assertThrows(CancellationException::class.java) { queue.run("127.0.0.1", 1, ConsoleId.PS5, job) }
        assertTrue(System.nanoTime() - start < 2_000_000_000)
        assertEquals(PayloadState.Waiting, queue.items.value[0].state)
        assertEquals("a.bin will be sent in 3600 s", job.progress.value.status)
    }

    @Test
    fun `sends PS2 games with a header`() {
        TestTcpServer.receiver().use { server ->
            val game = file("game.iso", ByteArray(100_000) { 5 })
            assertEquals("game.iso (97.7 KB) will be sent to the PS5 at console. The network game loader has to be running there.", Ps2GameSender.question(game, ConsoleId.PS5, "console"))
            assertEquals("The game was sent. Send the config file now if the game needs one.", Ps2GameSender.sendGame(game, "127.0.0.1", operation, server.port))
            assertEquals("The config file was sent.", Ps2GameSender.sendConfig(file("game.conf"), "127.0.0.1", operation, server.port))
            val received = server.awaitReceived(2)
            assertArrayEquals(PayloadFiles.mast1coreHeader(100_000) + ByteArray(100_000) { 5 }, received[0])
            assertEquals(12 + 9, received[1].size)
        }
    }

    private fun StorageFile.text() = open().use { it.readAll() }.toString(Charsets.UTF_8)

    @Test
    fun `keeps the newest version of a payload`() {
        val files = hashMapOf("a/b" to ("v1" to "one".toByteArray()))
        val source = TestReleases(files)
        val store = PayloadStore(DiskFolder(File(temporary.root, "store")), source)
        assertEquals("one", store.get("a/b", "tool-*.bin", operation).text())
        assertEquals("one", store.get("a/b", "tool-*.bin", operation).text())
        assertEquals(1, source.loads)
        files["a/b"] = "v2/x" to "two".toByteArray()
        assertEquals("two", store.get("a/b", "tool-*.bin", operation).text())
        assertEquals(listOf("v2_x"), File(temporary.root, "store/a b tool-").list()!!.toList().map { it.replace(Regex("[^0-9a-z]"), "_") })

        // Without internet the last version is enough.
        source.problem = IOException("no internet")
        assertEquals("two", store.get("a/b", "tool-*.bin", operation).text())
        assertTrue(log.any { it.startsWith("The newest version of a/b could not be looked up.") } && log.last().startsWith("Version v2") && log.last().endsWith("from an earlier download is used."))
        assertEquals("tool.bin could not be downloaded from c/d on GitHub. Check the internet connection.", errorOf { store.get("c/d", "tool.bin", operation) })
        source.problem = CancellationException()
        assertThrows(CancellationException::class.java) { store.get("a/b", "tool-*.bin", operation) }

        // A broken download does not replace the version that works.
        source.problem = null
        files["a/b"] = "v3" to "three".toByteArray()
        source.breaks = true
        assertThrows(IOException::class.java) { store.get("a/b", "tool-*.bin", operation) }
        source.problem = UserException("moved")
        assertEquals("two", store.get("a/b", "tool-*.bin", operation).text())
        source.problem = null
        source.breaks = false
        assertEquals("three", store.get("a/b", "tool-*.bin", operation).text())
    }

    @Test
    fun `keeps the payloads of a release apart`() {
        val files = hashMapOf("a/b" to ("v1" to "game".toByteArray()))
        val store = PayloadStore(DiskFolder(File(temporary.root, "store")), TestReleases(files))
        assertEquals("game", store.get("a/b", "dump-game.elf", operation).text())
        files["a/b"] = "v1" to "shell".toByteArray()
        assertEquals("shell", store.get("a/b", "dump-shell.elf", operation).text())
        assertEquals("game", store.get("a/b", "dump-game.elf", operation).text())
    }

    @Test
    fun `takes the payload out of an archive`() {
        val files = hashMapOf("a/b" to ("v1" to zip("readme.txt" to "text", "other.elf" to "other", "bin/kstuff-toggle.elf" to "payload", "download0.dat" to "data")))
        val store = PayloadStore(DiskFolder(File(temporary.root, "store")), TestReleases(files))
        assertEquals("payload", store.get("a/b", "kstuff-toggle.zip", operation).text())
        assertEquals("data", store.get("a/b", "Y2JB_download0_*.zip", operation).text())
        files["a/b"] = "v2" to zip("readme.txt" to "text")
        assertEquals("kstuff-toggle.zip contains no payload.", errorOf { store.get("a/b", "kstuff-toggle.zip", operation) })
        // Names that lead out of the folder are refused.
        files["a/b"] = "v3" to zip("../../evil.elf" to "x")
        val result = runCatching { store.get("a/b", "kstuff-toggle.zip", operation) }
        assertFalse(File(temporary.root, "store/evil.elf").exists() || File(temporary.root, "evil.elf").exists())
        assertTrue(result.exceptionOrNull().toString(), result.isFailure && result.exceptionOrNull() is UserException)
        for (data in listOf(zip("a.elf" to "payload").copyOf(40), zip("a.elf" to "x".repeat(5000)).also { it.fill(0x55, 40, 60) })) {
            files["a/b"] = "v4" to data
            assertThrows(UserException::class.java) { store.get("a/b", "kstuff-toggle.zip", operation) }
        }
    }

    @Test
    fun `runs the actions of the status page`() {
        val store = PayloadStore(DiskFolder(File(temporary.root, "store")), TestReleases(hashMapOf("EchoStretch/kstuff-toggle" to ("v1" to zip("kstuff-toggle.elf" to "toggle")))))
        TestTcpServer.receiver().use { server ->
            assertEquals("kstuff was turned off or on. Send the payload again to change back.", QuickAction.ToggleKstuff.send(null, "127.0.0.1", server.port, store, operation))
            assertTrue(QuickAction.SpoofFirmware.send(file("spoof.elf"), "127.0.0.1", server.port, store, operation).startsWith("The PS5 shows the highest firmware version now."))
            assertEquals(listOf("toggle", "spoof.elf"), server.awaitReceived(2).map { it.toString(Charsets.UTF_8) })
        }
        assertThrows(IllegalArgumentException::class.java) { QuickAction.SpoofFirmware.send(null, "127.0.0.1", 1, store, operation) }
        assertEquals("spoof.elf is missing", BundledPayload.Spoofer.missingTitle)
        assertEquals("The file spoof.elf does not exist. It was part of PS Multi Tools 16.", BundledPayload.Spoofer.missingText)
        assertEquals("Download the newest version from github.com/EchoStretch/kstuff-toggle or choose the file.", BundledPayload.KstuffToggle.missingText)
        for (action in QuickAction.entries) assertTrue(action.title.isNotEmpty() && action.help.isNotEmpty() && action.button.isNotEmpty())
    }
}
