package com.psmultitools.core.ps3

import com.psmultitools.core.io.Operation
import com.psmultitools.core.io.UserException
import com.psmultitools.core.io.quietly
import com.psmultitools.core.io.readAt
import com.psmultitools.core.net.ConsoleText
import com.psmultitools.core.net.TestAnswer
import com.psmultitools.core.net.TestHttpServer
import com.psmultitools.core.net.TestRequest
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertThrows
import org.junit.Assert.assertTrue
import org.junit.Test
import java.io.EOFException
import java.net.InetAddress
import java.net.ServerSocket
import java.util.concurrent.CancellationException
import kotlin.concurrent.thread
import kotlin.random.Random

class WebManTest {
    private val operation = Operation()

    private fun resource(name: String): String = javaClass.getResource("/ps3/$name")!!.readBytes().toString(Charsets.UTF_8).replace("\r\n", "\n")

    private fun escape(text: String) = text.replace("\\", "\\\\").replace("\n", "\\n").replace("\u0000", "\\0")

    private fun expected(kind: String) = resource("webman-expected.txt").lines().filter { it.startsWith("$kind|") }

    private fun client(answer: (TestRequest) -> TestAnswer): Pair<TestHttpServer, WebManClient> = TestHttpServer(answer = answer).let { it to WebManClient("127.0.0.1", it.port) }

    @Test
    fun `reads pages and lists as the desktop program does`() {
        fun upper(value: Boolean) = if (value) "True" else "False"
        assertEquals(expected("list"), WebManPages.parseList(resource("list.html"), "/net0/PS3ISO").map { "list|${it.name}|${it.path}|${upper(it.isFolder)}|${it.size}" })
        assertEquals(expected("start"), WebManPages.parseList(resource("start.html"), "").map { "start|${it.name}|${it.path}|${upper(it.isFolder)}|${it.size}" })
        assertEquals(expected("server"), WebManPages.parseServers(resource("start.html")).map { "server|${it.name}|${it.host}|${it.port}" })
        assertEquals(expected("game"), WebManPages.parseGames(resource("games.xml")).entries.sortedBy { it.key }.map { "game|${it.key}|${it.value.title}|${it.value.icon}" })
        assertEquals(expected("page"), resource("pages.txt").split("----\n").map { "page|${escape(WebManPages.textOf(it))}|${WebManPages.mountAnswer(it)?.let(::escape)}" })
    }

    @Test
    fun `finds a game by its path in upper or lower case`() {
        assertEquals("Café Racer", WebManPages.parseGames(resource("games.xml"))["/DEV_HDD0/ps2iso/CAFÉ racer.ISO"]?.title)
    }

    @Test
    fun `escapes and reads paths as the desktop program does`() {
        for (line in expected("escape")) {
            val (_, path, escaped, value) = line.split('|')
            assertEquals(escaped, WebManPath.escape(path))
            assertEquals(value, WebManPath.escapeValue(path))
        }
        for (line in expected("unescape")) assertEquals(line.split('|')[2], WebManPath.unescape(line.split('|')[1]))
        assertEquals("/PS3ISO/Caf%E9%20%2B.iso", WebManPath.escape("/PS3ISO/Café +.iso".toByteArray(Charsets.ISO_8859_1)))
    }

    @Test
    fun `builds the same commands as the desktop program`() {
        val commands = WebManCommands.all.map { command ->
            val values = command.inputs.map { if (it.kind == WebManInputKind.ConsolePath) " /dev_hdd0/packages/A b.pkg " else "http://192.168.1.2:8080/a b.pkg?x=1" }
            listOf(
                "command", command.id, command.topic.name, command.label, command.description, command.sendLabel, command.question.orEmpty(),
                if (command.endsConnection) "True" else "False", if (command.takesLong) "True" else "False", command.pathFor(values),
            ).joinToString("|")
        }
        assertEquals(expected("command"), commands)
        assertEquals("Ends the running game and shows the XMB. A running game ends without saving.", WebManCommands.find("exit").confirmation)
        assertNull(WebManCommands.find("play").confirmation)
        assertEquals(listOf("play", "exit", "refresh", "info", "restart", "shutdown"), WebManCommands.mostUsed.map { it.id })
        assertEquals("download-package", WebManCommands.withInputs.first().id)
        assertEquals(WebManCommands.all.size, WebManCommands.withInputs.size + WebManTopic.entries.sumOf { WebManCommands.buttonsOf(it).size })
    }

