package com.psmultitools.core.payloads

import com.psmultitools.core.OutcomeState
import com.psmultitools.core.io.DiskFolder
import com.psmultitools.core.io.Operation
import com.psmultitools.core.io.UserException
import com.psmultitools.core.io.readAll
import com.psmultitools.core.net.ConsoleFtp
import com.psmultitools.core.net.TestAnswer
import com.psmultitools.core.net.TestFtpServer
import com.psmultitools.core.net.TestHttpServer
import com.psmultitools.core.net.TestRequest
import com.psmultitools.core.imaging.DdsImage
import kotlinx.coroutines.CancellationException
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertThrows
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import java.util.Base64
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.atomic.AtomicInteger
import kotlin.concurrent.thread

class PayloadBuildTest {
    @get:Rule val temporary = TemporaryFolder()

    private val decrypter = """
        #define PC_IP   "192.168.1.5"
        #define PC_PORT 9023
        int main() {
            SOCK_LOG(sock, "[+] got auth manager: %lu\n", authmgr_handle);
            dump_queue_add_dir(sock, "/", 0);
            dump(sock, authmgr_handle, &offsets, "/data/dump");
        }
    """.trimIndent()

    /** Plays the parts of GitHub that a build needs. */
    private inner class GitHub(private val conclusion: String = "success", private val files: MutableMap<String, String>) : AutoCloseable {
        val zip = ByteArray(70_000) { (it * 7).toByte() }
        val states = AtomicInteger()

        /** Questions for the build that fail before the next one gets its answer. */
        val disturbances = AtomicInteger()
        val started = AtomicInteger()
        val storage = TestHttpServer { TestAnswer(200, zip, "application/zip") }
        val api = TestHttpServer(answer = ::answer)
        val address = "http://127.0.0.1:${api.port}/"

        fun file(path: String): String? = files[path]

        private fun answer(request: TestRequest): TestAnswer {
            if (request.headers["authorization"] != "Bearer secret") return TestAnswer(401, """{"message":"Bad credentials"}""")
            val path = request.path.removePrefix("/repos/me/payloads/")
            val file = path.substringBefore('?').removePrefix("contents/")
            return when {
                request.method == "PUT" -> {
                    val body = Json.parseToJsonElement(request.text).jsonObject
                    if (body.getValue("sha").jsonPrimitive.content != "sha-$file") return TestAnswer(409, "{}")
                    files[file] = String(Base64.getDecoder().decode(body.getValue("content").jsonPrimitive.content))
                    TestAnswer(200, "{}")
                }
                path.startsWith("contents/") -> files[file]?.let { TestAnswer(200, """{"sha":"sha-$file","content":"${Base64.getMimeEncoder().encodeToString(it.toByteArray()).replace("\r\n", "\\n")}"}""") }
                    ?: TestAnswer(404, """{"message":"Not Found"}""")
                path.endsWith("/dispatches") -> TestAnswer(204, "").also { started.incrementAndGet() }
                "status=in_progress" in path -> TestAnswer(200, """{"workflow_runs":[]}""")
                started.get() > 0 && "/runs" in path && "/artifacts" !in path && disturbances.getAndDecrement() > 0 -> TestAnswer(502, "<html>Bad gateway</html>")
                "event=workflow_dispatch" in path -> {
                    val new = if (started.get() > 0) """{"id":78,"html_url":"https://github.com/me/payloads/actions/runs/78"},{"id":77,"html_url":"https://github.com/me/payloads/actions/runs/77"},""" else ""
                    TestAnswer(200, """{"workflow_runs":[$new{"id":5}]}""")
                }
                path == "actions/runs/77" -> TestAnswer(200, if (states.incrementAndGet() < 3) """{"status":"in_progress"}""" else """{"status":"completed","conclusion":"$conclusion"}""")
                path == "actions/runs/77/artifacts" -> TestAnswer(200, """{"artifacts":[{"id":4000000001}]}""")
                path == "actions/artifacts/4000000001/zip" -> TestAnswer(302, ByteArray(0), headers = mapOf("Location" to "http://127.0.0.1:${storage.port}/file.zip?sig=1"))
                else -> TestAnswer(404, "{}")
            }
        }

        override fun close() {
            api.close()
            storage.close()
        }
    }

    private fun gitHub(conclusion: String = "success", vararg files: Pair<String, String>) = GitHub(conclusion, ConcurrentHashMap(files.toMap()))

