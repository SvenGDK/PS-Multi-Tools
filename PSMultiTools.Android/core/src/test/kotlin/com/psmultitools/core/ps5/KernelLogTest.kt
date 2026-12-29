package com.psmultitools.core.ps5

import com.psmultitools.core.io.Operation
import com.psmultitools.core.io.UserException
import com.psmultitools.core.net.TestTcpServer
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertThrows
import org.junit.Assert.assertTrue
import org.junit.Test
import java.io.ByteArrayOutputStream
import java.time.LocalDateTime
import java.util.concurrent.CancellationException
import java.util.concurrent.CopyOnWriteArrayList
import java.util.concurrent.CountDownLatch
import java.util.concurrent.TimeUnit
import kotlin.concurrent.thread

class KernelLogTest {
    private val values = Ps5Samples.values
    private val operation = Operation()

    private fun errorOf(block: () -> Unit): String = assertThrows(UserException::class.java) { block() }.message.orEmpty()

    private fun waitUntil(condition: () -> Boolean) {
        val end = System.nanoTime() + 5_000_000_000
        while (!condition() && System.nanoTime() < end) Thread.sleep(5)
        assertTrue("Nothing happened in time.", condition())
    }

    @Test
    fun `removes the priority like the desktop program`() {
        assertEquals(values["log.out"], values.lines("log.in").joinToString("\n") { KernelLogReader.withoutPriority(it) })
    }

    @Test
    fun `receives complete lines`() {
        val text = "<118>first\r\n<6>gr\u00f6\u00dfe\u0000\n\nend"
        TestTcpServer { socket ->
            // One byte per packet would be possible as well, so letters and line ends are cut in two.
            for (byte in text.toByteArray()) socket.getOutputStream().write(byteArrayOf(byte))
        }.use { server ->
            val lines = CopyOnWriteArrayList<String>()
            var connected = 0
            KernelLogReader.read(" 127.0.0.1 ", server.port, operation, { connected++ }) { lines += it }
            assertEquals(1, connected)
            assertEquals(listOf("<118>first", "<6>gr\u00f6\u00dfe", "", "end"), lines.toList())
        }
    }

    @Test
    fun `shows an unfinished line after a moment`() {
        val isShown = CountDownLatch(1)
        TestTcpServer { socket ->
            socket.getOutputStream().write("prompt> ".toByteArray())
            isShown.await(5, TimeUnit.SECONDS)
            socket.getOutputStream().write("more\n".toByteArray())
        }.use { server ->
            val lines = CopyOnWriteArrayList<String>()
            KernelLogReader.read("127.0.0.1", server.port, operation) {
                lines += it
                isShown.countDown()
            }
            assertEquals(listOf("prompt> ", "more"), lines.toList())
        }
    }

    @Test
    fun `ends when the job is cancelled`() {
        TestTcpServer { socket ->
            socket.getOutputStream().write("one\n".toByteArray())
            socket.getInputStream().read()
        }.use { server ->
            val log = KernelLog()
            val job = Operation()
            var error: Throwable? = null
            val worker = thread { error = runCatching { log.run("127.0.0.1", server.port, job) }.exceptionOrNull() }
            waitUntil { log.view.value.size == 1 }
            assertEquals(LogConnection.Connected, log.connection.value)
            assertEquals("Connected to 127.0.0.1:${server.port}", log.stateText.value)
            job.cancel()
            worker.join(2000)
            assertTrue(error is CancellationException)
            assertEquals("Disconnected", log.stateText.value)
            assertEquals(LogConnection.None, log.connection.value)
        }
        val log = KernelLog()
        assertEquals("Not connected", log.stateText.value)
        assertEquals("No connection to 127.0.0.1:1. Turn on the kernel log in etaHEN (port 9081) or send the klogsrv payload (port 3232).", errorOf { log.run("127.0.0.1", 1, operation) })
        TestTcpServer { it.getOutputStream().write("a\nb".toByteArray()) }.use { server -> log.run("127.0.0.1", server.port, operation) }
        assertEquals("The console closed the connection", log.stateText.value)
        assertEquals(listOf("a", "b"), log.view.value.toList())
    }

