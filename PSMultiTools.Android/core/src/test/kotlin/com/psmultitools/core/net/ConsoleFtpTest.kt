package com.psmultitools.core.net

import com.psmultitools.core.io.DiskFolder
import com.psmultitools.core.io.MemorySource
import com.psmultitools.core.io.Operation
import com.psmultitools.core.io.StorageFile
import com.psmultitools.core.io.UserException
import com.psmultitools.core.io.fileAt
import com.psmultitools.core.io.quietly
import com.psmultitools.core.io.readAll
import com.psmultitools.core.io.walk
import com.psmultitools.core.io.write
import org.junit.After
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertThrows
import org.junit.Assert.assertTrue
import org.junit.Assume.assumeTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import java.net.InetAddress
import java.net.ServerSocket
import java.util.concurrent.CancellationException
import kotlin.concurrent.thread
import kotlin.random.Random

class ConsoleFtpTest {
    @get:Rule
    val temporary = TemporaryFolder()

    private val server = TestFtpServer()
    private val operation = Operation()
    private var connection: ConsoleFtp? = null
    private val ftp: ConsoleFtp get() = connection ?: ConsoleFtp.connect(server.address, operation).also { connection = it }
    private val local: DiskFolder get() = DiskFolder(temporary.root)

    @After
    fun close() {
        connection?.close()
        server.close()
    }

    private fun bytes(count: Int, seed: Int = count) = Random(seed).nextBytes(count)

    private fun errorOf(block: () -> Unit): String = assertThrows(UserException::class.java) { block() }.message.orEmpty()

    private fun localPaths() = local.walk().map { it.first }.toList()

    @Test
    fun `lists folders first and sorts by name`() {
        server.put("/data/b.txt", "12345").put("/data/A.txt", "1").folder("/data/zoo").folder("/data/Apps").put("/data/größe 100%20.bin", "123").put("/data/a;b=c.txt", "")
        val entries = ftp.list("/data/", operation)
        assertEquals(listOf("Apps", "zoo", "A.txt", "a;b=c.txt", "b.txt", "größe 100%20.bin"), entries.map { it.name })
        assertEquals(listOf(true, true, false, false, false, false), entries.map { it.isFolder })
        assertEquals(5L, entries.first { it.name == "b.txt" }.size)
        assertEquals("/data/b.txt", entries.first { it.name == "b.txt" }.path)
        assertEquals(1_767_268_800_000L, entries.first { it.name == "b.txt" }.modified)
    }

    @Test
    fun `lists the same without MLSD`() {
        server.put("/data/b c.txt", "12345").folder("/data/zoo").link("/data/link", "/data/zoo")
        val expected = ftp.list("/data", operation).map { Triple(it.name, it.isFolder, it.size) }
        for (change in listOf<TestFtpServer.() -> Unit>({ hasMlsd = false }, { hasMlsd = true; refusesMlsd = true })) {
            server.change()
            ConsoleFtp.connect(server.address, operation).use { other ->
                val entries = other.list("/data", operation)
                assertEquals(expected, entries.map { Triple(it.name, it.isFolder, it.size) })
                assertTrue(entries.first { it.name == "link" }.isLink)
                assertEquals(listOf(644, 755), entries.filter { !it.isLink }.map { it.mode }.sortedBy { it })
                assertEquals("root", entries.first { !it.isLink }.owner)
            }
        }
    }

    @Test
    fun `asks for rights only when they are needed`() {
        server.put("/data/a.txt", "1").put("/data/b.txt", "2")
        server.node("/data/b.txt")!!.mode = 777
        assertNull(ftp.list("/data", operation).first().mode)
        assertEquals(listOf<Int?>(644, 777), ftp.list("/data", operation, withRights = true).map { it.mode })
        assertEquals(1, server.commands.count { it == "LIST" })
        server.hasRights = true
        assertEquals(listOf<Int?>(644, 777), ftp.list("/data", operation, withRights = true).map { it.mode })
        assertEquals(1, server.commands.count { it == "LIST" })
    }

    @Test
    fun `names the reason of the console`() {
        assertEquals("/missing could not be listed. The console answered: 550 No such file or directory", errorOf { ftp.list("/missing", operation) })
        assertEquals("/a could not be deleted. The console answered: 550 No such file or directory", errorOf { ftp.deleteFile("/a", operation) })
        // The connection is still in step.
        assertEquals(emptyList<FtpEntry>(), ftp.list("/", operation))
        assertEquals(1, server.connections.get())
    }

