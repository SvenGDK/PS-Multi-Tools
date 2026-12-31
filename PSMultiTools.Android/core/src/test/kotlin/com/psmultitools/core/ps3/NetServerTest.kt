package com.psmultitools.core.ps3

import com.psmultitools.core.io.DiskFolder
import com.psmultitools.core.io.Operation
import com.psmultitools.core.io.PendingFile
import com.psmultitools.core.io.RandomSource
import com.psmultitools.core.io.RandomTarget
import com.psmultitools.core.io.StorageEntry
import com.psmultitools.core.io.StorageFile
import com.psmultitools.core.io.StorageFolder
import com.psmultitools.core.io.UserException
import com.psmultitools.core.io.i64be
import com.psmultitools.core.io.putI32be
import com.psmultitools.core.io.putI64be
import com.psmultitools.core.io.putU16be
import com.psmultitools.core.io.readAll
import com.psmultitools.core.io.readAt
import com.psmultitools.core.net.LocalNetwork
import com.psmultitools.core.net.TestAnswer
import com.psmultitools.core.net.TestHttpServer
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
import java.io.Closeable
import java.io.DataInputStream
import java.io.EOFException
import java.io.File
import java.io.IOException
import java.net.Inet4Address
import java.net.InetAddress
import java.net.Socket
import java.util.concurrent.CancellationException
import java.util.concurrent.CopyOnWriteArrayList
import kotlin.concurrent.thread
import kotlin.random.Random

class NetServerTest {
    @get:Rule
    val folder = TemporaryFolder()

    private val operation = Operation()
    private val log = CopyOnWriteArrayList<String>()
    private lateinit var root: File
    private lateinit var server: NetServer

    @Before
    fun start() {
        root = folder.newFolder("share")
        NetServerFolders.createStructure(DiskFolder(root))
        server = NetServer.start(NetServerOptions(NetServerShare(DiskFolder(root)), port = 0), log::add)
    }

    @After
    fun stop() {
        server.close()
        server.waitForEnd()
    }

    /** The console side of the protocol, for commands that the client of the app does not use. */
    private class Raw(port: Int) : Closeable {
        val socket = Socket("127.0.0.1", port).apply { soTimeout = 10_000 }
        val input = DataInputStream(socket.getInputStream().buffered(1 shl 16))

        fun send(number: Int, path: String? = null, prepare: (ByteArray) -> Unit = {}): Raw {
            val command = ByteArray(16).also { it.putU16be(0, number) }
            prepare(command)
            val name = path?.toByteArray() ?: ByteArray(0)
            if (path != null) command.putU16be(2, name.size)
            socket.getOutputStream().write(command + name)
            return this
        }

        fun bytes(count: Int) = ByteArray(count).also { input.readFully(it) }

        fun open(path: String): Long = send(0x1224, path).run { input.readLong().also { bytes(8) } }

        fun read(position: Long, count: Int, isCritical: Boolean = false): ByteArray? {
            send(if (isCritical) 0x1225 else 0x1227) {
                it.putI32be(4, count)
                it.putI64be(8, position)
            }
            val size = if (isCritical) count else input.readInt()
            return if (size < 0) null else bytes(size)
        }

        fun number(command: Int, path: String): Int = send(command, path).input.readInt()

        fun isEnded(): Boolean = try {
            input.read() < 0
        } catch (_: IOException) {
            true
        }

        override fun close() = socket.close()
    }

    private fun raw(other: NetServer = server) = Raw(other.port)

    private fun client() = NetIsoClient.connect("127.0.0.1", server.port, operation)

    private fun file(path: String, data: ByteArray): ByteArray = data.also {
        File(root, path).apply { parentFile!!.mkdirs() }.writeBytes(data)
    }

