package com.psmultitools.core.net

import com.psmultitools.core.io.quietly
import java.io.Closeable
import java.net.InetAddress
import java.net.ServerSocket
import java.net.Socket
import java.util.concurrent.CopyOnWriteArrayList
import java.util.concurrent.atomic.AtomicInteger
import kotlin.concurrent.thread

/** A server for tests that hands every connection to a function. The connection is closed when the function ends. */
class TestTcpServer(port: Int = 0, private val serve: (Socket) -> Unit) : Closeable {
    private val listener = ServerSocket(port, 50, InetAddress.getByName("127.0.0.1"))
    private val open = CopyOnWriteArrayList<Socket>()
    val port: Int get() = listener.localPort

    /** Number of connections so far. */
    val connections = AtomicInteger()

    /** Everything that [receive] has read, one entry per connection. */
    val received = CopyOnWriteArrayList<ByteArray>()

    init {
        thread(isDaemon = true) {
            while (!listener.isClosed) {
                val client = runCatching { listener.accept() }.getOrNull() ?: break
                connections.incrementAndGet()
                open += client
                thread(isDaemon = true) { quietly { client.use(serve) } }
            }
        }
    }

    /** Waits until [count] connections were read to their end. */
    fun awaitReceived(count: Int): List<ByteArray> {
        val end = System.nanoTime() + 5_000_000_000
        while (received.size < count && System.nanoTime() < end) Thread.sleep(5)
        return received.toList()
    }

    override fun close() {
        listener.close()
        open.forEach { quietly { it.close() } }
    }

    companion object {
        /** Takes everything that a client sends, as the payload servers of the consoles do. */
        fun receiver(port: Int = 0): TestTcpServer {
            lateinit var server: TestTcpServer
            server = TestTcpServer(port) { socket -> server.received += socket.getInputStream().readBytes() }
            return server
        }
    }
}
