package com.psmultitools.core.install

import com.psmultitools.core.io.MemorySource
import com.psmultitools.core.io.RandomSource
import com.psmultitools.core.io.UserException
import org.junit.After
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertSame
import org.junit.Assert.assertThrows
import org.junit.Assert.assertTrue
import org.junit.Test
import java.io.IOException
import java.io.InputStream
import java.net.HttpURLConnection
import java.net.Socket
import java.net.URI
import java.util.concurrent.CopyOnWriteArrayList
import java.util.concurrent.CountDownLatch
import kotlin.concurrent.thread
import kotlin.random.Random

class PkgServerTest {
    private val log = CopyOnWriteArrayList<String>()
    private val server = PkgServer.start(0) { log += it }
    private val data = Random(1).nextBytes(3_500_000)
    private val shared = server.share("Spiel 1 ä.pkg", MemorySource(data), "a", byteArrayOf(1, 2, 3))
    private val address = server.addressOf(shared, "127.0.0.1")

    @After
    fun stop() = server.close()

    private fun open(url: String, vararg headers: Pair<String, String>, method: String = "GET"): HttpURLConnection =
        (URI(url).toURL().openConnection() as HttpURLConnection).apply {
            requestMethod = method
            headers.forEach { (key, value) -> setRequestProperty(key, value) }
        }

    @Test
    fun `sends a complete file and counts it`() {
        assertEquals(0.0, shared.progress, 0.0)
        val answer = open(address)
        assertEquals(200, answer.responseCode)
        assertEquals("bytes", answer.getHeaderField("Accept-Ranges"))
        assertEquals("attachment; filename*=UTF-8''Spiel%201%20%C3%A4.pkg", answer.getHeaderField("Content-Disposition"))
        assertArrayEquals(data, answer.inputStream.readBytes())
        shared.waitFor(1.0)
        assertEquals(data.size.toLong(), shared.loaded)
    }

    @Test
    fun `answers ranges like a big server`() {
        fun range(text: String, vararg more: Pair<String, String>) = open(address, "Range" to text, *more)
        range("bytes=0-99").run {
            assertEquals(206, responseCode)
            assertEquals("bytes 0-99/${data.size}", getHeaderField("Content-Range"))
            assertArrayEquals(data.copyOf(100), inputStream.readBytes())
        }
        assertArrayEquals(data.copyOfRange(3_000_000, data.size), range("bytes=3000000-").inputStream.readBytes())
        assertArrayEquals(data.copyOfRange(data.size - 500, data.size), range("bytes=-500").inputStream.readBytes())
        assertArrayEquals(data.copyOfRange(data.size - 10, data.size), range("bytes=${data.size - 10}-99999999").inputStream.readBytes())
        range("bytes=${data.size}-").run {
            assertEquals(416, responseCode)
            assertEquals("bytes */${data.size}", getHeaderField("Content-Range"))
        }
        // Several ranges and other units are ignored.
        assertEquals(200, range("bytes=0-1,5-6").responseCode)
        assertEquals(200, range("lines=0-1").responseCode)
        // A range counts only when the file is still the same.
        assertEquals(200, range("bytes=0-99", "If-Range" to "\"other\"").responseCode)
        assertEquals(206, range("bytes=0-99", "If-Range" to open(address, method = "HEAD").getHeaderField("ETag")).responseCode)
    }

    @Test
    fun `ignores what is no range`() {
        fun range(text: String) = open(address, "Range" to text).let { "${it.responseCode} ${it.getHeaderField("Content-Range") ?: "-"}" }
        val size = data.size
        for (text in listOf("bytes", "bytes=", "bytes=-", "bytes=a-b", "bytes=a-5", "bytes=5-b", "bytes=+1-2", "bytes 0-1", "bytes=5")) assertEquals(text, "200 -", range(text))
        for (text in listOf("bytes=-0", "bytes=5-4", "bytes=$size-${size + 1}", "bytes=99999999999999999999-")) assertEquals(text, "416 bytes */$size", range(text))
        assertEquals("206 bytes 1-2/$size", range("BYTES= 1 - 2 "))
        assertEquals("206 bytes 0-${size - 1}/$size", range("bytes=-99999999"))
        assertEquals("206 bytes ${size - 1}-${size - 1}/$size", range("bytes=${size - 1}-"))
        assertEquals("206 bytes 0-${size - 1}/$size", range("bytes=0-99999999999999999999"))
    }

    @Test
    fun `counts blocks once`() {
        repeat(3) { assertEquals(1 shl 20, open(address, "Range" to "bytes=0-1048575").inputStream.readBytes().size) }
        shared.waitFor(0.25)
    }

    @Test
    fun `keeps a connection open for several requests and ignores a query`() {
        Socket("127.0.0.1", server.port).use { socket ->
            val path = URI(address).path
            socket.getOutputStream().write(("HEAD $path?product=0012&x=1 HTTP/1.1\r\nHost: a\r\n\r\n" + "GET $path HTTP/1.1\r\nHost: a\r\nRange: bytes=5-9\r\n\r\n").toByteArray())
            val input = socket.getInputStream()
            val head = readHeader(input)
            assertTrue(head, head.startsWith("HTTP/1.1 200 OK") && "Content-Length: ${data.size}" in head && "keep-alive" in head)
            val second = readHeader(input)
            assertTrue(second, second.startsWith("HTTP/1.1 206"))
            assertArrayEquals(data.copyOfRange(5, 10), ByteArray(5) { input.read().toByte() })
        }
    }

