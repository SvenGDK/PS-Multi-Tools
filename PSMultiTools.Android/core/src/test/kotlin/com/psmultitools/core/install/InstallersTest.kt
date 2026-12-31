package com.psmultitools.core.install

import com.psmultitools.core.ConsoleId
import com.psmultitools.core.io.JsonText
import com.psmultitools.core.io.MemorySource
import com.psmultitools.core.io.Operation
import com.psmultitools.core.io.UserException
import com.psmultitools.core.io.i32le
import com.psmultitools.core.io.i64le
import com.psmultitools.core.io.indexOf
import com.psmultitools.core.io.readFully
import com.psmultitools.core.io.text
import com.psmultitools.core.io.u16be
import com.psmultitools.core.net.TestAnswer
import com.psmultitools.core.net.TestHttpServer
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertThrows
import org.junit.Assert.assertTrue
import org.junit.Test
import java.io.InputStream
import java.net.InetAddress
import java.net.ServerSocket
import java.net.Socket
import java.net.SocketTimeoutException
import java.net.URI
import java.util.concurrent.CopyOnWriteArrayList
import java.util.concurrent.CountDownLatch
import java.util.concurrent.TimeUnit
import kotlin.concurrent.thread

class InstallersTest {
    private val operation = Operation()
    private val request = InstallRequest("http://192.168.0.5:19397/pkg/aabbccddeeff.pkg", "Game \"One\"", "UP0000-CUSA00001_00-GAME000000000000", "GD", 123456789012, iconUrl = "http://192.168.0.5:19397/pkg/aabbccddeeff.png")

    /** Remote Package Installer with the answers of the original program. */
    private fun remoteInstaller(task: (String) -> String) = TestHttpServer { r ->
        when {
            r.path == "/api" -> TestAnswer(400, "{ \"status\": \"fail\", \"error\": \"Unsupported method\" }\n")
            r.method == "POST" -> TestAnswer(200, task(r.path))
            else -> TestAnswer(404, "")
        }
    }

    @Test
    fun `remote package installer installs and reports progress`() {
        remoteInstaller {
            when (it) {
                "/api/install" -> "{ \"status\": \"success\", \"task_id\": 7, \"title\": \"Game \"One\"\" }".replace("Game \"One\"", "Game One")
                "/api/get_task_progress" -> "{ \"status\": \"success\", \"bits\": 0x2, \"error\": 0, \"length\": 0x64, \"transferred\": 0x32, \"length_total\": 0x1CBE991A14, \"transferred_total\": 0xE5F4C8D0A, \"num_index\": 0, \"num_total\": 1, \"rest_sec\": 9, \"rest_sec_total\": 99, \"preparing_percent\": 0, \"local_copy_percent\": 0 }"
                else -> "{ \"status\": \"success\" }"
            }
        }.use { server ->
            val installer = RemoteInstaller("127.0.0.1", server.port)
            val task = installer.install(request, operation)
            assertNotNull(task)
            assertEquals("{\"type\":\"direct\",\"packages\":[\"${request.url}\"]}", server.requests.last().text)
            assertEquals("application/json", server.requests.last().headers["content-type"])
            val state = task!!.read(operation)
            assertEquals(TaskState(0xE5F4C8D0A, 0x1CBE991A14, 99, false, 0), state)
            task.pause(operation)
            assertEquals("/api/pause_task", server.requests.last().path)
            task.resume(operation)
            assertEquals("/api/resume_task", server.requests.last().path)
            task.remove(operation)
            assertEquals(listOf("/api/stop_task", "/api/unregister_task"), server.requests.takeLast(2).map { it.path })
            assertEquals("{\"task_id\":7}", server.requests.last().text)
        }
    }

    @Test
    fun `remote package installer explains errors`() {
        fun message(answer: String) = remoteInstaller { answer }.use { server ->
            assertThrows(UserException::class.java) { RemoteInstaller("127.0.0.1", server.port).install(request, operation) }.message!!
        }
        assertTrue("older download" in message("{ \"status\": \"fail\", \"error_code\": 0x80990015 }"))
        assertTrue("0x80990033" in message("{ \"status\": \"fail\", \"error_code\": 0x80990033 }"))
        assertTrue("Unable to set up prerequisites" in message("{ \"status\": \"fail\", \"error\": \"Unable to set up prerequisites for package 'x'.\" }"))
        assertTrue("unknown answer" in message("<html>"))
        assertEquals("The console has this package already.", message("{ \"status\": \"success\", \"task_id\": -1, \"title\": \"x\" }"))
        remoteInstaller { "{ \"status\": \"success\" }" }.use { assertNull(RemoteInstaller("127.0.0.1", it.port).install(request, operation)) }
        val closed = ServerSocket(0).use { it.localPort }
        assertTrue("keep it open" in assertThrows(UserException::class.java) { RemoteInstaller("127.0.0.1", closed).install(request, operation) }.message!!)
    }

