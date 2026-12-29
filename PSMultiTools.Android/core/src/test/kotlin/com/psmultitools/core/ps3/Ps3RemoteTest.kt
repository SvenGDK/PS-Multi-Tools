package com.psmultitools.core.ps3

import com.psmultitools.core.io.DiskFolder
import com.psmultitools.core.io.Operation
import com.psmultitools.core.io.StorageFolder
import com.psmultitools.core.io.UserException
import com.psmultitools.core.io.readAt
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
import org.junit.Before
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import java.io.File
import java.net.ServerSocket
import java.util.concurrent.CancellationException
import kotlin.concurrent.thread
import kotlin.random.Random

class Ps3RemoteTest {
    @get:Rule
    val folder = TemporaryFolder()

    private val operation = Operation()
    private val files = sortedMapOf(
        "/dev_hdd0/PS3ISO/Game.iso" to Random(1).nextBytes(300_000),
        "/dev_hdd0/PS3ISO/Split.iso.0" to Random(2).nextBytes(5000),
        "/dev_hdd0/PS3ISO/Split.iso.1" to Random(3).nextBytes(400),
        "/dev_hdd0/PS3ISO/Split 2.iso.0" to Random(4).nextBytes(10),
        "/dev_hdd0/PSXISO/A & B.bin" to Random(5).nextBytes(7000),
        "/dev_hdd0/PSXISO/A & B.CUE" to "sheet".toByteArray(),
        "/dev_hdd0/PSXISO/A & B.png" to ByteArray(3),
        "/dev_hdd0/GAMES/Folder/PS3_GAME/a#1.dat" to Random(6).nextBytes(100_000),
        "/dev_hdd0/GAMES/Folder/PS3_GAME/deep/b.dat" to ByteArray(0),
        "/dev_hdd0/GAMES/Folder/c.dat" to Random(7).nextBytes(50),
    )
    private lateinit var ftp: TestFtpServer
    private lateinit var web: TestHttpServer
    private lateinit var target: StorageFolder

    @Before
    fun start() {
        target = DiskFolder(folder.newFolder("target"))
        ftp = TestFtpServer()
        for ((path, data) in files) ftp.put(path, data)
        web = TestHttpServer { request ->
            val path = WebManPath.unescape(request.path)
            val file = files[path]
            val children = files.keys.filter { it.startsWith(path.trimEnd('/') + "/") }.map { it.substring(path.trimEnd('/').length + 1) }
            when {
                file != null -> TestAnswer(200, file, "application/octet-stream")
                path == "/" -> TestAnswer(200, "webMAN MOD")
                children.isEmpty() || !path.endsWith("/") -> TestAnswer(404, "")
                else -> TestAnswer(200, children.map { it.substringBefore('/') to ('/' in it) }.distinct().joinToString("\n") { (name, isFolder) ->
                    val size = if (isFolder) "&lt;dir>" else "<label title=\"${files.getValue(path + name).size} Byte\">0 KB</label>"
                    "<tr><td><a class=\"w\" href=\"${WebManPath.escape(path + name)}\">${name.replace("&", "&amp;")}</a> <td> $size<td> 1-Jan-2024 10:11<td>"
                })
            }
        }
    }

    @After
    fun stop() {
        ftp.close()
        web.close()
    }

    private fun remote(path: String, isFolder: Boolean = false) = RemoteFile(path.substringAfterLast('/'), path, WebManPath.escape(path), isFolder, files[path]?.size?.toLong() ?: 0, path.removePrefix("/dev_hdd0").toByteArray())

    /** FTP, webMAN MOD without FTP, and a server on this PC. */
    private fun connections(block: (String, Ps3Remote) -> Unit) {
        block("FTP", Ps3Remote(ftp.address, web.port))
        val closed = ServerSocket(0).use { it.localPort }
        block("webMAN", Ps3Remote(FtpAddress("127.0.0.1", closed), web.port))
        val shared = folder.newFolder("shared")
        for ((path, data) in files) File(shared, path.removePrefix("/dev_hdd0")).apply { parentFile!!.mkdirs() }.writeBytes(data)
        NetServer.start(NetServerOptions(NetServerShare(DiskFolder(shared)), port = 0)).use { server ->
            block("server", Ps3Remote(FtpAddress("127.0.0.1", closed), web.port, WebManServer("net0", "127.0.0.1", server.port)))
        }
    }

    private fun text(folder: StorageFolder): List<String> = File((folder as DiskFolder).file.path).let { root -> root.walk().filter { it.isFile }.map { it.relativeTo(root).path.replace('\\', '/') + " " + it.length() }.sorted().toList() }

