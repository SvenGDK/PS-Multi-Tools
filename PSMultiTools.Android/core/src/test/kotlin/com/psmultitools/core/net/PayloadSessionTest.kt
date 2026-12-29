package com.psmultitools.core.net

import com.psmultitools.core.io.MemorySource
import com.psmultitools.core.io.Operation
import com.psmultitools.core.io.UserException
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertThrows
import org.junit.Assert.assertTrue
import org.junit.Test
import java.util.concurrent.CancellationException
import java.util.concurrent.CopyOnWriteArrayList
import kotlin.random.Random

class PayloadSessionTest {
    private val operation = Operation()

    private fun errorOf(block: () -> Unit): String = assertThrows(UserException::class.java) { block() }.message.orEmpty()

    @Test
    fun `sends a payload and returns what it prints`() {
        val payload = Random(1).nextBytes(300_000)
        val received = CopyOnWriteArrayList<ByteArray>()
        for (resets in listOf(false, true)) {
            TestTcpServer { socket ->
                received += socket.getInputStream().readBytes()
                socket.getOutputStream().write("one\r\ntwo \u00e4\nend".toByteArray())
                socket.getOutputStream().flush()
                if (resets) {
                    Thread.sleep(200)
                    socket.setSoLinger(true, 0)
                }
            }.use { server ->
                val lines = CopyOnWriteArrayList<String>()
                assertEquals("one\ntwo \u00e4\nend", PayloadSession.run("127.0.0.1", server.port, "a.elf", MemorySource(payload), operation) { lines += it })
                assertEquals(listOf("one", "two \u00e4", "end"), lines.toList())
                assertArrayEquals(payload, received.last())
            }
        }
        assertEquals("a.elf is empty.", errorOf { PayloadSession.run("127.0.0.1", 1, "a.elf", MemorySource(ByteArray(0)), operation) {} })
        assertEquals("No connection to 127.0.0.1:1. Start the payload loader on the console first.", errorOf { PayloadSession.run("127.0.0.1", 1, "a.elf", MemorySource(payload), operation) {} })
    }

    @Test
    fun `ends when the job is cancelled`() {
        TestTcpServer { socket ->
            while (socket.getInputStream().read() >= 0) continue
            socket.getOutputStream().write("started\n".toByteArray())
            Thread.sleep(5000)
        }.use { server ->
            val job = Operation()
            val start = System.nanoTime()
            assertThrows(CancellationException::class.java) { PayloadSession.run("127.0.0.1", server.port, "a.elf", MemorySource(ByteArray(10)), job) { job.cancel() } }
            assertTrue(System.nanoTime() - start < 2_000_000_000)
        }
    }

    @Test
    fun `cuts text into lines`() {
        val splitter = LineSplitter(10)
        fun add(text: String) = text.toByteArray().let { splitter.add(it, it.size) }
        assertEquals(emptyList<String>(), add("abc"))
        assertTrue(splitter.hasRest)
        assertEquals(listOf("abcd", "", "e"), add("d\n\ne\r\nf"))
        assertEquals("f", splitter.takeRest())
        assertFalse(splitter.hasRest)
        // Text without line ends does not fill the memory.
        assertEquals(listOf("0123456789", "0123456789"), add("0123456789" + "0123456789" + "01"))
        assertEquals(listOf("01"), add("\n"))
        assertEquals("", splitter.takeRest())
    }
}