    @Test
    fun `etaHEN version 2 gets the form of the original program`() {
        TestHttpServer { TestAnswer(200, if ("fail" in it.text) "ERROR: 0x80A30002" else "SUCCESS: started") }.use { server ->
            val installer = EtaHenInstaller("127.0.0.1", server.port)
            installer.install(request, operation)
            val sent = server.requests.single()
            assertEquals("/upload", sent.path)
            assertEquals("multipart/form-data; boundary=\"----DirectPackageInstallerBoundary\"", sent.headers["content-type"])
            assertEquals(
                "------DirectPackageInstallerBoundary\r\nContent-Type: text/plain; charset=utf-8\r\nContent-Disposition: form-data; name=\"file\"; filename=\"\"; filename*=utf-8''%22%22\r\n\r\n\r\n" +
                    "------DirectPackageInstallerBoundary\r\nContent-Disposition: form-data; name=\"url\"\r\n\r\n${request.url}\r\n------DirectPackageInstallerBoundary--\r\n",
                sent.text,
            )
            val error = assertThrows(UserException::class.java) { installer.install(InstallRequest("http://fail/a.pkg", "x"), operation) }
            assertTrue(error.message!!, "0x80A30002" in error.message!!)
        }
    }

    /** A service that reads one message and answers. */
    private fun service(answer: (String) -> String?): Pair<ServerSocket, CopyOnWriteArrayList<String>> {
        val listener = ServerSocket(0, 5, InetAddress.getByName("127.0.0.1"))
        val messages = CopyOnWriteArrayList<String>()
        thread(isDaemon = true) {
            while (!listener.isClosed) {
                val client = runCatching { listener.accept() }.getOrNull() ?: break
                client.use {
                    val buffer = ByteArray(2048)
                    val text = String(buffer, 0, maxOf(0, it.getInputStream().read(buffer)))
                    messages += text
                    answer(text)?.let { reply -> it.getOutputStream().write(reply.toByteArray()) }
                }
            }
        }
        return listener to messages
    }

    @Test
    fun `etaHEN version 1 and ezRemote read their numbers`() {
        val (etaHen, messages) = service { if ("busy" in it) "{\"res\":\"${0x80A30015.toInt()}\"}\u0000" else "{\"res\":\"0\"}" }
        etaHen.use {
            val installer = EtaHenMessageInstaller("127.0.0.1", it.localPort)
            installer.install(request, operation)
            assertEquals("{\"url\":\"${request.url}\"}", messages.single())
            val error = assertThrows(UserException::class.java) { installer.install(InstallRequest("http://busy/a.pkg", "x"), operation) }
            assertTrue(error.message!!, "0x80A30015" in error.message!! && "something else" in error.message!!)
            assertThrows(UserException::class.java) { installer.install(InstallRequest("http://a/" + "b".repeat(1000), "x"), operation) }
        }
        val (ezRemote, addresses) = service { if ("bad" in it) "-2136801277" else "0" }
        ezRemote.use {
            val installer = EzRemoteInstaller("127.0.0.1", it.localPort)
            installer.install(request, operation)
            assertEquals(request.url, addresses.single())
            assertTrue("0x80A30003" in assertThrows(UserException::class.java) { installer.install(InstallRequest("http://bad", "x"), operation) }.message!!)
        }
        val (silent, _) = service { null }
        silent.use { assertThrows(UserException::class.java) { EzRemoteInstaller("127.0.0.1", it.localPort).install(request, operation) } }
    }