    private fun build(server: GitHub, payload: PayloadSource, token: String = "secret", limit: Long = 60_000, operation: Operation = Operation()) =
        PayloadBuild(PayloadRepository("me/payloads", "main", token), server.address, 10, limit).run(payload, DiskFolder(temporary.root), "payload.zip", operation)

    private fun errorOf(block: () -> Unit): String = assertThrows(UserException::class.java) { block() }.message.orEmpty()

    @Test
    fun `builds a payload with new settings`() = gitHub("success", "PS5-SELF-Decrypter/source/main.c" to decrypter, "slot.txt" to "free").use { server ->
        val log = ArrayList<String>()
        val file = build(server, SelfDecrypterSource("10.0.0.9", 9100, toUsb = true, withSystem = false), operation = Operation(log::add))
        assertArrayEquals(server.zip, file.open().use { it.readAll() })
        assertEquals(listOf("PS5-SELF-Decrypter/source/main.c was changed.", "Build 77 has started. https://github.com/me/payloads/actions/runs/77"), log)
        val source = server.file("PS5-SELF-Decrypter/source/main.c").orEmpty()
        assertTrue(source.contains("#define PC_IP   \"10.0.0.9\"\n#define PC_PORT 9100\n"))
        assertTrue(source.contains("\"/mnt/usb0/PS5\""))
        assertFalse(source.contains("dump_queue_add_dir"))
        assertEquals("free", server.file("slot.txt"))
        // The other server gets no access token.
        assertNull(server.storage.requests.single().headers["authorization"])
    }

    @Test
    fun `leaves a source with the same settings alone`() = gitHub("success", "PS5-SELF-Decrypter/source/main.c" to SelfDecrypterSource(null, null, toUsb = false, withSystem = true).apply(decrypter)).use { server ->
        val log = ArrayList<String>()
        build(server, SelfDecrypterSource("192.168.1.5", 9023, toUsb = false, withSystem = true), operation = Operation(log::add))
        assertEquals("The source already has these settings.", log.first())
        assertTrue(server.api.requests.none { it.method == "PUT" })
    }

    @Test
    fun `explains why there is no payload`() {
        gitHub("failure", "PS5-SELF-Decrypter/source/main.c" to decrypter, "slot.txt" to "free").use { server ->
            val payload = SelfDecrypterSource(null, null, toUsb = false, withSystem = false)
            val error = assertThrows(PayloadBuildException::class.java) { build(server, payload) }
            assertEquals("The build on GitHub ended with \"failure\". Its log shows the reason.", error.message)
            assertEquals("https://github.com/me/payloads/actions/runs/77", error.logAddress)
            assertEquals("free", server.file("slot.txt"))
            assertEquals("GitHub refused the access token. It is wrong or has expired.", errorOf { build(server, payload, "wrong") })
            assertEquals("The file app_title/main.c does not exist in me/payloads, branch main.", errorOf { build(server, AppTitleSource(60, TitlePlace.Top)) })
            assertTrue(temporary.root.list().orEmpty().isEmpty())
        }
        gitHub("success", "PS5-SELF-Decrypter/source/main.c" to "int main() {}").use { server ->
            assertEquals(
                "The source in the repository does not have the setting \"PC_IP\". It is not the version that this page knows.",
                errorOf { build(server, SelfDecrypterSource("10.0.0.9", null, toUsb = false, withSystem = false)) },
            )
        }
    }

    @Test
    fun `waits for the end of a disturbance`() {
        val payload = SelfDecrypterSource(null, null, toUsb = false, withSystem = false)
        gitHub("success", "PS5-SELF-Decrypter/source/main.c" to decrypter).use { server ->
            server.disturbances.set(9)
            assertArrayEquals(server.zip, build(server, payload).open().use { it.readAll() })
        }
        gitHub("success", "PS5-SELF-Decrypter/source/main.c" to decrypter).use { server ->
            server.disturbances.set(10)
            assertEquals("The request to GitHub failed. GitHub answered with error 502.", errorOf { build(server, payload) })
        }
    }

    @Test
    fun `gives up after the limit`() = gitHub("success", "PS5-SELF-Decrypter/source/main.c" to decrypter).use { server ->
        val payload = SelfDecrypterSource(null, null, toUsb = false, withSystem = false)
        assertEquals("The build is still not finished after 0 minutes.", assertThrows(PayloadBuildException::class.java) { build(server, payload, limit = 0) }.message)
    }

