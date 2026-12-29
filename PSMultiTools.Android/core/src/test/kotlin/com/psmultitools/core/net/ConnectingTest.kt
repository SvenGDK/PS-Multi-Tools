package com.psmultitools.core.net

import com.psmultitools.core.io.Operation
import org.junit.Assert.assertFalse
import org.junit.Assert.assertThrows
import org.junit.Assert.assertTrue
import org.junit.Test
import java.net.ServerSocket
import java.net.Socket
import java.util.concurrent.CancellationException

class ConnectingTest {
    @Test
    fun `cancelling closes the connection that is being opened`() {
        ServerSocket(0).use { server ->
            val operation = Operation()
            var attempt: Socket? = null
            assertThrows(CancellationException::class.java) {
                operation.connect("127.0.0.1", server.localPort) {
                    attempt = it
                    operation.cancel()
                }
            }
            assertTrue(attempt!!.isClosed)
        }
    }

    @Test
    fun `an open connection stays open until its job is cancelled`() {
        ServerSocket(0).use { server ->
            val operation = Operation()
            operation.connect("127.0.0.1", server.localPort).use { socket ->
                assertFalse(socket.isClosed)
                assertThrows(CancellationException::class.java) {
                    operation.guard(socket) {
                        operation.cancel()
                        it.getInputStream().read()
                    }
                }
                assertTrue(socket.isClosed)
            }
        }
    }
}