    @Test
    fun `filters lines by words`() {
        val log = KernelLog()
        log.add(listOf("<118>[Amm] one", "<6>[KERNEL] two", "three"))
        assertEquals(listOf("[Amm] one", "[KERNEL] two", "three"), log.view.value.toList())
        assertEquals("3 lines", log.view.value.countText)
        val before = log.view.value
        log.filter = LogFilter(showOnly = "[amm], TWO ,")
        assertEquals(listOf("[Amm] one", "[KERNEL] two"), log.view.value.toList())
        assertEquals("2 of 3 lines", log.view.value.countText)
        log.add(listOf("four", "[Amm] five"))
        assertEquals(3, log.view.value.size)
        log.filter = LogFilter(hide = "o\u3001thr", hidesPriority = false)
        assertEquals(listOf("[Amm] five"), log.view.value.toList())
        assertEquals("a", LogFilter(showOnly = "a", hide = "118").shown("<118>a"))
        assertNull(LogFilter(showOnly = "118").shown("<118>a"))
        assertEquals("<118>a", LogFilter(showOnly = "118", hidesPriority = false).shown("<118>a"))
        log.filter = LogFilter(hidesPriority = false)
        assertEquals("<118>[Amm] one", log.view.value.first())
        // An earlier view does not change.
        assertEquals(listOf("[Amm] one", "[KERNEL] two", "three"), before.toList())
        log.clear()
        assertEquals(0, log.view.value.size)
        assertEquals("0 lines", log.view.value.countText)
        assertEquals("There are no lines to save.", errorOf { log.view.value.requireLines() })
    }

    @Test
    fun `drops the oldest lines and keeps the numbers`() {
        val log = KernelLog(maxLines = 1000)
        repeat(10) { block -> log.add(List(100) { "line ${block * 100 + it}" }) }
        assertEquals(1000, log.view.value.size)
        val number = log.view.value.first + 900
        assertEquals("line 900", log.view.value[(number - log.view.value.first).toInt()])
        log.add(List(50) { "line ${1000 + it}" })
        val view = log.view.value
        assertEquals(500, view.size)
        assertEquals("line 1049", view.last())
        assertEquals("line 900", view[(number - view.first).toInt()])
        log.filter = LogFilter(showOnly = "5")
        repeat(20) { block -> log.add(List(100) { "line ${2000 + block * 100 + it}" }) }
        val filtered = log.view.value
        assertTrue(filtered.isNotEmpty() && filtered.all { '5' in it } && filtered.total in 500..1000)
        // One very large block does not break the limit.
        log.add(List(5000) { "5" })
        assertEquals(500, log.view.value.total)
    }

    @Test
    fun `saves and copies the visible lines`() {
        val log = KernelLog()
        log.add(listOf("<1>first", "second \u00e4", "third"))
        val output = ByteArrayOutputStream()
        log.save(output)
        assertEquals("first\nsecond \u00e4\nthird\n", output.toString("UTF-8"))
        assertEquals("first\nsecond \u00e4\nthird\n", log.text())
        assertEquals("second \u00e4\nthird\n", log.text(17))
        assertEquals("", log.text(3))
        assertEquals("PS5 log 2026-02-03 04-05.txt", KernelLog.fileName(LocalDateTime.of(2026, 2, 3, 4, 5, 6)))
        assertEquals(46, KernelLog.knownWords.size)
    }

    @Test
    fun `colors words`() {
        var rules = LogRules()
        rules = rules.plus(" [Amm] ", rules.nextColor).plus("err", rules.nextColor).plus("", 1)
        assertEquals(listOf("[Amm]", "err"), rules.rules.map { it.word })
        assertEquals(LogRules.palette[2], rules.nextColor)
        assertEquals(listOf(LogColor(0, 5, LogRules.palette[0]), LogColor(6, 9, LogRules.palette[0]), LogColor(10, 13, LogRules.palette[0])), rules.colorsIn("[Amm] err err Err"))
        assertEquals(0x11223344, rules.plus("err", 0x11223344).rules[1].color)
        assertEquals("""[{"Word":"[Amm]","Color":"#fff07672"},{"Word":"err","Color":"#fff07672"}]""", rules.toJson())
        assertEquals(rules, LogRules.parse(rules.toJson()))
        assertEquals(listOf("err"), rules.minus("[Amm]").rules.map { it.word })
        assertEquals(LogRules(listOf(LogRule("a", 0xFF010203.toInt()))), LogRules.parse("""[{"Word":"a","Color":"#010203"},{"Word":"b","Color":"red"},{"Word":""},5,{"Color":"#010203"}]"""))
        for (text in listOf(null, "", "{", "{}", "5")) assertEquals(LogRules(), LogRules.parse(text))
        for (text in listOf("", "#", "#12345", "010203", "#GG0000", "#+12345")) assertNull(text, LogRules.colorOf(text))
    }
}
