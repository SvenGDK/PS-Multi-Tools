package com.psmultitools.core.install

import com.psmultitools.core.io.JsonText
import com.psmultitools.core.io.MemorySource
import com.psmultitools.core.io.Operation
import com.psmultitools.core.io.UserException
import com.psmultitools.core.io.list
import com.psmultitools.core.io.quietly
import com.psmultitools.core.net.TestAnswer
import com.psmultitools.core.net.TestHttpServer
import kotlinx.serialization.json.jsonPrimitive
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertThrows
import org.junit.Assert.assertTrue
import org.junit.Test
import java.net.HttpURLConnection
import java.net.ServerSocket
import java.net.URI
import java.util.concurrent.CancellationException
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.CopyOnWriteArrayList
import java.util.concurrent.CountDownLatch
import java.util.concurrent.TimeUnit
import kotlin.concurrent.thread

class PackageQueueTest {
    private val id = "UP0000-CUSA00001_00-GAME000000000000"

    private fun content(title: String, size: Int = 2_000_000, order: Int = 0, contentId: String = id, open: Boolean = true) = SendPackage(
        title, "$title.pkg", title, size.toLong(), contentId, order = order, address = if (open) null else "http://example.invalid/$title.pkg", open = if (open) ({ MemorySource(data(title, size)) }) else null,
    )

    private fun data(title: String, size: Int) = ByteArray(size) { (it * 7 + title.hashCode()).toByte() }

    /** A PS4 with the Remote Package Installer that really loads the packages. */
    private class Ps4(private val stopAfter: Int = Int.MAX_VALUE) : AutoCloseable {
        val loaded = ConcurrentHashMap<Int, ByteArray>()
        val order = CopyOnWriteArrayList<String>()
        val calls = CopyOnWriteArrayList<String>()
        private var tasks = 0

        val server = TestHttpServer { r ->
            calls += r.path
            when (r.path) {
                "/api/install" -> {
                    val url = JsonText.objectOf(r.text)!!.list("packages").single().jsonPrimitive.content
                    val id = ++tasks
                    order += url
                    thread(isDaemon = true) { quietly { load(id, url) } }
                    TestAnswer(200, "{ \"status\": \"success\", \"task_id\": $id, \"title\": \"x\" }")
                }
                "/api/get_task_progress" -> TestAnswer(200, "{ \"status\": \"success\", \"bits\": 0x0, \"error\": 0, \"length_total\": 0x1E8480, \"transferred_total\": 0x${(loaded[tasks]?.size ?: 0).toString(16)}, \"rest_sec_total\": 1 }")
                else -> TestAnswer(200, "{ \"status\": \"success\" }")
            }
        }

        private fun load(id: Int, url: String) {
            var data = ByteArray(0)
            val size = (URI(url).toURL().openConnection() as HttpURLConnection).run {
                requestMethod = "HEAD"
                contentLength
            }
            while (data.size < minOf(size, stopAfter)) {
                val connection = URI(url).toURL().openConnection()
                connection.setRequestProperty("Range", "bytes=${data.size}-${minOf(size, data.size + 700_000) - 1}")
                data += connection.getInputStream().readBytes()
                loaded[id] = data
            }
        }

        override fun close() = server.close()
    }

    @Test
    fun `sends the game before its update and add-on`() {
        Ps4().use { console ->
            val queue = PackageQueue()
            queue.add(listOf(content("Add-on", order = 2), content("Other", contentId = "UP0000-CUSA00002_00-GAME000000000000"), content("Game"), content("Update", order = 1)))
            assertEquals(listOf("Game", "Update", "Add-on", "Other"), queue.items.value.map { it.content.title })
            assertTrue(queue.add(listOf(content("Game"))).isEmpty())
            val operation = Operation()
            thread(isDaemon = true) {
                // The queue is done, only the server waits for late requests.
                while (queue.items.value.any { it.progress.value.state != SendState.Done }) Thread.sleep(50)
                operation.cancel()
            }
            val handled = queue.run("127.0.0.1", FoundInstaller(InstallerKind.RemoteInstaller, console.server.port), "127.0.0.1", 0, operation)
            assertEquals(queue.items.value.toSet(), handled)
            assertEquals(4, console.order.size)
            assertArrayEquals(data("Game", 2_000_000), console.loaded[1])
            assertArrayEquals(data("Other", 2_000_000), console.loaded[4])
            assertTrue(queue.items.value.all { it.progress.value.fraction == 1.0 })
            queue.clearFinished()
            assertTrue(queue.items.value.isEmpty())
        }
    }

    @Test
    fun `cancels a package on the console and goes on`() {
        Ps4(stopAfter = 700_000).use { console ->
            val queue = PackageQueue()
            val (first, second) = queue.add(listOf(content("One"), content("Two", contentId = "UP0000-CUSA00002_00-GAME000000000000")))
            val operation = Operation()
            thread(isDaemon = true) {
                while (first.progress.value.loaded == 0L) Thread.sleep(20)
                queue.pause(first, Operation())
                assertEquals(SendState.Paused, first.progress.value.state)
                queue.resume(first, Operation())
                assertEquals(SendState.Loading, first.progress.value.state)
                queue.remove(first)
                while (second.progress.value.loaded == 0L) Thread.sleep(20)
                operation.cancel()
            }
            assertThrows(CancellationException::class.java) { queue.run("127.0.0.1", FoundInstaller(InstallerKind.RemoteInstaller, console.server.port), "127.0.0.1", 0, operation) }
            assertEquals(SendState.Cancelled, first.progress.value.state)
            assertEquals(SendState.Cancelled, second.progress.value.state)
            assertEquals(listOf("/api/pause_task", "/api/resume_task"), console.calls.filter { "pause" in it || "resume" in it })
            assertEquals(2, console.calls.count { it == "/api/unregister_task" })
            queue.retry(first)
            assertEquals(listOf(first, second), queue.items.value)
            assertEquals(SendState.Waiting, first.progress.value.state)
        }
    }

