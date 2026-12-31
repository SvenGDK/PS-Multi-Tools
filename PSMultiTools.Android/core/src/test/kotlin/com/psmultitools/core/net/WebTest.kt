package com.psmultitools.core.net

import com.psmultitools.core.io.Operation
import org.junit.Assert.assertThrows
import org.junit.Assert.assertTrue
import org.junit.Test
import java.util.concurrent.CancellationException
import kotlin.concurrent.thread

class WebTest {
    /** The test for answers that stop in the middle is a part of the app, because only the connections of Android end at once then. */
    @Test
    fun `cancelling ends a request without an answer`() {
        TestTcpServer { socket ->
            while (socket.getInputStream().read() >= 0) {
                // Waits for the end of the connection.
            }
        }.use { server ->
            val operation = Operation()
            val start = System.nanoTime()
            thread {
                Thread.sleep(300)
                operation.cancel()
            }
            assertThrows(CancellationException::class.java) { Web.bytes("http://127.0.0.1:${server.port}/a", operation) }
            assertTrue(System.nanoTime() - start < 5_000_000_000)
        }
    }
}