    @Test
    fun `lists and reads files over all kinds of connections`() = connections { name, remote ->
        remote.open(operation).use { source ->
            val list = source.list(remote("/dev_hdd0/PSXISO", isFolder = true), operation)!!
            assertEquals(name, listOf("A & B.CUE", "A & B.bin", "A & B.png"), list.map { it.name }.sorted())
            assertEquals(name, 7000, list.first { it.name == "A & B.bin" }.size)
            assertArrayEquals(name, files["/dev_hdd0/PSXISO/A & B.bin"], source.read(list.first { it.name == "A & B.bin" }, 10_000, operation))
            assertNull(name, source.read(list.first { it.name == "A & B.bin" }, 100, operation))
            val game = remote("/dev_hdd0/PS3ISO/Game.iso")
            source.openStart(game, 200_000, operation)!!.use { assertArrayEquals(name, files.getValue(game.path).copyOfRange(100_000, 150_000), it.readAt(100_000, 50_000)) }
            source.open(game, operation)!!.use { assertArrayEquals(name, files[game.path], it.stream.readBytes()) }
            assertEquals(name, name == "server", source.hasFastFiles)
            assertEquals(name, if (name == "webMAN") 0L else 100_050L, source.sizeOf(remote("/dev_hdd0/GAMES", isFolder = true), operation))
        }
        assertEquals(name, "sheet", String(remote.read(remote("/dev_hdd0/PSXISO", isFolder = true).child("A & B.CUE"), 100, operation)!!))
    }

    @Test
    fun `downloads files with everything that belongs to them`() = connections { name, remote ->
        val place = target.folder(name)
        assertEquals("Game.iso", remote.download(remote("/dev_hdd0/PS3ISO/Game.iso"), place, operation).name)
        assertEquals("Split.iso.0", remote.download(remote("/dev_hdd0/PS3ISO/Split.iso.0"), place, operation).name)
        assertEquals("A & B.bin", remote.download(remote("/dev_hdd0/PSXISO/A & B.bin"), place, operation).name)
        assertEquals("Folder", remote.download(remote("/dev_hdd0/GAMES/Folder", isFolder = true), place, operation).name)
        assertEquals(
            name,
            listOf(
                "A & B.CUE 5", "A & B.bin 7000", "Folder/PS3_GAME/a#1.dat 100000", "Folder/PS3_GAME/deep/b.dat 0", "Folder/c.dat 50", "Game.iso 300000", "Split.iso.0 5000", "Split.iso.1 400",
            ),
            text(place),
        )
        assertArrayEquals(files["/dev_hdd0/PS3ISO/Game.iso"], File((place as DiskFolder).file, "Game.iso").readBytes())
    }

    @Test
    fun `reports missing files and leaves nothing behind`() = connections { name, remote ->
        val place = target.folder(name)
        val error = assertThrows(name, UserException::class.java) { assertNull(remote.download(remote("/dev_hdd0/PS3ISO/None.iso"), place, operation)) }
        assertTrue(error.message, error.message!!.isNotEmpty())
        assertEquals(emptyList<String>(), text(place))
        assertNull(name, remote.read(remote("/dev_hdd0/PS3ISO/None.iso"), 100, operation))
    }

    @Test
    fun `explains when nothing answers`() {
        val closed = ServerSocket(0).use { it.localPort }
        assertThrows(UserException::class.java) { Ps3Remote(FtpAddress("127.0.0.1", closed), closed).open(operation).close() }
        // A server that this device cannot reach is read through the console.
        Ps3Remote(ftp.address, web.port, WebManServer("net0", "127.0.0.1", closed)).open(operation).use { assertFalse(it.hasFastFiles) }
        val error = assertThrows(UserException::class.java) { NetIsoClient.connect("127.0.0.1", closed, operation).close() }
        assertEquals("No connection to the ps3netsrv server 127.0.0.1:$closed.", error.message)
    }

    @Test
    fun `cancelling ends a download`() {
        ServerSocket(0).use { silent ->
            val job = Operation()
            thread(isDaemon = true) {
                Thread.sleep(300)
                job.cancel()
            }
            val start = System.nanoTime()
            assertThrows(CancellationException::class.java) {
                assertNull(Ps3Remote(ftp.address, silent.localPort, WebManServer("net0", "127.0.0.1", silent.localPort)).download(remote("/dev_hdd0/PS3ISO/Game.iso"), target, job))
            }
            assertTrue(System.nanoTime() - start < 3_000_000_000)
        }
    }

    @Test
    fun `knows which files belong together`() {
        for ((backup, file, isPart) in listOf(
            Triple("a.iso", "A.ISO", true), Triple("a.iso", "a.cue", false), Triple("a.bin", "a.cue", true), Triple("a.img", "a.sub", true), Triple("a.mdf", "a.mds", true), Triple("a.bin", "b.cue", false),
            Triple("a.iso.0", "a.iso.1", true), Triple("a.iso.0", "a.iso", false), Triple("a.iso.0", "b.iso.1", false), Triple("a.66600", "a.66601", true),
        )) assertEquals("$backup $file", isPart, Ps3Remote.belongsTo(backup, file))
    }
}