    private fun receiver(results: List<Int>): TestHttpServer {
        var call = 0
        return TestHttpServer { r ->
            when (r.path) {
                "/api/install" -> TestAnswer(200, if ("missing" in r.text) "{\"status\":\"fail\",\"error\":\"no url\"}" else "{\"status\":\"success\"}")
                "/api/version" -> TestAnswer(200, if (results.isEmpty()) "{\"build\":\"1\"}" else "{\"build\":\"1\",\"last_install_rc\":${results[minOf(call++, results.size - 1)]}}")
                "/api" -> TestAnswer(200, "{\"status\":\"fail\",\"error\":\"Unsupported method: use POST /api/install\"}")
                else -> TestAnswer(404, "")
            }
        }
    }

    @Test
    fun `the receiver of pkg-sender reports the result a moment later`() {
        receiver(listOf(-998, -998, 0)).use { server ->
            ReceiverInstaller("127.0.0.1", server.port).install(request, operation)
            val sent = JsonText.objectOf(server.requests.first().text)!!
            assertEquals("direct", sent.text("type"))
            assertEquals("Game \"One\"", sent.text("name"))
            assertEquals(request.iconUrl, sent.text("icon_url"))
            assertEquals(4, server.requests.size)
        }
        receiver(listOf(-998, 0x80A30002.toInt())).use { server ->
            assertTrue("free space" in assertThrows(UserException::class.java) { ReceiverInstaller("127.0.0.1", server.port).install(request, operation) }.message!!)
        }
        receiver(emptyList()).use { server ->
            ReceiverInstaller("127.0.0.1", server.port).install(request, operation)
            assertThrows(UserException::class.java) { ReceiverInstaller("127.0.0.1", server.port).install(InstallRequest("missing", "x"), operation) }
        }
    }

    @Test
    fun `tells the services on port 12800 apart`() {
        remoteInstaller { "" }.use { assertEquals(InstallerKind.RemoteInstaller, InstallerFinder.webService("127.0.0.1", it.port, operation)?.kind) }
        receiver(emptyList()).use { assertEquals(InstallerKind.Receiver, InstallerFinder.webService("127.0.0.1", it.port, operation)?.kind) }
        TestHttpServer { if (it.path == "/") TestAnswer(200, "<title>etaHEN DPIv2</title>") else TestAnswer(404, "Not found") }.use {
            assertEquals(InstallerKind.EtaHen2, InstallerFinder.webService("127.0.0.1", it.port, operation)?.kind)
        }
        TestHttpServer { TestAnswer(200, "<title>Router</title>") }.use { assertNull(InstallerFinder.webService("127.0.0.1", it.port, operation)) }
    }

    /** The PS4 side of the GoldHEN way: the BinLoader Server and the program that connects back. */
    private class FakePs4(private val doesConnect: Boolean = true) : AutoCloseable {
        class Package(val url: String, val name: String, val id: String, val type: String, val size: Long, val icon: ByteArray)

        val listener = ServerSocket(0, 5, InetAddress.getByName("127.0.0.1"))
        val packages = CopyOnWriteArrayList<Package>()
        @Volatile var programs = 0

        /** Packages whose connection has ended before the program was ready for the next one. */
        @Volatile var closedEarly = 0
        private val end = CountDownLatch(1)

        /** Waits until the program has got the number 0. */
        fun hasEnded(): Boolean = end.await(5, TimeUnit.SECONDS)

        init {
            thread(isDaemon = true) {
                while (!listener.isClosed) {
                    val program = runCatching { listener.accept() }.getOrNull()?.use { it.getInputStream().readBytes() } ?: break
                    programs++
                    val original = GoldHenInstaller::class.java.getResourceAsStream("ps4-installer.bin")!!.readBytes()
                    val place = original.indexOf(ByteArray(6) { 0xB4.toByte() })
                    assertEquals(original.size, program.size)
                    val address = (0..3).joinToString(".") { (program[place + it].toInt() and 0xFF).toString() }
                    if (doesConnect) run(address, program.u16be(place + 4))
                }
            }
        }

        private fun run(address: String, port: Int) {
            while (true) {
                Socket(address, port).use { socket ->
                    val input = socket.getInputStream()
                    if (read(input, 4).i32le(0) != 1) {
                        end.countDown()
                        return
                    }
                    fun data() = read(input, read(input, 4).i32le(0))
                    packages += Package(String(data()), String(data()), String(data()), String(data()), read(input, 8).i64le(0), data())
                    // The PS4 needs a moment to accept the download. The connection has to stay open until then.
                    socket.soTimeout = 300
                    try {
                        if (input.read() < 0) closedEarly++
                    } catch (_: SocketTimeoutException) {
                        // Still open.
                    }
                }
                Thread.sleep(100)
            }
        }

