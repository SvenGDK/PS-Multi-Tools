package com.psmultitools.core.downloads

import com.psmultitools.core.io.DiskFolder
import com.psmultitools.core.io.HttpStatusException
import com.psmultitools.core.io.Operation
import com.psmultitools.core.io.UserException
import com.psmultitools.core.io.sha256
import com.psmultitools.core.io.toHex
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertThrows
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import java.io.IOException
import java.util.concurrent.CancellationException
import java.util.concurrent.CountDownLatch
import java.util.concurrent.atomic.AtomicInteger
import kotlin.concurrent.thread
import kotlin.random.Random

class FileDownloadTest {
    @get:Rule
    val temporary = TemporaryFolder()

    private val folder get() = DiskFolder(temporary.root)
    private val data = Random(1).nextBytes(700_000)
    private val download = FileDownload(null, 1, 500)

    private fun names(): List<String> = temporary.root.list()!!.sorted()

    private fun contentOf(name: String): ByteArray = temporary.root.resolve(name).readBytes()

    private inline fun server(noinline answer: (FileServer.Request) -> Unit, block: (FileServer) -> Unit) = FileServer(answer = answer).use(block)

    @Test
    fun `downloads a file and shows the progress`() = server({ it.file(data) }) { server ->
        val operation = Operation()
        val file = download.download(server.address("/a.bin"), folder, "a.bin", operation, sha256(data).toHex().lowercase())
        assertEquals("a.bin", file.name)
        assertArrayEquals(data, contentOf("a.bin"))
        assertEquals(listOf("a.bin"), names())
        assertEquals(1.0, operation.progress.value.fraction!!, 0.0)
        val request = server.requests.single()
        assertEquals("identity", request.headers["accept-encoding"])
        assertTrue(request.headers.getValue("user-agent").startsWith("PSMultiTools"))
        assertNull(request.headers["range"])
    }

    @Test
    fun `asks for name and size`() = server({ request ->
        when (request.path) {
            "/with-name" -> request.file(data, headers = arrayOf("Content-Disposition" to "attachment; filename=\"a \\\"b\\\".zip\"; filename*=UTF-8''K%C3%A4se%20%5B1%5D.zip"))
            "/plain" -> request.file(data, headers = arrayOf("Content-Disposition" to "attachment; filename=plain.zip"))
            "/no-range%20(1).zip?x=/y" -> request.head(200, "Content-Length" to 5)
            "/no-size/" -> request.head(200)
            else -> request.head(204)
        }
    }) { server ->
        assertEquals(RemoteFile(server.address("/with-name"), "Käse [1].zip", 700_000, true), download.probe(server.address("/with-name")))
        assertEquals("plain.zip", download.probe(server.address("/plain")).fileName)
        assertEquals(RemoteFile(server.address("/no-range (1).zip?x=/y"), "no-range (1).zip", 5, false), download.probe(server.address("/no-range (1).zip?x=/y")))
        assertEquals(RemoteFile(server.address("/no-size/"), "no-size", null, false), download.probe(server.address("/no-size/")))
        assertEquals("download", download.probe(server.address("")).fileName)
    }

    @Test
    fun `continues after a lost connection`() {
        val count = AtomicInteger()
        server({ it.file(data, cutAfter = if (count.incrementAndGet() < 4) 150_000 else null) }) { server ->
            download.download(server.address("/a.bin"), folder, "a.bin", Operation(), sha256(data).toHex())
            assertArrayEquals(data, contentOf("a.bin"))
            assertEquals(listOf("a.bin"), names())
            assertEquals(listOf(null, "bytes=150000-", "bytes=300000-", "bytes=450000-"), server.requests.map { it.headers["range"] })
            assertEquals(listOf(null, "\"1\"", "\"1\"", "\"1\""), server.requests.map { it.headers["if-range"] })
        }
    }

