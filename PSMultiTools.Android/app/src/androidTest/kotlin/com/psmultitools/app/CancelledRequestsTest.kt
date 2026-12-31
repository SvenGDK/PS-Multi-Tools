package com.psmultitools.app

import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import com.psmultitools.core.io.DiskFolder
import com.psmultitools.core.io.Operation
import com.psmultitools.core.io.quietly
import com.psmultitools.core.net.Web
import com.psmultitools.core.payloads.PayloadBuild
import com.psmultitools.core.payloads.PayloadRepository
import com.psmultitools.core.payloads.SelfDecrypterSource
import org.junit.Assert.assertThrows
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith
import java.net.InetAddress
import java.net.ServerSocket
import java.util.concurrent.CancellationException
import kotlin.concurrent.thread

/** Answers that stop in the middle without ending the connection. "Cancel" does not wait for such a server. */
@RunWith(AndroidJUnit4::class)
class CancelledRequestsTest {
    private fun cancelWhileItHangs(answer: String, request: (address: String, Operation) -> Unit) {
        ServerSocket(0, 5, InetAddress.getByName("127.0.0.1")).use { server ->
            thread(isDaemon = true) {
                quietly {
                    server.accept().use { client ->
                        client.getOutputStream().write(answer.toByteArray())
                        while (client.getInputStream().read() >= 0) {
                            // Waits for the end of the connection.
                        }
                    }
                }
            }
            val operation = Operation()
            thread {
                Thread.sleep(500)
                operation.cancel()
            }
            val start = System.nanoTime()
            assertThrows(CancellationException::class.java) { request("http://127.0.0.1:${server.localPort}/", operation) }
            assertTrue(answer, System.nanoTime() - start < 5_000_000_000)
        }
    }

    @Test
    fun filesEndAtOnce() {
        for (answer in listOf("", "HTTP/1.1 200 OK\r\nContent-Length: 100\r\n\r\nabc", "HTTP/1.1 200 OK\r\nTransfer-Encoding: chunked\r\n\r\n3\r\nabc\r\n")) {
            cancelWhileItHangs(answer) { address, operation -> Web.bytes(address + "a", operation) }
        }
    }

    @Test
    fun buildsOnGitHubEndAtOnce() {
        val folder = DiskFolder(InstrumentationRegistry.getInstrumentation().targetContext.cacheDir)
        cancelWhileItHangs("HTTP/1.1 200 OK\r\nContent-Length: 100\r\n\r\n{\"workflow") { address, operation ->
            PayloadBuild(PayloadRepository("me/payloads", "main", "secret"), address).run(SelfDecrypterSource(null, null, toUsb = false, withSystem = false), folder, "payload.zip", operation)
        }
    }
}