    @Test
    fun `checks the values of the commands`() {
        val package1 = WebManCommands.find("download-package").inputs[0]
        assertNull(package1.check(" https://example.com/a.pkg "))
        assertNotNull(package1.check("example.com/a.pkg"))
        assertNull(package1.check("http://example.com/My Game.pkg"))
        assertTrue(package1.check("http://example.com/a.pkg?a=1&b=2")!!.contains("&"))
        assertNull(WebManCommands.find("browser").inputs[0].check("http://example.com/?a=1&b=2"))
        val folder = WebManCommands.find("download-file").inputs[1]
        assertNull(folder.check("/dev_hdd0/packages"))
        for (wrong in listOf("", "/", "dev_hdd0", "/dev_hdd0/")) assertNotNull(folder.check(wrong))
    }

    @Test
    fun `sends a command and reads the answer`() {
        val (server, client) = client { TestAnswer(200, "<html><body>webMAN MOD<br>12 games found<br>Done</body></html>") }
        server.use {
            val reply = client.send(WebManCommands.find("refresh"), emptyList(), operation)
            assertTrue(reply.isAccepted)
            assertEquals("12 games found\nDone", reply.text)
            assertEquals("Scan for games: 12 games found, Done", WebManCommands.find("refresh").resultOf(reply))
            assertEquals("/refresh.ps3?xmb", server.requests.single().path)
        }
        assertEquals("Eject the disc: sent to the PS3.", WebManCommands.find("eject").resultOf(WebManReply(true, "")))
    }

    @Test
    fun `explains refused commands`() {
        val (server, client) = client { TestAnswer(it.path.removePrefix("/").toInt(), "") }
        server.use {
            assertEquals("This version of webMAN MOD does not know the command.", client.send("/501", operation).text)
            assertEquals("webMAN MOD is busy. Try again when it has finished.", client.send("/503", operation).text)
            assertEquals("The path does not exist on the PS3.", client.send("/404", operation).text)
            assertEquals("The console answered with error 500.", client.send("/500", operation).text)
            assertFalse(client.send("/403", operation).isAccepted)
        }
        val (second, other) = client { TestAnswer(200, "ERROR: Not in XMB!") }
        second.use { assertEquals(WebManReply(false, "ERROR: Not in XMB!"), other.send("/xmb.ps3", operation)) }
    }

    @Test
    fun `a console that restarts does not answer`() {
        ServerSocket(0, 5, InetAddress.getByName("127.0.0.1")).use { listener ->
            thread(isDaemon = true) {
                quietly { while (true) listener.accept().use { it.getInputStream().read() } }
            }
            val client = WebManClient("127.0.0.1", listener.localPort)
            assertEquals(WebManReply(true, ""), client.send(WebManCommands.find("restart"), emptyList(), operation))
            assertThrows(UserException::class.java) { client.send(WebManCommands.find("eject"), emptyList(), operation) }
        }
        // Nobody is there at all.
        val port = ServerSocket(0).use { it.localPort }
        val error = assertThrows(UserException::class.java) { WebManClient("127.0.0.1", port).send(WebManCommands.find("restart"), emptyList(), operation) }
        assertEquals("No answer from 127.0.0.1. Check the address and that webMAN MOD is running on the PS3.", error.message)
        assertFalse(WebManClient("127.0.0.1", port).isReachable(operation))
    }

    @Test
    fun `reads the state, folders, servers and games`() {
        val (server, client) = client { request ->
            when (request.path) {
                "/cpursx_ps3" -> TestAnswer(200, "<html><body>CPU: 58°C (MAX: 68°C)<br>RSX: 61°C</body></html>")
                "/net0/PS3ISO/" -> TestAnswer(200, resource("list.html"))
                "/" -> TestAnswer(200, resource("start.html"))
                "/dev_hdd0/xmlhost/game_plugin/mygames.xml" -> TestAnswer(200, resource("games.xml"))
                else -> TestAnswer(404, "")
            }
        }
        server.use {
            assertEquals(WebManStatus(58, 61), client.readStatus(operation))
            assertEquals("CPU 58 °C, RSX 61 °C", WebManCommands.statusText(client.readStatus(operation)))
            assertEquals(7, client.list("/net0/PS3ISO/", operation)?.size)
            assertNull(client.list("/net0/NONE", operation))
            assertEquals(WebManServer("net0", "192.168.1.20", 38008), client.listServers(operation).first())
            assertEquals(2, client.readGames(operation).size)
            assertTrue(client.isReachable(operation))
        }
    }