    @Test
    fun `lists folders and reads files as the client of the app does`() {
        val game = file("PS3ISO/Big Game [BLES01234].iso", Random(1).nextBytes(3_000_000))
        file("PS3ISO/Größe 日本.iso", ByteArray(5))
        File(root, "PS3ISO/Sport").mkdir()
        File(root, "PS3ISO/Big Game [BLES01234].iso").setLastModified(1_600_000_000_000)
        client().use { client ->
            assertEquals(14, client.list("/")!!.count { it.isFolder })
            val entries = client.list("/PS3ISO")!!
            assertEquals(listOf("Big Game [BLES01234].iso", "Größe 日本.iso", "Sport"), entries.map { it.name })
            assertEquals(listOf(3_000_000L, 5L, 0L), entries.map { it.size })
            assertEquals(1_600_000_000_000, entries[0].modified)
            assertTrue(entries[2].isFolder)
            assertNull(client.list("/PS3ISO/None"))
            assertNull(client.list("/PS3ISO/Größe 日本.iso"))
            assertEquals(3_000_005, client.sizeOfFolder("/".toByteArray()))

            val source = client.open(entries[0].path)!!
            assertArrayEquals(game, source.readAll())
            assertArrayEquals(game.copyOfRange(1234, 1300), source.readAt(1234, 66))
            // Two files at the same time share one connection.
            val other = client.open(entries[1].path)!!
            assertEquals(5, other.readAll().size)
            assertArrayEquals(game.copyOfRange(2_000_000, 2_900_000), source.readAt(2_000_000, 900_000))
            assertNull(client.open("/PS3ISO/none.iso"))
            assertNull(client.readFile("/PS3ISO/Größe 日本.iso".toByteArray(), 4))
            assertEquals(5, client.readFile("/ps3iso/GRÖßE 日本.ISO".toByteArray(), 5)!!.size)
        }
        waitFor { log.any { it.contains("/PS3ISO/Big Game [BLES01234].iso (2.86 MB)") } }
    }

    @Test
    fun `answers all read commands as ps3netsrv does`() {
        val data = file("PSXISO/Game.bin", Random(2).nextBytes(100_000))
        File(root, "PSXISO/Game.bin").setLastModified(1_600_000_000_000)
        File(root, "PSXISO/Sub").mkdir()
        file("PSXISO/Sub/b.bin", ByteArray(3))
        file("PSXISO/Sub/Deep/c.bin", ByteArray(4))
        raw().use { raw ->
            assertEquals(100_000, raw.send(0x1224, "/PSXISO/Game.bin").input.readLong())
            assertEquals(1_600_000_000, raw.input.readLong())
            assertArrayEquals(data.copyOfRange(500, 1500), raw.read(500, 1000))
            assertArrayEquals(data.copyOfRange(500, 1500), raw.read(500, 1000, isCritical = true))
            assertArrayEquals(data.copyOfRange(99_990, 100_000), raw.read(99_990, 1000))
            assertEquals(0, raw.read(100_000, 1000)!!.size)
            assertEquals(0, raw.read(1L shl 40, 1000)!!.size)
            assertNull(raw.read(-1, 1000))
            assertNull(raw.read(0, (4 shl 20) + 1))

            // The state of a file and of a folder.
            raw.send(0x1230, "/PSXISO/Game.bin").bytes(33).let { state ->
                assertEquals(100_000, state.i64be(0))
                for (i in 1..3) assertEquals(1_600_000_000, state.i64be(i * 8))
                assertEquals(0, state[32].toInt())
            }
            assertEquals(1, raw.send(0x1230, "/PSXISO/Sub").bytes(33)[32].toInt())
            assertEquals(-1, raw.send(0x1230, "/PSXISO/None").bytes(33).i64be(0))
            assertEquals(100_007, raw.send(0x1231, "/PSXISO").input.readLong())
            assertEquals(-1, raw.send(0x1231, "/None").input.readLong())

            // Entries one after the other, in both forms.
            assertEquals(0, raw.number(0x122A, "/PSXISO"))
            raw.send(0x122B)
            assertEquals(100_000, raw.input.readLong())
            assertEquals(8, raw.input.readUnsignedShort())
            assertEquals(0, raw.input.read())
            assertEquals("Game.bin", String(raw.bytes(8)))
            raw.send(0x122F).bytes(24).let { assertEquals(0, it.i64be(0)) }
            raw.bytes(8)
            assertEquals(3, raw.input.readUnsignedShort())
            assertEquals(1, raw.input.read())
            assertEquals("Sub", String(raw.bytes(3)))
            assertEquals(-1, raw.send(0x122F).bytes(35).i64be(0))
            assertEquals(-1, raw.send(0x122B).bytes(11).i64be(0))
            // Without an open folder the list is empty.
            assertEquals(0, raw.send(0x1232).input.readLong())
            assertEquals(-1, raw.number(0x122A, "/PSXISO/Game.bin"))

            // Two slashes give the files of the folder and of its subfolders.
            assertEquals(0, raw.number(0x122A, "/PSXISO//"))
            assertEquals(2, raw.send(0x1232).input.readLong())
            val list = List(2) { raw.bytes(529) }.map { entry -> String(entry, 17, 512).trimEnd('\u0000') to entry.i64be(0) }
            assertEquals(listOf("/Game.bin" to 100_000L, "/Sub/b.bin" to 3L), list)

            assertEquals(-1, raw.open("/CLOSEFILE"))
            assertNull(raw.read(0, 10))
        }
        // The critical form has no way to report an error, so the connection ends.
        raw().use { raw ->
            raw.open("/PSXISO/Game.bin")
            assertThrows(IOException::class.java) { assertNull(raw.read(99_990, 1000, isCritical = true)) }
        }
        raw().use { assertThrows(IOException::class.java) { assertNull(it.read(0, 10, isCritical = true)) } }
        // An unknown command also ends it.
        raw().use { assertTrue(it.send(0x2412).isEnded()) }
    }

