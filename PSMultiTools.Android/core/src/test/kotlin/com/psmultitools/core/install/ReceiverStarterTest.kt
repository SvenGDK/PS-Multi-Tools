package com.psmultitools.core.install

import com.psmultitools.core.io.Operation
import com.psmultitools.core.io.UserException
import com.psmultitools.core.net.TestAnswer
import com.psmultitools.core.net.TestHttpServer
import com.psmultitools.core.net.TestTcpServer
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertThrows
import org.junit.Assert.assertTrue
import org.junit.Test
import java.util.concurrent.CancellationException
import java.util.concurrent.atomic.AtomicBoolean
import kotlin.concurrent.thread

class ReceiverStarterTest {
    private val program = ReceiverStarter::class.java.getResourceAsStream("ps5-receiver.elf")!!.use { it.readBytes() }

    /** The receiver answers as soon as [isRunning] is set. */
    private fun receiver(isRunning: AtomicBoolean) = TestHttpServer {
        if (isRunning.get()) TestAnswer(404, "{\"status\":\"fail\",\"error\":\"use POST /api/install\"}") else TestAnswer(503, "")
    }

    @Test
    fun `sends the program and waits for its answer`() {
        val isRunning = AtomicBoolean()
        TestTcpServer.receiver().use { loader ->
            receiver(isRunning).use { web ->
                thread {
                    loader.awaitReceived(1)
                    Thread.sleep(700)
                    isRunning.set(true)
                }
                assertTrue(ReceiverStarter.canStart("127.0.0.1", loader.port))
                val found = ReceiverStarter.start("127.0.0.1", Operation(), loader.port, web.port)
                assertEquals(InstallerKind.Receiver, found.kind)
                assertEquals(web.port, found.port)
                // The first connection was the check.
                assertArrayEquals(program, loader.received.single { it.isNotEmpty() })
            }
        }
    }

    @Test
    fun `can be cancelled while it waits`() {
        TestTcpServer.receiver().use { loader ->
            receiver(AtomicBoolean()).use { web ->
                val operation = Operation()
                thread {
                    loader.awaitReceived(1)
                    Thread.sleep(300)
                    operation.cancel()
                }
                assertThrows(CancellationException::class.java) { ReceiverStarter.start("127.0.0.1", operation, loader.port, web.port) }
            }
        }
    }

    @Test
    fun `needs a running loader`() {
        val port = TestTcpServer.receiver().use { it.port }
        assertFalse(ReceiverStarter.canStart("127.0.0.1", port))
        assertThrows(UserException::class.java) { ReceiverStarter.start("127.0.0.1", Operation(), port, port) }
    }
}