    @Test
    fun `offers icon and description`() {
        assertArrayEquals(byteArrayOf(1, 2, 3), open(server.iconOf(shared, "127.0.0.1")!!).inputStream.readBytes())
        val content = SendPackage("Game", "a.pkg", "a", 3500000, digest = "AB".repeat(32), address = address)
        val manifest = open(server.manifestOf(content, address, "127.0.0.1")).inputStream.readBytes().toString(Charsets.UTF_8)
        assertEquals(
            "{\"originalFileSize\":3500000,\"packageDigest\":\"${"AB".repeat(32)}\",\"numberOfSplitFiles\":1,\"pieces\":[{\"url\":\"$address\",\"fileOffset\":0,\"fileSize\":3500000,\"hashValue\":\"${"0".repeat(40)}\"}]}",
            manifest,
        )
        assertNull(server.iconOf(server.share("b.pkg", MemorySource(ByteArray(4)), "b"), "127.0.0.1"))
    }

    @Test
    fun `refuses everything else`() {
        assertEquals(404, open("http://127.0.0.1:${server.port}/pkg/123456789abc.pkg").responseCode)
        assertEquals(404, open("http://127.0.0.1:${server.port}/../../etc/passwd").responseCode)
        assertEquals(404, open("http://127.0.0.1:${server.port}/pkg/${shared.id}.json").responseCode)
        assertEquals(405, open(address, method = "DELETE").responseCode)
        val page = open("http://127.0.0.1:${server.port}/").inputStream.readBytes().toString(Charsets.UTF_8)
        assertTrue(page, "Spiel 1 ä.pkg" in page)
        Socket("127.0.0.1", server.port).use { socket ->
            socket.getOutputStream().write("NONSENSE\r\n\r\n".toByteArray())
            assertTrue(readHeader(socket.getInputStream()).startsWith("HTTP/1.1 400"))
        }
    }

    @Test
    fun `the address depends on the file`() {
        assertEquals(shared, server.share("Spiel 1 ä.pkg", MemorySource(data), "a"))
        assertTrue(server.share("Spiel 1 ä.pkg", MemorySource(data), "other folder").id != shared.id)
        server.remove(shared)
        assertEquals(404, open(address).responseCode)
    }

    @Test
    fun `a second try goes on where the console stopped`() {
        fun shareAgain() = server.share("Spiel 1 ä.pkg", MemorySource(data), "a")
        assertEquals(1 shl 20, open(address, "Range" to "bytes=0-1048575").inputStream.readBytes().size)
        shared.waitFor(0.25)
        assertTrue(shared.lastRequest > 0)
        assertSame(shared, shareAgain())
        assertEquals(0L, shared.lastRequest)
        assertEquals(0.25, shared.progress, 0.0001)
        assertArrayEquals(data, open(address).inputStream.readBytes())
        shared.waitFor(1.0)
        // The console had everything, so it starts from the beginning.
        val again = shareAgain()
        assertEquals(address, server.addressOf(again, "127.0.0.1"))
        assertEquals(0L, again.loaded)
        assertArrayEquals(data, open(address).inputStream.readBytes())
        again.waitFor(1.0)
    }

    /** A drive that was unplugged. */
    private class BrokenSource(private val read: () -> Int = { throw IOException("The drive is gone") }) : RandomSource {
        override val size = 100L

        @Volatile var isClosed = false

        override fun read(position: Long, buffer: ByteArray, offset: Int, count: Int): Int = read()

        override fun close() {
            isClosed = true
        }
    }

    @Test
    fun `a file that is gone appears in the log`() {
        val item = server.share("c.pkg", BrokenSource(), "c")
        assertEquals(0, open(server.addressOf(item, "127.0.0.1")).inputStream.readBytes().size)
        waitUntil { log.any { "The drive is gone" in it } }
    }

    /** The drive is back, or the user has chosen the file again. */
    @Test
    fun `a new try reads from the new file`() {
        val broken = BrokenSource()
        val item = server.share("c.pkg", broken, "c")
        assertEquals(0, open(server.addressOf(item, "127.0.0.1")).inputStream.readBytes().size)
        val content = Random(2).nextBytes(100)
        assertSame(item, server.share("c.pkg", MemorySource(content), "c"))
        assertTrue(broken.isClosed)
        assertArrayEquals(content, open(server.addressOf(item, "127.0.0.1")).inputStream.readBytes())

        // A file that is being read stays open until then.
        val isReading = CountDownLatch(1)
        val goesOn = CountDownLatch(1)
        val slow = BrokenSource {
            isReading.countDown()
            goesOn.await()
            100
        }
        val other = server.share("d.pkg", slow, "d")
        val answer = open(server.addressOf(other, "127.0.0.1"))
        val reader = thread { assertEquals(100, answer.inputStream.readBytes().size) }
        isReading.await()
        server.share("d.pkg", MemorySource(content), "d")
        assertFalse(slow.isClosed)
        goesOn.countDown()
        reader.join()
        waitUntil { slow.isClosed }
    }

    @Test
    fun `says when the port is taken`() {
        val error = assertThrows(UserException::class.java) { PkgServer.start(server.port) }
        assertTrue(error.message!!, "in use" in error.message!!)
    }

    /** The server counts a block after it has sent it, so the client can be faster. */
    private fun SharedPackage.waitFor(expected: Double) = waitUntil { progress == expected }

    private fun waitUntil(condition: () -> Boolean) {
        val end = System.nanoTime() + 10_000_000_000
        while (!condition()) {
            assertTrue("The server took too long. $log", System.nanoTime() < end)
            Thread.sleep(5)
        }
    }

    private fun readHeader(input: InputStream): String {
        val text = StringBuilder()
        while (!text.endsWith("\r\n\r\n")) text.append(input.read().also { check(it >= 0) { text } }.toChar())
        return text.toString()
    }
}