    @Test
    fun `the next call continues a failed download`() {
        var cut: Int? = 100_000
        server({ it.file(data, cutAfter = cut) }) { server ->
            val url = server.address("/a.bin")
            val error = assertThrows(IOException::class.java) { download.download(url, folder, "a.bin", Operation()) }
            assertEquals("The connection ended before the file was complete.", error.message)
            assertEquals(5, server.requests.size)
            assertEquals(listOf("a.bin.part", "a.bin.part.id"), names())
            assertArrayEquals(data.copyOf(500_000), contentOf("a.bin.part"))
            cut = null
            download.download(url, folder, "a.bin", Operation())
            assertEquals("bytes=500000-", server.requests.last().headers["range"])
            assertArrayEquals(data, contentOf("a.bin"))
            assertEquals(listOf("a.bin"), names())
        }
    }

    @Test
    fun `starts again when the file on the server has changed`() {
        val changed = Random(2).nextBytes(400_000)
        var isChanged = false
        server({ if (isChanged) it.file(changed, "\"2\"") else it.file(data, cutAfter = 60_000) }) { server ->
            assertThrows(IOException::class.java) { download.download(server.address("/a.bin"), folder, "a.bin", Operation()) }
            isChanged = true
            download.download(server.address("/a.bin"), folder, "a.bin", Operation())
            assertArrayEquals(changed, contentOf("a.bin"))
            assertEquals(6, server.requests.size)
        }
    }

    @Test
    fun `does not mix versions when the server ignores the mark`() {
        val changed = Random(2).nextBytes(700_000)
        var isChanged = false
        // This server sends a part of the new file although the client asked for the old one.
        server({ request ->
            if (!isChanged) return@server request.file(data, cutAfter = 60_000)
            val from = request.from ?: 0
            val range = if (request.from == null) null else "bytes $from-${changed.size - 1}/${changed.size}"
            request.head(if (range == null) 200 else 206, "ETag" to "\"2\"", "Content-Length" to changed.size - from, "Content-Range" to range)
            request.output.write(changed, from, changed.size - from)
        }) { server ->
            assertThrows(IOException::class.java) { download.download(server.address("/a.bin"), folder, "a.bin", Operation()) }
            isChanged = true
            download.download(server.address("/a.bin"), folder, "a.bin", Operation())
            assertArrayEquals(changed, contentOf("a.bin"))
        }
    }

    @Test
    fun `starts again without a mark or with one of another address`() {
        server({ it.file(data, tag = if (it.path == "/tag") "\"1\"" else null) }) { server ->
            temporary.root.resolve("a.bin.part").writeBytes(ByteArray(1000))
            temporary.root.resolve("a.bin.part.id").writeText("${server.address("/other")}\n\"1\"\n")
            download.download(server.address("/tag"), folder, "a.bin", Operation())
            assertArrayEquals(data, contentOf("a.bin"))
            temporary.root.resolve("b.bin.part").writeBytes(ByteArray(900_000))
            download.download(server.address("/b"), folder, "b.bin", Operation())
            assertArrayEquals(data, contentOf("b.bin"))
            for (mark in listOf("", "\n\n", server.address("/c"), "${server.address("/c")}\n", "x".repeat(100_000))) {
                temporary.root.resolve("c.bin.part").writeBytes(ByteArray(1000))
                temporary.root.resolve("c.bin.part.id").writeText(mark)
                download.download(server.address("/c"), folder, "c.bin", Operation())
                assertArrayEquals(data, contentOf("c.bin"))
            }
            assertTrue(server.requests.all { it.headers["range"] == null })
            assertEquals(listOf("a.bin", "b.bin", "c.bin"), names())
        }
    }

    @Test
    fun `finishes a partial file that is complete already`() = server({ it.file(data) }) { server ->
        temporary.root.resolve("a.bin.part").writeBytes(data)
        temporary.root.resolve("a.bin.part.id").writeText("${server.address("/a")}\n\"1\"\n")
        download.download(server.address("/a"), folder, "a.bin", Operation())
        assertArrayEquals(data, contentOf("a.bin"))
        assertEquals(1, server.requests.size)
        // A partial file that is longer than the one on the server belongs to another version.
        temporary.root.resolve("b.bin.part").writeBytes(ByteArray(800_000))
        temporary.root.resolve("b.bin.part.id").writeText("${server.address("/b")}\n\"1\"\n")
        download.download(server.address("/b"), folder, "b.bin", Operation())
        assertArrayEquals(data, contentOf("b.bin"))
        assertEquals(listOf("a.bin", "b.bin"), names())
    }