    @Test
    fun `sends the files of a CD without checksums`() {
        val data = Random(3).nextBytes(60 * 2048)
        byteArrayOf(1).copyInto(data, 16 * 2048)
        "CD001".toByteArray().copyInto(data, 16 * 2048 + 1)
        file("PSXISO/Game.bin", DiscSamples.cdImage(data, 2352, 24))
        raw().use { raw ->
            raw.open("/PSXISO/Game.bin")
            fun sectors(first: Int, count: Int) = raw.send(0x1226) {
                it.putI32be(4, first)
                it.putI32be(8, count)
            }
            assertArrayEquals(data.copyOfRange(16 * 2048, 56 * 2048), sectors(16, 40).bytes(40 * 2048))
            assertArrayEquals(data.copyOfRange(0, 2048), sectors(0, 1).bytes(2048))
            assertTrue(sectors(59, 2).isEnded())
        }
        raw().use { raw ->
            raw.open("/PSXISO/Game.bin")
            assertTrue(raw.send(0x1226) { it.putI32be(8, 3000) }.isEnded())
        }
    }

    @Test
    fun `shares split and encrypted images and game folders`() {
        val parts = List(3) { file("PS3ISO/Split.iso.$it", Random(it).nextBytes(10_000)) }
        val key = Random(7).nextBytes(16)
        val plain = DiscSamples.discWithProgram(80, 45)
        val areas = listOf(0..30, 70..79)
        val encrypted = file("PS3ISO/Locked.iso", DiscSamples.encrypt(plain, key, areas))
        for (part in 0..1) file("PS3ISO/Cut.iso.$part", encrypted)
        for (name in listOf("Locked", "Cut")) file("REDKEY/$name.key", key)
        val image = plain.copyOf().also { encrypted.copyInto(it, 0, 0, 2048) }
        DiscSamples.createGame(File(root, "GAMES"))
        raw().use { raw ->
            assertEquals(30_000, raw.open("/PS3ISO/Split.iso.0"))
            assertArrayEquals(parts[0].copyOfRange(9000, 10_000) + parts[1] + parts[2].copyOf(1000), raw.read(9000, 12_000))
            assertEquals(image.size.toLong(), raw.open("/PS3ISO/Locked.iso"))
            assertArrayEquals(image, raw.read(0, image.size))
            // The list of the encrypted areas is at the start of an image, so a later part is sent as it is.
            assertEquals(2L * image.size, raw.open("/PS3ISO/Cut.iso.0"))
            assertArrayEquals(image, raw.read(0, image.size))
            assertEquals(image.size.toLong(), raw.open("/PS3ISO/Cut.iso.1"))
            assertArrayEquals(encrypted, raw.read(0, image.size))
            // Without the key the image stays as it is.
            assertTrue(File(root, "REDKEY/Locked.key").delete())
        }
        val disc = DiscSamples.image
        raw().use { raw ->
            for (path in listOf("/***PS3***/GAMES/Game", "/GAMES/Game")) {
                assertEquals(disc.size.toLong(), raw.open(path))
                assertArrayEquals(disc.copyOfRange(100_000, disc.size), raw.read(100_000, disc.size))
            }
            assertEquals(-1, raw.open("/***PS3***/GAMES"))
            assertEquals(-1, raw.open("/***PS3***/None"))
            assertEquals(-1, raw.open("/***PS3***/PS3ISO/Locked.iso"))
            // A plain data disc has no header of the PS3.
            assertEquals(disc.size.toLong() + 8192, raw.open("/***DVD***/GAMES/Game"))
            assertEquals(0, raw.read(0, 2048)!!.sum())
        }
    }