    @Test
    fun `reads files from the start and in parts`() {
        val data = Random(1).nextBytes(700_000)
        val (server, client) = client { if (it.path == "/dev_hdd0/a.iso") TestAnswer(200, data, "application/octet-stream") else TestAnswer(404, "") }
        server.use {
            assertArrayEquals(data, client.get("/dev_hdd0/a.iso", data.size, operation))
            assertNull(client.get("/dev_hdd0/a.iso", data.size - 1, operation))
            assertNull(client.get("/dev_hdd0/b.iso", 100, operation))
            assertNull(client.open("/dev_hdd0/b.iso", operation))
            client.openStart("/dev_hdd0/a.iso", 600_000, operation)!!.use { start ->
                assertEquals(data.size.toLong(), start.size)
                assertArrayEquals(data.copyOfRange(400_000, 500_000), start.readAt(400_000, 100_000))
                assertArrayEquals(data.copyOfRange(10, 20), start.readAt(10, 10))
                assertThrows(EOFException::class.java) { start.readAt(599_999, 2) }
            }
            client.open("/dev_hdd0/a.iso", operation)!!.use { assertArrayEquals(data, it.stream.readBytes()) }
        }
    }

    @Test
    fun `reports a file that ends too early`() {
        val (server, client) = client { TestAnswer(200, ByteArray(1000), "application/octet-stream", cutAfter = 500) }
        server.use {
            assertThrows(UserException::class.java) { client.get("/a", 1000, operation) }
            client.open("/a", operation)!!.use { content -> assertThrows(EOFException::class.java) { assertNull(content.stream.readBytes()) } }
        }
    }

    @Test
    fun `reads answers without a length and in parts`() {
        fun serve(answer: String, reset: Boolean = false): ServerSocket = ServerSocket(0, 5, InetAddress.getByName("127.0.0.1")).also { listener ->
            thread(isDaemon = true) {
                quietly {
                    while (true) listener.accept().use { socket ->
                        socket.getInputStream().read(ByteArray(4096))
                        if (reset) socket.setSoLinger(true, 0)
                        socket.getOutputStream().write(answer.toByteArray())
                        if (reset) Thread.sleep(200)
                    }
                }
            }
        }
        val answers = listOf(
            serve("HTTP/1.0 200 OK\r\nContent-Type: text/html\r\n\r\nUnmounted OK"),
            serve("HTTP/1.0 200 OK\r\nContent-Type: text/html\r\n\r\nUnmounted OK", reset = true),
            serve("HTTP/1.1 200 OK\r\nTransfer-Encoding: chunked\r\n\r\n9\r\nUnmounted\r\n3;x=y\r\n OK\r\n0\r\n\r\n"),
            serve("HTTP/1.1 100 Continue\r\n\r\nHTTP/1.1 200 OK\r\nContent-Length: 12\r\n\r\nUnmounted OK"),
        )
        for (listener in answers) listener.use { assertEquals("Unmounted OK", WebManClient("127.0.0.1", it.localPort).send("/mount.ps3/unmount", operation).text) }
        for (wrong in listOf("nonsense\r\n\r\n", "HTTP/1.1 200 OK\r\nTransfer-Encoding: chunked\r\n\r\nzz\r\n", "HTTP/1.1 200 OK\r\nTransfer-Encoding: chunked\r\n\r\n9\r\nUnm")) {
            serve(wrong).use { assertThrows(UserException::class.java) { WebManClient("127.0.0.1", it.localPort).send("/mount.ps3/unmount", operation) } }
        }
    }

    @Test
    fun `cancelling ends the waiting for an answer`() {
        ServerSocket(0, 5, InetAddress.getByName("127.0.0.1")).use { listener ->
            val job = Operation()
            thread(isDaemon = true) {
                Thread.sleep(300)
                job.cancel()
            }
            val start = System.nanoTime()
            assertThrows(CancellationException::class.java) { WebManClient("127.0.0.1", listener.localPort).send(WebManCommands.find("restart"), emptyList(), job) }
            assertTrue(System.nanoTime() - start < 3_000_000_000)
        }
    }

    @Test
    fun `decodes texts of old programs`() {
        assertEquals("Größe", ConsoleText.decode("Größe".toByteArray()))
        assertEquals("Größe", ConsoleText.decode("Größe".toByteArray(Charsets.ISO_8859_1)))
        assertEquals("a & b < c", ConsoleText.decodeHtml("a &amp; b &lt; c"))
        for (line in resource("entities.txt").lines().filter { it.isNotEmpty() }) {
            val (name, code) = line.split(' ')
            assertEquals(name, code.toInt().toChar().toString(), ConsoleText.decodeHtml("&$name;"))
        }
    }

    @Test
    fun `damaged pages give empty lists`() {
        val page = resource("list.html")
        for (cut in 0 until page.length step 37) WebManPages.parseList(page.substring(0, cut), "/net0/PS3ISO")
        val games = resource("games.xml")
        for (cut in 0 until games.length step 23) WebManPages.parseGames(games.substring(cut))
        assertEquals(emptyList<WebManEntry>(), WebManPages.parseList("<tr><td><a class=\"", ""))
    }
}