    @Test
    fun `frees the slot after a cancellation`() = gitHub("success", "PS5-SELF-Decrypter/source/main.c" to decrypter, "slot.txt" to "free").use { server ->
        val payload = SelfDecrypterSource(null, null, toUsb = false, withSystem = false)
        val operation = Operation()
        server.states.set(-1_000_000)
        val canceller = thread {
            while (server.states.get() < -999_990) Thread.sleep(5)
            assertEquals("reserved", server.file("slot.txt"))
            operation.cancel()
        }
        assertThrows(CancellationException::class.java) { build(server, payload, operation = operation) }
        canceller.join()
        assertEquals("free", server.file("slot.txt"))
    }

    @Test
    fun `changes the sources like the desktop version`() {
        val system = SelfDecrypterSource(null, null, toUsb = false, withSystem = true).apply(decrypter.replace("\n", "\r\n"))
        assertEquals(6, Regex("dump_queue_add_dir").findAll(system).count())
        assertTrue(system.contains("authmgr_handle);\r\n    dump_queue_add_dir(sock, \"/\", 0);\r\n"))
        assertEquals(system, SelfDecrypterSource(null, null, toUsb = false, withSystem = true).apply(system))

        val titles = "float scale = stbtt_ScaleForPixelHeight(&fi, 40);\nint x = (w - total_w)/2, y = ascent + 10;\ndraw_text(img,w,h,e->d_name);"
        assertEquals("float scale = stbtt_ScaleForPixelHeight(&fi, 72);\nint x = (w - total_w)/2, y = 10;\ndraw_text(img,w,h,e->d_name);", AppTitleSource(72, TitlePlace.Top).apply(titles))
        val left = AppTitleSource(40, TitlePlace.Left).apply(titles)
        assertTrue(left.endsWith("draw_text_left(img,w,h,e->d_name);"))
        assertTrue(AppTitleSource(40, TitlePlace.Right).apply(left).endsWith("draw_text_right(img,w,h,e->d_name);"))
        assertEquals(titles, AppTitleSource(40, TitlePlace.Bottom).apply(left))
    }

    @Test
    fun `reads names of repositories`() {
        for (text in listOf("me/payloads", " https://github.com/me/payloads ", "https://www.github.com/me/payloads.git", "github".let { "http://$it.com/me/payloads/" })) assertEquals("me/payloads", PayloadRepository.parseName(text))
        for (text in listOf("", "me", "me/", "/payloads", "me/pay loads", "https://example.com/me/payloads", "me/a/b", "-me/a")) assertNull(text, PayloadRepository.parseName(text))
        assertEquals("me/payloads (main)", PayloadRepository("me/payloads", "main", "secret").toString())
    }

    @Test
    fun `restores the icons of apps`() = TestFtpServer().use { server ->
        val dds = resource("bc7.dds")
        val png = DdsImage.decode(dds).toPng()
        server.put("/user/appmeta/PPSA00001/icon0.dds", dds)
        server.put("/user/appmeta/PPSA00001/icon0.png", byteArrayOf(1, 2, 3))
        server.put("/user/appmeta/PPSA00002/icon0.dds", dds)
        server.put("/user/appmeta/PPSA00002/icon0.png", png)
        server.put("/user/appmeta/PPSA00003/icon0.dds", ByteArray(20))
        ConsoleFtp.connect(server.address, Operation()).use { console ->
            val log = ArrayList<String>()
            val icons = OriginalIcons.find(console, Operation())
            assertEquals(3, icons.size)
            val result = OriginalIcons.restore(console, icons, Operation(log::add))
            assertEquals("1 icon was restored. Restart the PS5 to see it. 1 icon could not be restored. See the log.", result.message)
            assertEquals(OutcomeState.Warning, result.state)
            assertEquals(listOf("PPSA00001: restored", "PPSA00002: already restored"), log.take(2))
            assertArrayEquals(png, server.data("/user/appmeta/PPSA00001/icon0.png"))
            assertEquals("All icons are already the originals.", OriginalIcons.restore(console, icons.take(2), Operation()).message)
        }
    }

    private fun resource(name: String): ByteArray = (javaClass.getResourceAsStream("/media/$name") ?: error(name)).use { it.readBytes() }
}