    @Test
    fun `finds files and folders`() {
        server.put("/data/a.txt", "abc")
        assertEquals(3L, ftp.find("/data/a.txt", operation)?.size)
        assertEquals(true, ftp.find("/data", operation)?.isFolder)
        assertEquals("/", ftp.find("/", operation)?.path)
        assertNull(ftp.find("/data/A.txt", operation))
        assertNull(ftp.find("/none/a.txt", operation))
        assertTrue(ftp.exists("/data/a.txt", operation))
    }

    @Test
    fun `reads and writes small files`() {
        val data = bytes(300_000)
        server.put("/data/a.bin", data)
        assertArrayEquals(data, ftp.read("/data/a.bin", operation))
        assertNull(ftp.read("/data/b.bin", operation))
        assertNull(ftp.read("/none/b.bin", operation))
        assertEquals("/data/a.bin is larger than 1.00 KB.", errorOf { ftp.read("/data/a.bin", operation, maxSize = 1024) })
        assertArrayEquals(data, ftp.read("/data/a.bin", operation))

        ftp.write("/user/new/folder/x.ini", "abc".toByteArray(), operation)
        assertEquals("abc", server.text("/user/new/folder/x.ini"))
        ftp.write("/user/new/folder/x.ini", ByteArray(0), operation)
        assertEquals("", server.text("/user/new/folder/x.ini"))
        // The file is written in place, so it keeps its permissions on a real console.
        assertFalse(server.commands.any { it.startsWith("RNFR") })
    }

    @Test
    fun `reports a full console`() {
        server.folder("/data").space = 1000
        val error = errorOf { ftp.write("/data/a.bin", bytes(5000), operation) }
        assertEquals("/data/a.bin could not be written. The console answered: 552 No space left on device", error)
        assertTrue(errorOf { ftp.uploadFile(MemorySource(bytes(3_000_000)), "/data/b.bin", operation) }.contains("552 No space left on device"))
        assertFalse(server.exists("/data/b.bin.part"))
    }

    @Test
    fun `downloads a file with progress`() {
        val data = bytes(3_000_001)
        server.put("/data/game.pkg", data)
        val file = ftp.downloadFile("/data/game.pkg", local, "copy.pkg", operation)
        assertArrayEquals(data, file.open().use { it.readAll() })
        assertEquals(1.0, operation.progress.value.fraction!!, 0.0)
        assertEquals(listOf("copy.pkg"), localPaths())
        assertEquals("/data/none does not exist on the console.", errorOf { ftp.downloadFile("/data/none", local, "x", operation) })
        assertEquals("/data is a folder, not a file.", errorOf { ftp.downloadFile("/data", local, "x", operation) })
        assertEquals(listOf("copy.pkg"), localPaths())
    }

    @Test
    fun `continues a download after lost connections`() {
        val data = bytes(2_000_000)
        server.put("/data/game.pkg", data)
        for (resets in listOf(false, true)) {
            server.resets = resets
            server.dropAfter = 300_000
            server.drops.set(5)
            server.commands.clear()
            val file = ftp.downloadFile("/data/game.pkg", local, "game.pkg", operation)
            assertArrayEquals(data, file.open().use { it.readAll() })
            assertEquals(0, server.drops.get())
            assertTrue(server.commands.count { it.startsWith("REST ") } >= 4)
        }
    }

    @Test
    fun `continues a download after a lost data connection`() {
        val data = bytes(900_000)
        server.put("/data/game.pkg", data)
        server.dropsOnlyData = true
        server.dropAfter = 300_000
        server.drops.set(2)
        assertArrayEquals(data, ftp.downloadFile("/data/game.pkg", local, "game.pkg", operation).open().use { it.readAll() })
    }

    @Test
    fun `starts a download again when the server does not know REST`() {
        val data = bytes(900_000)
        server.put("/data/game.pkg", data).hasRest = false
        server.dropAfter = 500_000
        server.drops.set(2)
        assertArrayEquals(data, ftp.downloadFile("/data/game.pkg", local, "game.pkg", operation).open().use { it.readAll() })
    }

    @Test
    fun `gives up when no data arrives any more`() {
        server.put("/data/game.pkg", bytes(100_000))
        server.dropAfter = 0
        server.drops.set(100)
        assertEquals("game.pkg could not be downloaded. The connection to 127.0.0.1:${server.port} was lost.", errorOf { ftp.downloadFile("/data/game.pkg", local, "game.pkg", operation) })
        assertEquals(96, server.drops.get())
        assertEquals(emptyList<String>(), localPaths())
    }