    @Test
    fun `cancels a package before the installer has answered`() {
        val hasAsked = CountDownLatch(1)
        val isOver = CountDownLatch(1)
        TestHttpServer { request ->
            if ("One" in request.text) {
                hasAsked.countDown()
                isOver.await(20, TimeUnit.SECONDS)
            }
            TestAnswer(200, "SUCCESS: ok")
        }.use { server ->
            val queue = PackageQueue()
            val (first, second) = queue.add(listOf(content("One", open = false), content("Two", order = 1, open = false)))
            thread(isDaemon = true) {
                hasAsked.await()
                queue.remove(first)
            }
            val start = System.nanoTime()
            queue.run("127.0.0.1", FoundInstaller(InstallerKind.EtaHen2, server.port), "127.0.0.1", 0, Operation())
            val seconds = (System.nanoTime() - start) / 1e9
            isOver.countDown()
            assertEquals(SendState.Cancelled, first.progress.value.state)
            assertEquals(SendState.Done, second.progress.value.state)
            assertTrue("$seconds s", seconds < 10)
        }
    }

    @Test
    fun `stops when the installer is not running`() {
        val closed = ServerSocket(0).use { it.localPort }
        val queue = PackageQueue()
        val (first, second) = queue.add(listOf(content("One"), content("Two", order = 1)))
        assertThrows(UserException::class.java) { queue.run("127.0.0.1", FoundInstaller(InstallerKind.EtaHen2, closed), "127.0.0.1", 0, Operation()) }
        assertEquals(SendState.Failed, first.progress.value.state)
        assertTrue(first.progress.value.message.isNotEmpty())
        assertEquals(SendState.Waiting, second.progress.value.state)
    }

    @Test
    fun `a refused package does not stop the others`() {
        TestHttpServer { TestAnswer(200, if ("Bad" in it.text) "ERROR" else "SUCCESS: ok") }.use { server ->
            val queue = PackageQueue()
            val (bad, good) = queue.add(listOf(content("Bad", open = false), content("Good", order = 1, open = false)))
            queue.run("127.0.0.1", FoundInstaller(InstallerKind.EtaHen2, server.port), "127.0.0.1", 0, Operation())
            assertEquals(SendState.Failed, bad.progress.value.state)
            assertEquals(SendState.Done, good.progress.value.state)
            assertTrue("example.invalid/Good.pkg" in server.requests.last().text)
        }
    }

    /** The web server waits a moment at the end. What the user adds or tries again in this time has its turn, too. */
    @Test
    fun `sends packages that arrive while the server waits`() {
        val asked = CopyOnWriteArrayList<String>()
        TestHttpServer { request ->
            val address = request.text.substringAfter("name=\"url\"\r\n\r\n").substringBefore("\r\n")
            asked += address
            // The first package only works with the second try.
            if (asked.size == 1) return@TestHttpServer TestAnswer(200, "ERROR")
            thread(isDaemon = true) { quietly { URI(address).toURL().openStream().use { while (it.read(ByteArray(1 shl 16)) >= 0) continue } } }
            TestAnswer(200, "SUCCESS: ok")
        }.use { server ->
            val queue = PackageQueue()
            val (first, second) = queue.add(listOf(content("One"), content("Two", order = 1)))
            val operation = Operation()
            fun waitFor(item: SendItem) {
                while (item.progress.value.state != SendState.Done || !operation.progress.value.status.startsWith("The console has loaded everything.")) Thread.sleep(20)
            }
            thread(isDaemon = true) {
                waitFor(second)
                assertEquals(SendState.Failed, first.progress.value.state)
                queue.retry(first)
                waitFor(first)
                waitFor(queue.add(listOf(content("Three", order = 2))).single())
                // The console has everything, so "Stop" only ends the wait. It also ends the turn of packages that come later.
                operation.cancel()
                queue.add(listOf(content("Four", order = 3)))
            }
            val handled = queue.run("127.0.0.1", FoundInstaller(InstallerKind.EtaHen2, server.port), "127.0.0.1", 0, operation)
            while (queue.items.value.size < 4) Thread.sleep(20)
            assertEquals(List(3) { SendState.Done } + SendState.Waiting, queue.items.value.map { it.progress.value.state })
            assertEquals(queue.items.value.take(3).toSet(), handled)
            assertEquals(4, asked.size)
        }
    }

    @Test
    fun `the user can change the order`() {
        val queue = PackageQueue()
        val (a, b, c) = queue.add(listOf("a", "b", "c").mapIndexed { i, name -> content(name, order = i) })
        queue.move(c, down = false)
        assertEquals(listOf(a, c, b), queue.items.value)
        queue.move(a, down = false)
        queue.move(a, down = true)
        assertEquals(listOf(c, a, b), queue.items.value)
        queue.remove(a)
        assertEquals(listOf(c, b), queue.items.value)
    }
}