    @Test
    fun `nothing outside of the shared folder can be read or changed`() {
        File(folder.root, "secret.txt").writeText("secret")
        val writable = NetServer.start(NetServerOptions(NetServerShare(DiskFolder(root)), port = 0, allowsWriting = true), log::add)
        val outside = File(folder.root, "secret.txt").absolutePath.replace('\\', '/')
        try {
            for (other in listOf(server, writable)) raw(other).use { raw ->
                val paths = listOf(
                    "/../secret.txt", "../secret.txt", "/PS3ISO/../../secret.txt", "/PS3ISO/..\\..\\secret.txt", "\\..\\secret.txt", outside, "/$outside", "/***PS3***/../", "/PS3ISO/./../../secret.txt", "/secret.txt",
                    "/..", "", "/share/../secret.txt",
                )
                for (path in paths) {
                    assertEquals(path, -1, raw.open(path))
                    assertEquals(path, -1, raw.send(0x1230, path).bytes(33).i64be(0).let { if (path.isEmpty()) -1 else it })
                    if (path.isNotEmpty()) assertEquals(path, -1, raw.number(0x122A, path))
                    // This one is a good name for a new file in the shared folder.
                    if (path != "/secret.txt") for (command in listOf(0x1228, 0x122C, 0x122D, 0x122E)) assertEquals("$path, $command", -1, raw.number(command, path))
                }
                assertEquals(-1, raw.number(0x122D, "/PS3ISO/a:b"))
            }
        } finally {
            writable.close()
        }
        assertEquals("secret", File(folder.root, "secret.txt").readText())
        assertEquals(listOf("secret.txt", "share"), folder.root.list()!!.sorted())
        waitFor { log.any { it.contains("is outside of the shared folders") } }
    }

    @Test
    fun `refuses changes unless they are allowed`() {
        file("PKG/a.pkg", ByteArray(10))
        raw().use { raw ->
            assertEquals(-1, raw.number(0x1228, "/PKG/b.pkg"))
            raw.send(0x1229) { it.putI32be(4, 200_000) }
            raw.socket.getOutputStream().write(ByteArray(200_000))
            assertEquals(-1, raw.input.readInt())
            assertEquals(-1, raw.number(0x122C, "/PKG/a.pkg"))
            assertEquals(-1, raw.number(0x122D, "/PKG/new"))
            assertEquals(-1, raw.number(0x122E, "/MUSIC"))
            // The connection still works.
            assertEquals(10, raw.open("/PKG/a.pkg"))
        }
        assertEquals(listOf("a.pkg"), File(root, "PKG").list()!!.toList())
        assertTrue(File(root, "MUSIC").isDirectory)
    }