    @Test
    fun `downloads a folder`() {
        val big = bytes(700_000)
        server.put("/data/app/eboot.bin", big).put("/data/app/sce_sys/param.json", "{}").put("/data/app/sce_sys/empty", "").folder("/data/app/leer").put("/system/secret", "x")
        server.link("/data/app/link", "/system")
        val lines = mutableListOf<String>()
        val result = ftp.downloadFolder("/data/app", local, Operation { lines += it })
        assertEquals(FtpFolderResult(3, 700_002, 0, emptyList()), result)
        assertEquals(listOf("eboot.bin", "leer", "sce_sys", "sce_sys/empty", "sce_sys/param.json"), localPaths())
        assertArrayEquals(big, local.fileAt("eboot.bin")!!.open().use { it.readAll() })
        assertEquals(listOf("/data/app/link is a link and was left out."), lines)

        server.put("/data/app/sce_sys/param.json", "{ }")
        assertEquals(FtpFolderResult(1, 3, 2, emptyList()), ftp.downloadFolder("/data/app", local, operation, skipComplete = true))
        assertEquals(FtpFolderResult(1, 700_000, 0, emptyList()), ftp.downloadFolder("/data/app", local, operation) { it.name == "eboot.bin" })
    }

    @Test
    fun `tries all files of a folder`() {
        server.put("/data/a", "1").put("/data/b", "22").put("/data/c", "333")
        server.refused += "/data/b"
        val result = ftp.downloadFolder("/data", local, operation, keepGoing = true)
        assertEquals(2, result.files)
        assertEquals(4L, result.bytes)
        assertEquals(listOf(FtpFailure("/data/b", "b could not be downloaded. The console answered: 550 Permission denied")), result.failures)
        assertEquals(listOf("a", "c"), localPaths())
        val error = errorOf { ftp.downloadFolder("/data", local, operation) }
        assertEquals("1 of 3 files could not be downloaded. /data/b. b could not be downloaded. The console answered: 550 Permission denied", error)
    }

    @Test
    fun `uploads a file under another name first`() {
        val data = bytes(2_500_000)
        server.put("/data/pkg/game.pkg", "old")
        var wasOldFileThere = false
        server.onCommand = { if (it.startsWith("RNFR")) wasOldFileThere = server.text("/data/pkg/game.pkg") == "old" }
        ftp.uploadFile(MemorySource(data), "/data/pkg/game.pkg", operation)
        assertTrue(wasOldFileThere)
        assertArrayEquals(data, server.data("/data/pkg/game.pkg"))
        assertEquals(listOf("/data", "/data/pkg", "/data/pkg/game.pkg"), server.paths)
        // Missing folders are created.
        ftp.uploadFile(MemorySource(ByteArray(0)), "/mnt/usb0/a/b/empty.bin", operation)
        assertEquals("", server.text("/mnt/usb0/a/b/empty.bin"))
    }

    @Test
    fun `continues an upload after lost connections`() {
        val data = bytes(2_000_000)
        server.folder("/data")
        for (resets in listOf(false, true)) {
            server.resets = resets
            server.dropAfter = 400_000
            server.drops.set(4)
            server.commands.clear()
            ftp.uploadFile(MemorySource(data), "/data/game.pkg", operation)
            assertArrayEquals(data, server.data("/data/game.pkg"))
            assertTrue(server.commands.any { it.startsWith("APPE ") })
            assertEquals(listOf("/data", "/data/game.pkg"), server.paths)
        }
    }

    @Test
    fun `starts an upload again when the server does not know APPE`() {
        val data = bytes(900_000)
        server.folder("/data").hasAppend = false
        server.dropAfter = 500_000
        server.drops.set(1)
        ftp.uploadFile(MemorySource(data), "/data/game.pkg", operation)
        assertArrayEquals(data, server.data("/data/game.pkg"))
        assertEquals(2, server.commands.count { it.startsWith("STOR ") })
    }

    @Test
    fun `does not check the size of signed programs`() {
        val program = byteArrayOf(0x4F, 0x15, 0x3D, 0x1D) + bytes(1000)
        server.folder("/data").listedSizes["/data/eboot.bin.part"] = 700
        server.listedSizes["/data/eboot.bin"] = 700
        ftp.uploadFile(MemorySource(program), "/data/eboot.bin", operation)
        ftp.write("/data/eboot.bin", program, operation)
        assertArrayEquals(program, server.data("/data/eboot.bin"))
        server.listedSizes["/data/a.bin"] = 700
        assertEquals("Only 700 of 1000 bytes of a.bin arrived. Check the free space on the console.", errorOf { ftp.write("/data/a.bin", bytes(1000), operation) })
    }