    @Test
    fun `notices a wrong size`() = server({ request ->
        request.head(200, "Content-Length" to data.size + 10)
        request.output.write(data)
    }) { server ->
        val error = assertThrows(IOException::class.java) { download.download(server.address("/a"), folder, "a.bin", Operation()) }
        assertEquals("The connection ended before the file was complete.", error.message)
        assertEquals(listOf("a.bin.part"), names())
        assertEquals(5, server.requests.size)
    }

    @Test
    fun `accepts a file without size`() = server({ request ->
        request.head(200)
        request.output.write(data)
    }) { server ->
        val operation = Operation()
        download.download(server.address("/a"), folder, "a.bin", operation)
        assertArrayEquals(data, contentOf("a.bin"))
        assertEquals("684 KB", operation.progress.value.status)
    }

    @Test
    fun `deletes a file with a wrong checksum`() = server({ it.file(data) }) { server ->
        val error = assertThrows(UserException::class.java) { download.download(server.address("/a"), folder, "a.bin", Operation(), "0".repeat(64)) }
        assertEquals("The checksum of the downloaded file is wrong. The file was deleted. Try again.", error.message)
        assertEquals(emptyList<String>(), names())
        // Values of another length are no SHA-256.
        download.download(server.address("/a"), folder, "a.bin", Operation(), "0123")
        assertEquals(listOf("a.bin"), names())
    }

    @Test
    fun `follows redirections`() = server({ request ->
        when (request.path) {
            "/start" -> request.head(302, "Location" to "/second?a=b%20c", "Content-Length" to 0)
            "/second?a=b%20c" -> request.head(307, "Location" to "/files/a%5B1%5D.bin", "Content-Length" to 0)
            "/files/a%5B1%5D.bin" -> request.file(data)
            else -> request.head(301, "Location" to request.path, "Content-Length" to 0)
        }
    }) { server ->
        val remote = download.probe(server.address("/start"))
        assertEquals(700_000L, remote.size)
        // The name comes from the address in the list, because the last one is often only a number.
        assertEquals("start", remote.fileName)
        download.download(server.address("/start"), folder, "a.bin", Operation())
        assertArrayEquals(data, contentOf("a.bin"))
        download.download(server.address("/files/a[1].bin"), folder, "b.bin", Operation())
        assertArrayEquals(data, contentOf("b.bin"))
        assertThrows(IOException::class.java) { download.probe(server.address("/endless")) }
    }

    @Test
    fun `tells why a server refuses a file`() {
        val status = AtomicInteger()
        server({ if (it.from == null) it.head(status.get(), "Content-Length" to 0) else it.head(status.get()) }) { server ->
            fun attempt(code: Int): Pair<Throwable, Int> {
                status.set(code)
                server.requests.clear()
                val error = assertThrows(Exception::class.java) { download.download(server.address("/a"), folder, "a.bin", Operation()) }
                return error to server.requests.size
            }
            for (code in listOf(404, 410)) attempt(code).let { (error, count) -> assertEquals("The file is no longer available on the server." to 1, error.message to count) }
            for (code in listOf(400, 403, 500)) attempt(code).let { (error, count) -> assertEquals(code to 1, (error as HttpStatusException).status to count) }
            for (code in listOf(429, 502, 503, 504)) attempt(code).let { (error, count) -> assertEquals(code to 5, (error as HttpStatusException).status to count) }
            assertEquals("An empty file is of no use for the next try.", emptyList<String>(), names())
        }
        assertThrows(UserException::class.java) { download.download("ftp://localhost/a", folder, "a.bin", Operation()) }
        assertThrows(UserException::class.java) { download.probe("no address") }
    }