    @Test
    fun `creates, changes and deletes files when it is allowed`() {
        val writable = NetServer.start(NetServerOptions(NetServerShare(DiskFolder(root)), port = 0, allowsWriting = true), log::add)
        val data = Random(4).nextBytes(300_000)
        try {
            raw(writable).use { raw ->
                fun write(part: ByteArray) = raw.send(0x1229) { it.putI32be(4, part.size) }.run {
                    socket.getOutputStream().write(part)
                    input.readInt()
                }
                assertEquals(-1, write(ByteArray(5)))
                assertEquals(0, raw.number(0x122D, "/PKG/new"))
                assertEquals(-1, raw.number(0x122D, "/PKG/new"))
                assertEquals(-1, raw.number(0x1228, "/PKG/none/b.pkg"))
                assertEquals(-1, raw.number(0x1228, "/PKG/new"))
                assertEquals(0, raw.number(0x1228, "/PKG/new/b.pkg"))
                assertEquals(200_000, write(data.copyOf(200_000)))
                assertEquals(100_000, write(data.copyOfRange(200_000, 300_000)))
                // The file is complete with the next command.
                assertEquals(300_000, raw.open("/PKG/new/b.pkg"))
                assertArrayEquals(data, raw.read(0, 300_000))
                assertEquals(-1, raw.open("/CLOSEFILE"))
                assertEquals(-1, raw.number(0x122E, "/PKG/new"))
                assertEquals(0, raw.number(0x122C, "/PKG/new/b.pkg"))
                assertEquals(-1, raw.number(0x122C, "/PKG/new/b.pkg"))
                assertEquals(0, raw.number(0x122E, "/PKG/new"))
                assertEquals(0, raw.number(0x1228, "/PKG/last.pkg"))
                assertEquals(3, write(ByteArray(3)))
            }
            waitFor { File(root, "PKG/last.pkg").length() == 3L }
            // A connection that is lost in the middle of a file leaves nothing behind.
            raw(writable).use { raw ->
                assertEquals(0, raw.number(0x1228, "/PKG/lost.pkg"))
                raw.send(0x1229) { it.putI32be(4, 1000) }
                raw.socket.getOutputStream().write(ByteArray(500))
            }
            waitFor { File(root, "PKG").list()!!.toList() == listOf("last.pkg") }
        } finally {
            writable.close()
            writable.waitForEnd()
        }
    }

    @Test
    fun `joins folders from lists`() {
        val first = folder.newFolder("one")
        val second = folder.newFolder("two")
        File(first, "a.iso").writeBytes(ByteArray(1))
        File(second, "A.iso").writeBytes(ByteArray(2))
        File(second, "b.iso").writeBytes(ByteArray(3))
        File(first, "RPG").mkdir()
        File(second, "rpg").mkdir()
        File(first, "RPG/x.iso").writeBytes(ByteArray(4))
        File(second, "rpg/y.iso").writeBytes(ByteArray(5))
        file("PS3ISO/c.iso", ByteArray(6))
        val lists = mapOf("PS3ISO" to listOf(DiskFolder(first), DiskFolder(second)), "MUSIC" to emptyList())
        for ((share, names) in listOf(NetServerShare(lists = lists) to listOf("a.iso", "b.iso", "RPG"), NetServerShare(DiskFolder(root), lists) to listOf("a.iso", "b.iso", "c.iso", "RPG"))) {
            NetServer.start(NetServerOptions(share, port = 0)).use { joined ->
                NetIsoClient.connect("127.0.0.1", joined.port, operation).use { client ->
                    assertEquals(names, client.list("/PS3ISO")!!.map { it.name })
                    assertEquals(1, client.open("/PS3ISO/A.ISO")!!.size)
                    assertEquals(3, client.open("/PS3ISO/b.iso")!!.size)
                    assertEquals(listOf("x.iso", "y.iso"), client.list("/PS3ISO/rpg")!!.map { it.name })
                    assertEquals(5, client.open("/PS3ISO/RPG/y.iso")!!.size)
                    assertEquals(if (share.folder == null) 1 else 14, client.list("/")!!.size)
                }
                // The second "a.iso" is hidden, so its two bytes do not count.
                raw(joined).use { assertEquals(if (share.folder == null) 13 else 19, it.send(0x1231, "/PS3ISO").input.readLong()) }
            }
            assertEquals("/PS3ISO/rpg/y.iso", share.pathOf(com.psmultitools.core.io.DiskFile(File(second, "rpg/y.iso"))))
            assertNull(share.pathOf(com.psmultitools.core.io.DiskFile(File(folder.root, "y.iso"))))
        }
        // A file hides a folder with the same name and everything in it. The lists also belong to the size of the whole share.
        File(first, "Same").writeBytes(ByteArray(10))
        File(second, "same").mkdir()
        File(second, "same/inside.iso").writeBytes(ByteArray(100))
        NetServer.start(NetServerOptions(NetServerShare(lists = lists), port = 0)).use { joined ->
            raw(joined).use { raw -> assertEquals(listOf(23L, 23L), listOf("/PS3ISO", "/").map { raw.send(0x1231, it).input.readLong() }) }
        }
        assertEquals("/PS3ISO/c.iso", NetServerShare(DiskFolder(root)).pathOf(com.psmultitools.core.io.DiskFile(File(root, "PS3ISO/c.iso"))))
    }