    @Test
    fun `uploads a folder`() {
        local.folder("app").folder("sce_sys").write("param.json", "{}".toByteArray())
        local.folder("app").folder("leer")
        local.folder("app").write("eboot.bin", bytes(600_000))
        server.put("/data/homebrew/app/eboot.bin", "old")
        val result = ftp.uploadFolder(local.folder("app"), "/data/homebrew/app", operation)
        assertEquals(FtpFolderResult(2, 600_002, 0, emptyList()), result)
        assertEquals(listOf("eboot.bin", "leer", "sce_sys", "sce_sys/param.json").map { "/data/homebrew/app/$it" }, server.paths.filter { it.startsWith("/data/homebrew/app/") })
        assertEquals(600_000, server.data("/data/homebrew/app/eboot.bin")!!.size)

        server.refused += "/data/homebrew/app/eboot.bin.part"
        val partial = ftp.uploadFolder(local.folder("app"), "/data/homebrew/app", operation, keepGoing = true)
        assertEquals(1, partial.files)
        assertEquals("/data/homebrew/app/eboot.bin", partial.failures.single().path)
        assertEquals("Only the bytes of complete files count.", 2L, partial.bytes)
    }

    @Test
    fun `renames files and folders`() {
        server.put("/data/a.txt", "new").put("/data/b.txt", "old").put("/data/folder/x", "1")
        ftp.rename("/data/a.txt", "/data/b.txt", operation)
        assertEquals("new", server.text("/data/b.txt"))
        assertFalse(server.exists("/data/a.txt"))
        ftp.rename("/data/folder", "/data/other", operation)
        assertEquals("1", server.text("/data/other/x"))
        assertEquals("/data/none could not be renamed. The console answered: 550 No such file or directory", errorOf { ftp.rename("/data/none", "/data/c", operation) })
    }

    @Test
    fun `replaces a file when the console refuses it`() {
        server.replacesFiles = false
        for (twice in listOf(false, true)) {
            server.answersTwice = twice
            server.put("/data/a.txt", "new").put("/data/b.txt", "old").folder("/data/folder")
            ftp.rename("/data/a.txt", "/data/b.txt", operation)
            assertEquals("new", server.text("/data/b.txt"))
            assertFalse(server.exists("/data/a.txt"))
            // The answers are still in step.
            assertEquals(listOf("folder", "b.txt"), ftp.list("/data", operation).map { it.name })
        }
        assertEquals("/data/b.txt could not be renamed to folder. The console refused it.", errorOf { ftp.rename("/data/b.txt", "/data/folder", operation) })
        assertEquals("new", server.text("/data/b.txt"))
    }

    @Test
    fun `deletes a folder but nothing behind a link`() {
        for (hidden in listOf(false, true)) {
            server.hidesLinks = hidden
            server.put("/user/save/keep.dat", "1").put("/data/app/a/b/c.txt", "1").put("/data/app/d.txt", "2").folder("/data/app/empty").link("/data/app/save", "/user/save").link("/data/app/file", "/user/save/keep.dat")
            ftp.deleteFolder("/data/app", operation)
            assertEquals(listOf("/data", "/user", "/user/save", "/user/save/keep.dat"), server.paths)
        }
        assertEquals("The root folder of the console cannot be deleted.", errorOf { ftp.deleteFolder("/", operation) })
        assertEquals("/data/none could not be listed. The console answered: 550 No such file or directory", errorOf { ftp.deleteFolder("/data/none", operation) })
    }

    @Test
    fun `lists a tree without endless links`() {
        server.put("/data/a/b/c.txt", "1").link("/data/a/loop", "/data").put("/data/skip/x", "1")
        assertEquals(listOf("/data/a", "/data/a/b", "/data/a/b/c.txt", "/data/a/loop"), ftp.listTree("/data", operation) { it.name != "skip" }.map { it.path })
        server.hidesLinks = true
        val lines = mutableListOf<String>()
        val tree = ftp.listTree("/data/a", Operation { lines += it }) { it.name != "skip" && it.name != "b" }
        assertTrue(tree.size in 60..200)
        assertTrue(lines.single().endsWith("is nested too deeply and was left out."))
    }