        private fun read(input: InputStream, count: Int): ByteArray = ByteArray(count).also { buffer ->
            var done = 0
            while (done < count) done += input.read(buffer, done, count - done).also { check(it > 0) }
        }

        override fun close() = listener.close()
    }

    @Test
    fun `GoldHEN takes several packages with one program`() {
        FakePs4().use { console ->
            val icon = ByteArray(100_000) { it.toByte() }
            GoldHenInstaller("127.0.0.1", "127.0.0.1", listOf(console.listener.localPort)).use { installer ->
                installer.install(InstallRequest("http://a/1.pkg", "Überraschung", "ID1", "GD", 5_000_000_000, icon = icon, manifestUrl = "http://a/1.json"), operation)
                installer.install(InstallRequest("http://a/2.pkg", "", "ID2", "AC", 7), operation)
            }
            assertEquals(1, console.programs)
            assertTrue(console.hasEnded())
            assertEquals(0, console.closedEarly)
            val (first, second) = console.packages
            assertEquals(listOf("http://a/1.json", "Überraschung", "ID1", "PS4GD"), listOf(first.url, first.name, first.id, first.type))
            assertEquals(5_000_000_000, first.size)
            assertArrayEquals(icon, first.icon)
            assertEquals(listOf("http://a/2.pkg", "ID2", "ID2", "PS4AC"), listOf(second.url, second.name, second.id, second.type))
            assertEquals(0, second.icon.size)
        }
    }

    @Test
    fun `GoldHEN errors have a reason`() {
        val closed = ServerSocket(0).use { it.localPort }
        assertTrue("BinLoader Server" in assertThrows(UserException::class.java) { GoldHenInstaller("127.0.0.1", "127.0.0.1", listOf(closed)).install(request, operation) }.message!!)
    }

    @Test
    fun `the program gets the own address`() {
        val original = GoldHenInstaller::class.java.getResourceAsStream("ps4-installer.bin")!!.readBytes()
        assertEquals(16396, original.size)
        val program = GoldHenInstaller.program("192.168.1.250", 50123)
        val place = original.indexOf(ByteArray(6) { 0xB4.toByte() })
        assertArrayEquals(byteArrayOf(192.toByte(), 168.toByte(), 1, 250.toByte(), 0xC3.toByte(), 0xCB.toByte()), program.copyOfRange(place, place + 6))
        assertFalse(program.contentEquals(original))
        assertThrows(IllegalArgumentException::class.java) { GoldHenInstaller.program("ps4.local", 1) }
    }

    @Test
    fun `a package from the internet is read in parts`() {
        val data = ByteArray(300_000) { (it * 31).toByte() }
        var cuts = 2
        TestHttpServer { r -> TestHttpServer.file(r, data, cutAfter = if (r.headers["range"] != "bytes=0-0" && cuts-- > 0) 1000 else null) }.use { server ->
            com.psmultitools.core.net.HttpSource.open("http://127.0.0.1:${server.port}/files/My%20Game.pkg?x=1").use { source ->
                assertEquals(300_000, source.size)
                assertEquals("My Game.pkg", source.name)
                val part = ByteArray(50_000)
                source.readFully(100_000, part)
                assertArrayEquals(data.copyOfRange(100_000, 150_000), part)
                source.readFully(150_000, part)
                assertArrayEquals(data.copyOfRange(150_000, 200_000), part)
                assertEquals(-1, source.read(300_000, part, 0, 1))
            }
            // Reading on uses the same connection: one test, one request, two after lost connections.
            assertTrue("${server.requests.size}", server.requests.size <= 4)
        }
        TestHttpServer { TestAnswer(200, data) }.use { server ->
            assertThrows(UserException::class.java) { com.psmultitools.core.net.HttpSource.open("http://127.0.0.1:${server.port}/a.pkg") }
        }
    }

    @Test
    fun `installers fit their consoles`() {
        assertEquals(listOf(InstallerKind.RemoteInstaller, InstallerKind.GoldHen), InstallerKind.of(ConsoleId.PS4))
        assertEquals(4, InstallerKind.of(ConsoleId.PS5).size)
        assertTrue(MemorySource(ByteArray(1)).size == 1L && URI(request.url).port == 19397)
    }
}