    @Test
    fun `finds files that were added after the first listing`() {
        client().use { client ->
            assertEquals(0, client.list("/PS2ISO")!!.size)
            file("PS2ISO/new.iso", ByteArray(8))
            assertEquals(1, client.list("/PS2ISO")!!.size)
            assertEquals(8, client.open("/PS2ISO/new.iso")!!.size)
        }
    }

    @Test
    fun `serves several consoles at the same time`() {
        val games = List(6) { file("PS3ISO/$it.iso", Random(it).nextBytes(2_000_000 + it)) }
        val problems = CopyOnWriteArrayList<Throwable>()
        // One address has up to four connections, so the oldest ones of the others would be closed.
        val threads = List(4) { i ->
            thread {
                try {
                    client().use { client -> repeat(3) { round -> assertArrayEquals(games[(i + round) % 6], client.open("/PS3ISO/${(i + round) % 6}.iso")!!.readAll()) } }
                } catch (error: Throwable) {
                    problems += error
                }
            }
        }
        threads.forEach { it.join() }
        assertEquals(emptyList<Throwable>(), problems)
        waitFor { server.clients.value.isEmpty() }
        assertTrue(server.bytesSent > 4L * 3 * 2_000_000)
    }

    @Test
    fun `a console that left without a farewell makes room for itself`() {
        file("PS3ISO/a.iso", ByteArray(10))
        val old = List(4) { raw().also { raw -> assertEquals(10, raw.open("/PS3ISO/a.iso")) } }
        assertEquals(listOf("127.0.0.1"), server.clients.value)
        old[0].open("/PS3ISO/a.iso")
        raw().use { fresh ->
            assertEquals(10, fresh.open("/PS3ISO/a.iso"))
            // The second one was silent for the longest time.
            assertTrue(old[1].isEnded())
            for (i in listOf(0, 2, 3)) assertEquals(10, old[i].open("/PS3ISO/a.iso"))
        }
        old.forEach { it.close() }
        waitFor { server.clients.value.isEmpty() }
        waitFor { log.count { it == "127.0.0.1 has connected." } == 1 }
    }

    @Test
    fun `only the chosen console may connect`() {
        val strict = NetServer.start(NetServerOptions(NetServerShare(DiskFolder(root)), port = 0, allowedHost = "192.0.2.7"), log::add)
        strict.use { other -> assertTrue(raw(other).use { it.isEnded() }) }
        waitFor { log.any { it == "127.0.0.1 tried to connect, but has no permission." } }
        NetServer.start(NetServerOptions(NetServerShare(DiskFolder(root)), port = 0, allowedHost = "127.0.0.1")).use { other -> raw(other).use { assertEquals(0, it.number(0x122A, "/")) } }
    }

    @Test
    fun `stops at once and closes all files`() {
        file("PS3ISO/a.iso", ByteArray(1000))
        val job = Operation()
        var running: NetServer? = null
        val lines = CopyOnWriteArrayList<String>()
        var outcome: Throwable? = null
        val worker = thread {
            try {
                NetServer.run(NetServerOptions(NetServerShare(DiskFolder(root)), port = 0), job) { running = it }
            } catch (error: Throwable) {
                outcome = error
            }
        }
        waitFor { running != null }
        assertEquals("Sharing ${root.path}", job.progress.value.status)
        val raw = raw(running!!)
        assertEquals(1000, raw.open("/PS3ISO/a.iso"))
        val start = System.nanoTime()
        job.cancel()
        worker.join(5000)
        assertFalse(worker.isAlive)
        assertTrue(System.nanoTime() - start < 2_000_000_000)
        assertTrue(outcome is CancellationException)
        assertTrue(raw.isEnded())
        // An open file could not be deleted on this system.
        assertTrue(File(root, "PS3ISO/a.iso").delete())
        assertThrows(IOException::class.java) { raw(running).close() }
        assertEquals(emptyList<String>(), lines)
    }