    @Test
    fun `sends raw commands`() {
        server.put("/data/a.elf", "1")
        assertEquals("Permissions changed.", ftp.sendCommand("SITE CHMOD 755 /data/a.elf", operation))
        assertEquals(755, server.node("/data/a.elf")!!.mode)
        assertEquals("The console refused the command MTRW. The console answered: 502 Command not implemented.", errorOf { ftp.sendCommand("MTRW", operation) })
        assertEquals(false to "Command not implemented.", ftp.tryCommand("MTRW", operation))
        assertEquals("Names with line breaks cannot be used on the console.", errorOf { ftp.deleteFile("/data/a\r\nDELE /data/a.elf", operation) })
        assertTrue(server.exists("/data/a.elf"))
    }

    @Test
    fun `connects again after the console was away`() {
        server.put("/data/a.txt", "abc")
        assertTrue(ftp.exists("/data/a.txt", operation))
        server.disconnectAll()
        assertEquals("abc", ftp.read("/data/a.txt", operation)?.toString(Charsets.UTF_8))
        assertEquals(2, server.connections.get())
        assertTrue(ftp.isAlive(operation))
        server.close()
        assertFalse(ftp.isAlive(operation))
        assertEquals("No connection to 127.0.0.1:${server.port}. Start the FTP payload on the console and check the address.", errorOf { ftp.list("/", operation) })
    }

    @Test
    fun `checks the login`() {
        server.user = "ps5"
        server.password = "geheim"
        ConsoleFtp.connect(server.address, operation).close()
        val error = errorOf { ConsoleFtp.connect(server.address.copy(password = "falsch"), operation) }
        assertEquals("The FTP server at 127.0.0.1:${server.port} refused the user name or password.", error)
        assertEquals("Enter the IP address of the console first.", errorOf { ConsoleFtp.connect(FtpAddress(" ", 2121), operation) })
        assertEquals("192.168.0 is not a valid IP address.", errorOf { ConsoleFtp.connect(FtpAddress("192.168.0", 2121), operation) })
    }

    @Test
    fun `finds the port of the server`() {
        val closed = ServerSocket(0, 1, InetAddress.getByName("127.0.0.1")).use { it.localPort }
        ConsoleFtp.connectToAny(server.address, operation).use { assertEquals(server.port, it.port) }
        // A program of this PC that uses one of the two usual ports is left alone.
        assumeTrue(TestFtpServer.usualPortsAreFree())
        val error = errorOf { ConsoleFtp.connectToAny(server.address.copy(port = closed), operation) }
        assertEquals("No FTP server answers at 127.0.0.1, ports $closed, 2121, 1337. Start the FTP payload on the console and check the address.", error)
    }

    @Test
    fun `cancels a download and stays usable`() {
        server.put("/data/game.pkg", bytes(4_000_000)).delay = 50
        val job = Operation()
        thread { Thread.sleep(400); job.cancel() }
        val start = System.nanoTime()
        assertThrows(CancellationException::class.java) { ftp.downloadFile("/data/game.pkg", local, "game.pkg", job) }
        assertTrue((System.nanoTime() - start) / 1_000_000 < 1500)
        assertEquals(emptyList<String>(), localPaths())
        server.delay = 0
        assertTrue(ftp.exists("/data/game.pkg", operation))
    }

    @Test
    fun `cancels an upload and removes the partial file`() {
        server.folder("/data").delay = 50
        val job = Operation()
        thread { Thread.sleep(400); job.cancel() }
        assertThrows(CancellationException::class.java) { ftp.uploadFile(MemorySource(bytes(20_000_000)), "/data/game.pkg", job) }
        Thread.sleep(300)
        assertEquals(listOf("/data"), server.paths)
        server.delay = 0
        assertEquals(emptyList<FtpEntry>(), ftp.list("/data", operation))
    }

    @Test
    fun `keeps spaces at the ends of names`() {
        server.put("/data/a", "short").put("/data/a ", "long").put("/data/ b", "front").put("/data/dir /x", "1")
        assertEquals(listOf("dir ", " b", "a", "a "), ftp.list("/data", operation).map { it.name })
        assertEquals("/data/a ", ftp.list("/data", operation).last().path)
        assertEquals("long", ftp.read("/data/a ", operation)?.toString(Charsets.UTF_8))
        ftp.deleteFile("/data/a ", operation)
        assertEquals("short", server.text("/data/a"))
        ftp.deleteFolder("/data/dir ", operation)
        assertEquals(listOf("/data", "/data/ b", "/data/a"), server.paths)
    }

