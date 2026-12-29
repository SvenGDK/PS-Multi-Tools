package com.psmultitools.core.net

import com.psmultitools.core.downloads.FileDownload
import com.psmultitools.core.downloads.FileServer
import com.psmultitools.core.io.DiskFolder
import com.psmultitools.core.io.Operation
import com.psmultitools.core.io.sha256
import com.psmultitools.core.io.toHex
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertThrows
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import java.io.IOException

class UntrustedHostTest {
    @get:Rule
    val temporary = TemporaryFolder()

    private val data = ByteArray(300_000) { it.toByte() }

    private fun loads(url: String, host: UntrustedHost?): Boolean {
        val folder = DiskFolder(temporary.newFolder())
        try {
            FileDownload(host).download(url, folder, "a.bin", Operation())
        } catch (error: IOException) {
            assertTrue(error.toString(), UntrustedHost.isCertificateProblem(error))
            return false
        }
        assertArrayEquals(data, folder.file.resolve("a.bin").readBytes())
        return true
    }

    @Test
    fun `accepts one server after the question`() {
        val certificate = TestCertificate("localhost")
        FileServer(certificate.context()) { it.file(data) }.use { server ->
            val url = server.address("/a.bin")
            assertFalse(loads(url, null))
            val host = UntrustedHost.find(url)!!
            assertEquals("localhost", host.host)
            assertEquals(sha256(certificate.certificate.encoded).toHex(), host.fingerprint.replace(":", ""))
            assertTrue(Regex("[0-9A-F]{2}(:[0-9A-F]{2}){31}").matches(host.fingerprint))
            assertEquals("Nothing was sent before the user has agreed.", 0, server.requests.size)
            assertTrue(loads(url, host))
            assertEquals(300_000L, FileDownload(host).probe(url).size)
            // The agreement is only good for requests that use it.
            assertFalse(loads(url, null))
            assertThrows(IOException::class.java) { Web.text(url) }
        }
    }

    @Test
    fun `accepts a wrong name and an old certificate`() {
        for (certificate in listOf(TestCertificate("example.invalid"), TestCertificate("localhost", -20L..-10L))) {
            FileServer(certificate.context()) { it.file(data) }.use { server ->
                assertFalse(loads(server.address("/"), null))
                assertTrue(loads(server.address("/"), UntrustedHost.find(server.address("/"))))
            }
        }
    }

    @Test
    fun `refuses another key and another server`() {
        val keys = TestCertificate.newKeys()
        val host = FileServer(TestCertificate("localhost", keys = keys).context()) { it.file(data) }.use { UntrustedHost.find(it.address("/"))!! }
        FileServer(TestCertificate("localhost", keys = keys).context()) { it.file(data) }.use { server ->
            assertTrue("A new certificate with the same key is fine.", loads(server.address("/"), host))
            assertFalse(loads(server.address("/", "127.0.0.1"), host))
        }
        FileServer(TestCertificate("localhost").context()) { it.file(data) }.use { server ->
            assertFalse(loads(server.address("/"), host))
            assertEquals(0, server.requests.size)
        }
    }

    @Test
    fun `checks every server of a redirection`() {
        val certificate = TestCertificate("localhost")
        FileServer(certificate.context()) { it.file(data) }.use { second ->
            FileServer(certificate.context()) { it.head(302, "Location" to second.address("/a", "127.0.0.1"), "Content-Length" to 0) }.use { first ->
                val host = UntrustedHost.find(first.address("/"))!!
                assertEquals("localhost", host.host)
                assertFalse(loads(first.address("/"), host))
                assertEquals(0, second.requests.size)
            }
            // The problem is behind a redirection from a server without encryption.
            FileServer { it.head(302, "Location" to second.address("/a", "127.0.0.1"), "Content-Length" to 0) }.use { first ->
                val host = UntrustedHost.find(first.address("/"))!!
                assertEquals("127.0.0.1", host.host)
                assertTrue(loads(first.address("/"), host))
            }
        }
    }

    @Test
    fun `finds no problem on other servers`() {
        FileServer { it.file(data) }.use { server ->
            assertNull(UntrustedHost.find(server.address("/")))
            // This server does not speak the encrypted form at all.
            val address = server.address("/").replace("http:", "https:")
            val error = assertThrows(IOException::class.java) { UntrustedHost.find(address) }
            assertFalse(UntrustedHost.isCertificateProblem(error))
        }
        assertNotNull(TestCertificate("localhost").context())
    }
}