    @Test
    fun `reports wrong options and a port that is in use`() {
        val share = NetServerShare(DiskFolder(root))
        fun error(options: NetServerOptions) = assertThrows(UserException::class.java) { NetServer.start(options).close() }.message
        assertEquals("Port ${server.port} is in use by another program. Choose another port.", error(NetServerOptions(share, server.port)))
        assertEquals("Enter a port from 1024 to 65535.", error(NetServerOptions(share, 80)))
        assertEquals("The folder lists are empty. Add folders to them first.", error(NetServerOptions(NetServerShare())))
    }

    @Test
    fun `survives nonsense`() {
        val random = Random(11)
        repeat(60) {
            raw().use { raw ->
                val data = random.nextBytes(random.nextInt(1, 200))
                data[0] = 0x12
                if (data.size > 1) data[1] = (0x24 + random.nextInt(20)).toByte()
                raw.socket.getOutputStream().write(data)
                raw.socket.shutdownOutput()
                raw.socket.soTimeout = 3000
                val answer = ByteArray(1 shl 16)
                try {
                    var read = 0
                    while (read >= 0) read = raw.input.read(answer)
                } catch (_: IOException) {
                    // The server may also reset the connection.
                }
            }
        }
        client().use { assertEquals(14, it.list("/")!!.size) }
    }

    @Test
    fun `errors of the storage do not end the connection`() {
        val broken = object : StorageFolder {
            override val name = "broken"
            override val modified = 0L
            override val location = "broken"
            override val free: Long? = null

            override fun list(): List<StorageEntry> = listOf(object : StorageFile {
                override val name = "a.iso"
                override val modified = 0L
                override val location = "a.iso"
                override val size = 100L

                override fun open(): RandomSource = object : RandomSource {
                    override val size = 100L

                    override fun read(position: Long, buffer: ByteArray, offset: Int, count: Int): Int = throw IOException("Drive is gone")
                }

                override fun edit(): RandomTarget = throw UnsupportedOperationException()

                override fun replace(data: ByteArray) = throw UnsupportedOperationException()

                override fun rename(name: String): StorageEntry = this

                override fun delete() = throw UnsupportedOperationException()
            })

            override fun folder(name: String): StorageFolder = throw UserException("no")

            override fun create(name: String): PendingFile = throw UserException("no")

            override fun rename(name: String): StorageEntry = this

            override fun delete() = throw UnsupportedOperationException()
        }
        NetServer.start(NetServerOptions(NetServerShare(broken), port = 0, allowsWriting = true), log::add).use { other ->
            raw(other).use { raw ->
                assertEquals(100, raw.open("/a.iso"))
                assertNull(raw.read(0, 50))
                assertEquals(-1, raw.number(0x122C, "/a.iso"))
                assertEquals(-1, raw.number(0x122D, "/b"))
                assertEquals(100, raw.open("/a.iso"))
                assertThrows(EOFException::class.java) { assertNull(raw.read(0, 50, isCritical = true)) }
            }
        }
        waitFor { log.any { it.contains("Drive is gone") } }
    }

    @Test
    fun `is fast enough for games`() {
        val size = 64 shl 20
        val file = File(root, "PS3ISO/large.iso")
        file.outputStream().use { output -> repeat(64) { output.write(Random(it).nextBytes(1 shl 20)) } }
        raw().use { raw ->
            raw.open("/PS3ISO/large.iso")
            val part = 256 shl 10
            var read = 0L
            val start = System.nanoTime()
            repeat(4) { for (position in 0 until size step part) read += raw.read(position.toLong(), part, isCritical = position % 2 == 0)!!.size }
            val speed = read / 1e6 / ((System.nanoTime() - start) / 1e9)
            println("NetServer: ${speed.toInt()} MB/s with blocks of 256 KB")
            assertTrue("$speed MB/s", speed > 60)
        }
    }