    @Test
    fun `ends when the server sends nothing more`() {
        val end = CountDownLatch(1)
        server({ request ->
            request.head(200, "Content-Length" to data.size)
            request.output.write(data, 0, 1000)
            request.output.flush()
            end.await()
        }) { server ->
            val error = assertThrows(IOException::class.java) { FileDownload(null, 1, 100).download(server.address("/a"), folder, "a.bin", Operation()) }
            assertEquals("The server stopped sending data.", error.message)
            end.countDown()
        }
    }

    @Test
    fun `a cancelled download leaves nothing behind`() {
        val operation = Operation()
        server({ request ->
            request.head(200, "Content-Length" to 100_000_000, "ETag" to "\"1\"")
            repeat(500) {
                request.output.write(ByteArray(10_000))
                request.output.flush()
                Thread.sleep(10)
            }
        }) { server ->
            thread {
                while (operation.progress.value.done < 100_000) Thread.sleep(5)
                operation.cancel()
            }
            assertThrows(CancellationException::class.java) { FileDownload().download(server.address("/a"), folder, "a.bin", operation) }
        }
        assertEquals(emptyList<String>(), names())
    }

    @Test
    fun `replaces an existing file at the end and never a folder`() = server({ if (it.path == "/a") it.file(data) else it.head(403) }) { server ->
        temporary.root.resolve("A.bin").writeText("old")
        assertThrows(IOException::class.java) { download.download(server.address("/no"), folder, "a.bin", Operation()) }
        assertEquals("old", temporary.root.resolve("A.bin").readText())
        download.download(server.address("/a"), folder, "a.bin", Operation())
        assertArrayEquals(data, contentOf("a.bin"))
        assertEquals(1, names().size)
        temporary.newFolder("b.bin").resolve("content").writeText("keep")
        assertThrows(UserException::class.java) { download.download(server.address("/a"), folder, "b.bin", Operation()) }
        assertEquals("keep", temporary.root.resolve("b.bin/content").readText())
        // A name from a server never leaves the folder.
        assertEquals("..-c-bin", download.download(server.address("/a"), folder, "../c/bin", Operation()).name)
    }

    @Test
    fun `does not start when the app cannot replace the file`() = server({ it.file(data) }) { server ->
        val foreign = temporary.newFile("a.bin").apply { writeText("other app") }
        assertTrue(foreign.setReadOnly())
        assertThrows(UserException::class.java) { download.download(server.address("/a.bin"), folder, "a.bin", Operation()) }
        assertTrue(foreign.setWritable(true))
        assertEquals("other app", foreign.readText())
        assertEquals(listOf("a.bin"), names())
        assertEquals(0, server.requests.size)
    }

    @Test
    fun `leaves the partial file of an earlier installation alone`() = server({ it.file(data) }) { server ->
        val foreign = temporary.newFile("a.bin.part").apply { writeText("earlier") }
        assertTrue(foreign.setReadOnly())
        download.download(server.address("/a.bin"), folder, "a.bin", Operation())
        assertTrue(foreign.setWritable(true))
        assertEquals("earlier", foreign.readText())
        assertArrayEquals(data, contentOf("a.bin"))
        assertEquals(listOf("a.bin", "a.bin.part"), names())
    }

    @Test
    fun `reads the names that servers send`() {
        val names = mapOf(
            null to null, "inline" to null, "attachment; filename=a.zip" to "a.zip", "attachment;filename=\"a;b.zip\";size=5" to "a;b.zip", "attachment; FileName = \"a\\\\b.zip\"" to "a\\b.zip",
            "attachment; filename=\"\"" to null, "attachment; filename*=UTF-8''a%20%E3%82%B2.zip" to "a ゲ.zip", "attachment; filename*=ISO-8859-1''a%E4.zip; filename=b.zip" to "b.zip",
            "attachment; filename*=utf-8'en'c.zip; filename=\"d.zip\"" to "c.zip",
        )
        for ((header, name) in names) assertEquals(header, name, ContentDisposition.nameIn(header))
    }
}