    /** Such files have the same name on this device. None may take the place of the other, also not when the download continues later. */
    @Test
    fun `downloads files whose names differ only in a space`() {
        val paths = listOf("/data/a", "/data/a ", "/data/ a", "/data/A", "/data/dir/x.txt", "/data/dir /x.txt")
        for (path in paths) server.put(path, path)
        for (run in 0 until 2) {
            val result = ftp.downloadFolder("/data", local, operation, skipComplete = true)
            assertEquals(if (run == 0) 6 to 0 else 0 to 6, result.files to result.skipped)
            val files = local.walk().map { it.second }.filterIsInstance<StorageFile>().toList()
            assertEquals(paths.sorted(), files.map { file -> file.open().use { String(it.readAll()) } }.sorted())
        }
    }

    @Test
    fun `accepts a rename whose answer was lost`() {
        server.put("/data/a.txt", "new")
        ftp.exists("/", operation)
        var isFirst = true
        server.onCommand = {
            if (it.startsWith("RNTO") && isFirst) {
                isFirst = false
                // The server renames, but its answer does not arrive.
                server.move("/data/a.txt", "/data/b.txt")
                server.disconnectAll()
            }
        }
        ftp.rename("/data/a.txt", "/data/b.txt", operation)
        assertEquals("new", server.text("/data/b.txt"))
    }

    @Test
    fun `accepts deletions whose answer was lost`() {
        server.put("/data/a/b.txt", "1").put("/data/a/c.txt", "1").put("/data/d.txt", "1")
        ftp.exists("/", operation)
        // The server loses the connection after every single deletion.
        server.onDeleted = { server.disconnectAll() }
        ftp.deleteFile("/data/d.txt", operation)
        ftp.deleteFolder("/data/a", operation)
        assertEquals(listOf("/data"), server.paths)
    }

    @Test(timeout = 20_000)
    fun `lists a folder between two files of a transfer`() {
        repeat(60) { server.put("/data/$it.txt", "1") }
        server.delay = 30
        ftp.exists("/", operation)
        val long = Operation()
        var isDone = false
        val worker = thread { quietly { ftp.downloadFolder("/data", local, long) }; isDone = true }
        Thread.sleep(300)
        repeat(3) { assertEquals(60, ftp.list("/data", operation).size) }
        assertFalse("The lists had to wait for the complete folder.", isDone)
        long.cancel()
        worker.join()
    }

    @Test
    fun `goes on when a file cannot be saved`() {
        server.put("/data/a", "1").put("/data/b", "22").put("/data/c", "333")
        val target = object : com.psmultitools.core.io.StorageFolder by local {
            override fun create(name: String) = if (name == "b") throw java.io.IOException("Not allowed here.") else local.create(name)
        }
        val result = ftp.downloadFolder("/data", target, operation, keepGoing = true)
        assertEquals(2, result.files)
        assertEquals(FtpFailure("/data/b", "The file could not be saved. Not allowed here."), result.failures.single())
    }

    @Test(timeout = 20_000)
    fun `does not wait long for a console that hangs after a cancel`() {
        server.folder("/data").delay = 50
        val job = Operation()
        thread {
            Thread.sleep(400)
            server.isSilent = true
            job.cancel()
        }
        val start = System.nanoTime()
        assertThrows(CancellationException::class.java) { ftp.uploadFile(MemorySource(bytes(20_000_000)), "/data/game.pkg", job) }
        assertTrue("The page waits for a dead console.", (System.nanoTime() - start) / 1_000_000 < 8000)
    }

    @Test(timeout = 20_000)
    fun `cancels a job that waits for another one`() {
        server.put("/data/game.pkg", bytes(8_000_000)).delay = 100
        ftp.exists("/", operation)
        val long = Operation()
        val worker = thread { quietly { ftp.downloadFile("/data/game.pkg", local, "game.pkg", long) } }
        Thread.sleep(300)
        val waiting = Operation()
        thread { Thread.sleep(300); waiting.cancel() }
        val start = System.nanoTime()
        assertThrows(CancellationException::class.java) { ftp.list("/data", waiting) }
        val time = (System.nanoTime() - start) / 1_000_000
        long.cancel()
        worker.join()
        assertTrue("It took $time ms", time < 1500)
    }
}