    @Test
    fun `tells the user what is shared`() {
        val stopped = NetServerState.of(null)
        assertEquals("Nothing is shared", stopped.title)
        assertEquals("The drive is gone", NetServerState.of(null, "The drive is gone").text)
        val state = NetServerState.of(server)
        assertEquals("The PS3 can use the shared folders", state.title)
        assertEquals("${root.path} on port ${server.port}. No console is connected at the moment.", state.text)
        raw().use { raw ->
            assertEquals(0, raw.number(0x122A, "/"))
            assertTrue(NetServerState.of(server).text.endsWith("Connected: 127.0.0.1"))
        }
        fun network(address: String, prefix: Int) = LocalNetwork("test", InetAddress.getByName(address) as Inet4Address, prefix)
        val networks = listOf(network("10.0.0.5", 24), network("192.168.1.7", 24))
        assertEquals(listOf("192.168.1.7"), NetServer.choose(networks, "192.168.1.30"))
        assertEquals(listOf("10.0.0.5", "192.168.1.7"), NetServer.choose(networks, "172.16.0.1"))
        assertEquals(listOf("10.0.0.5", "192.168.1.7"), NetServer.choose(networks, ""))
    }

    @Test
    fun `finds shared files on the console`() {
        val page = "<html><a class=\"d\" href=\"/net0\">net0 (192.0.2.1:38008)</a><a class=\"d\" href=\"/net1\">net1 (127.0.0.1:${server.port})</a></html>"
        TestHttpServer { TestAnswer(200, page) }.use { web ->
            val client = WebManClient("127.0.0.1", web.port)
            assertEquals("/net1/PS3ISO/A%20b.iso", NetServer.findOnConsole(client, server.port, "/PS3ISO/A b.iso", operation))
            assertNull(NetServer.findOnConsole(client, 38008, "/PS3ISO/A b.iso", operation))
        }
    }

    @Test
    fun `keeps the folder lists`() {
        val lists = NetServerLists().plus("PS3ISO", "content://a").plus("PS3ISO", "content://b").plus("MUSIC", "/music")
        assertEquals("These folders are on the lists: PS3ISO (2), MUSIC (1).", lists.summary())
        assertThrows(UserException::class.java) { assertNull(lists.plus("PS3ISO", "content://a")) }
        val copy = NetServerLists.parse(lists.toJson())
        assertEquals(lists.folders, copy.folders)
        assertEquals(listOf("content://b"), copy.minus("PS3ISO", "content://a").of("PS3ISO"))
        for (wrong in listOf(null, "", "nonsense", "[1]", "{\"PS3ISO\":5,\"OTHER\":[\"a\"]}")) assertTrue(NetServerLists.parse(wrong).isEmpty)
        assertEquals("The lists are empty. With them, folders from different drives appear as one folder on the PS3.", NetServerLists().summary())
        val missing = ArrayList<String>()
        val share = lists.open({ if (it == "content://b") throw UserException("gone") else DiskFolder(root) }) { name, _ -> missing += name }
        assertEquals(listOf("content://b"), missing)
        assertEquals(setOf("PS3ISO", "MUSIC"), share.lists.keys)
        assertEquals("gone", assertThrows(UserException::class.java) { assertNull(lists.open({ throw UserException("gone") })) }.message)
    }

    @Test
    fun `creates the usual folders`() {
        val target = folder.newFolder("new")
        File(target, "games").mkdir()
        val created = NetServerFolders.createStructure(DiskFolder(target))
        assertEquals(13, created.size)
        assertEquals("13 subfolders were created.", NetServerFolders.structureText(created))
        assertEquals("All subfolders already exist.", NetServerFolders.structureText(NetServerFolders.createStructure(DiskFolder(target))))
        assertEquals("PS3 games as folders", NetServerFolders.contents[0].description)
    }

    private fun waitFor(condition: () -> Boolean) {
        val end = System.nanoTime() + 5_000_000_000
        while (!condition()) {
            if (System.nanoTime() > end) throw AssertionError("The expected state did not come.")
            Thread.sleep(10)
        }
    }
}
