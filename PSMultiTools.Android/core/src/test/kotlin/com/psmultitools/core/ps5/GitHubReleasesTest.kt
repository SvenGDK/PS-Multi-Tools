package com.psmultitools.core.ps5

import com.psmultitools.core.downloads.DownloadResolver
import com.psmultitools.core.io.DiskFolder
import com.psmultitools.core.io.Operation
import com.psmultitools.core.io.UserException
import com.psmultitools.core.io.readAll
import com.psmultitools.core.net.TestAnswer
import com.psmultitools.core.net.TestHttpServer
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertThrows
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import java.security.MessageDigest

@OptIn(ExperimentalStdlibApi::class)
class GitHubReleasesTest {
    @get:Rule
    val temporary = TemporaryFolder()

    @Test
    fun `keeps the newest payload of a release page`() {
        val payload = ByteArray(50_000) { (it * 7).toByte() }
        var checksum = MessageDigest.getInstance("SHA-256").digest(payload).toHexString()
        val pages = ArrayList<String>()
        TestHttpServer { request -> if (request.path == "/tool-1.4.elf") TestHttpServer.file(request, payload) else TestAnswer(404, "") }.use { server ->
            fun releases() = GitHubReleases(DownloadResolver { address, _ ->
                pages += address
                val assets = """[{"name":"notes.txt","browser_download_url":"http://127.0.0.1:1/"},{"name":"tool-1.4.elf","browser_download_url":"http://127.0.0.1:${server.port}/tool-1.4.elf","digest":"sha256:$checksum"}]"""
                """[{"tag_name":"v1.4","prerelease":false,"published_at":"2026-01-02T03:04:05Z","assets":$assets}]"""
            })

            val store = PayloadStore(DiskFolder(temporary.newFolder("store")), releases())
            val file = store.get("owner/tool", "tool-*.elf", Operation())
            assertArrayEquals(payload, file.open().use { it.readAll() })
            assertTrue(pages.single().startsWith("https://api.github.com/repos/owner/tool/releases"))
            assertEquals(1, server.requests.count { it.path == "/tool-1.4.elf" && it.method == "GET" })
            assertEquals("1.4", releases().find("owner/tool", "tool-*.elf", Operation())?.version)
            assertEquals(null, releases().find("owner/tool", "other-*.elf", Operation()))

            // A download that does not fit to the checksum of the page is refused.
            checksum = "0".repeat(64)
            val other = PayloadStore(DiskFolder(temporary.newFolder("other")), releases())
            assertThrows(UserException::class.java) { other.get("owner/tool", "tool-*.elf", Operation()) }
        }
    }
}
