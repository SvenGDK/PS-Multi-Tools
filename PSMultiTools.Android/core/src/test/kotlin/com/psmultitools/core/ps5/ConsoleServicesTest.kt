package com.psmultitools.core.ps5

import com.psmultitools.core.TestValues
import com.psmultitools.core.io.Operation
import com.psmultitools.core.io.UserException
import com.psmultitools.core.net.ConsoleFtp
import com.psmultitools.core.net.TestFtpServer
import com.psmultitools.core.net.TestTcpServer
import org.junit.Assert.assertEquals
import org.junit.Assert.assertThrows
import org.junit.Assert.assertTrue
import org.junit.Test
import java.net.Socket
import java.util.concurrent.CancellationException
import kotlin.concurrent.thread

class ConsoleServicesTest {
    private val values = Ps5Samples.values
    private val operation = Operation()

    private fun errorOf(block: () -> Unit): String = assertThrows(UserException::class.java) { block() }.message.orEmpty()

    /** A shell with telnet commands in its output, which repeats every command. */
    private fun shell(greeting: String = values["shell.0.in"], answer: (String) -> String?) = TestTcpServer { socket: Socket ->
        val output = socket.getOutputStream()
        output.write(byteArrayOf(-1, -3, 24, -1, -5, 1))
        for (part in "${greeting.replace("\n", "\r\n")}/$ ".chunked(7)) output.write(part.toByteArray())
        val input = socket.getInputStream().bufferedReader()
        while (true) {
            val line = input.readLine() ?: break
            output.write(("$line\r\n" + (answer(line) ?: break) + "\r\n/data$ ").toByteArray())
        }
    }

    @Test
    fun `reads the values of the greeting like the desktop program`() = values.compare("shell") { text ->
        ShellClient.parseStatus(text).let { listOf(it.model, it.serial, it.software, it.socTemperature, it.cpuTemperature, it.cpuFrequency).joinToString("|") }
    }

    @Test
    fun `runs commands in the shell`() {
        shell { if (it == "end") null else "you said $it\r\nand more" }.use { server ->
            ShellClient.connect("127.0.0.1", operation, server.port).use { shell ->
                assertEquals("CFI-1016A", ShellClient.parseStatus(shell.greeting).model)
                assertEquals("you said uname -a\nand more", shell.run("uname -a", operation))
                assertEquals("you said ps\nand more", shell.run("ps", operation))
                assertEquals("", shell.run("end", operation))
            }
        }
        assertEquals("No connection to 127.0.0.1:1. Send the shsrv payload to the PS5 first.", errorOf { ShellClient.connect("127.0.0.1", operation, 1) })
        TestTcpServer { it.getInputStream().read() }.use { server ->
            val job = Operation()
            thread { Thread.sleep(200); job.cancel() }
            val start = System.nanoTime()
            assertThrows(CancellationException::class.java) { ShellClient.connect("127.0.0.1", job, server.port) }
            assertTrue(System.nanoTime() - start < 2_000_000_000)
        }
    }

    @Test
    fun `takes telnet commands out of the text`() {
        // A command is cut in two, and the byte 0xFF itself is sent twice.
        val pieces = listOf(listOf(0xFF), listOf(0xFB), listOf(1, 65, 0xFF, 0xF1, 66, 0, 13), listOf(10, 0xFF, 0xFF, 67, 10, 0x24), listOf(32))
        TestTcpServer { socket ->
            for (piece in pieces) {
                socket.getOutputStream().write(ByteArray(piece.size) { piece[it].toByte() })
                Thread.sleep(50)
            }
            socket.getInputStream().read()
        }.use { server -> ShellClient.connect("127.0.0.1", operation, server.port).use { assertEquals("AB\n\uFFFDC", it.greeting) } }
    }

    @Test
    fun `shows the values of the console`() {
        shell { "" }.use { server ->
            val rows = StatusReader.readConsole("127.0.0.1", operation, server.port)
            assertEquals(listOf("CFI-1016A", "012345678901", "Kernel sdk 4.03", "50 C", "55 C", "3500 MHz"), rows.map { it.value })
        }
        shell("Hello\n") { "" }.use { server ->
            assertEquals("The shell server sent no console data. Its version may be too old.", errorOf { StatusReader.readConsole("127.0.0.1", operation, server.port) })
        }
    }

    @Test
    fun `reads the disc information like the desktop program`() {
        values.compare("disc") { text -> DiscInfo.parse(text.toByteArray()).let { listOf(it.masterDataId, it.role, it.number, it.total, it.masterVersion, it.pubToolsVersion, it.requiredSoftware).joinToString("|") } }
        val info = DiscInfo.parse(values["disc.0.in"].toByteArray())
        assertEquals(listOf("PPSA01325-01", "install", "1 of 2", "01.00", "04.00 (0x0400000000000000)", "03.20 (0x0320000000000000)"), info.toRows().map { it.value })
        assertEquals("error: The disc has no readable disc information.", TestValues.result { DiscInfo.parse("{".repeat(2_000_000).toByteArray()).role })
        // The object can also stand behind many others. All of its values count.
        for (text in listOf("{", "{\"a\":{}}")) {
            val late = DiscInfo.parse((text.repeat(10_000) + "{\"discNumber\":1,\"disc\":[{\"role\":\"install\"}],\"discTotal\":2}").toByteArray())
            assertEquals(listOf("install", "1", "2"), listOf(late.role, late.number, late.total))
        }
        for (value in listOf("", "abc", "0x", "0x0", "0x+900")) assertEquals(value, DiscInfo.versionText(value))
        val versions = listOf("09.00 (0x09000000)", "10.01 (0x1001000000000000)", "04.03.12.34 (0x0403123400000000)")
        assertEquals(versions, versions.map { DiscInfo.versionText(it.substringAfter('(').trimEnd(')')) })
        TestFtpServer().use { server ->
            ConsoleFtp.connect(server.address, operation).use { ftp ->
                assertEquals("There is no PS5 game disc in the drive, or the console has not read it yet.", errorOf { DiscInfo.read(ftp, operation) })
            }
            server.put(DiscInfo.REMOTE_PATH, values["disc.0.in"])
            assertEquals(6, StatusReader.readDisc(server.address, operation).size)
        }
    }

    @Test
    fun `counts and deletes the error history`() {
        TestFtpServer().use { server ->
            server.folder(ErrorHistory.REMOTE_FOLDER)
            assertEquals(0, ErrorHistory.count(server.address, operation))
            server.put("${ErrorHistory.REMOTE_FOLDER}/a.dat", "1").put("${ErrorHistory.REMOTE_FOLDER}/b.dat", "2").folder("${ErrorHistory.REMOTE_FOLDER}/sub")
            val count = ErrorHistory.count(server.address, operation)
            assertEquals(2, count)
            assertTrue(ErrorHistory.question(count, "console")!!.contains("2"))
            assertEquals(null, ErrorHistory.question(0, "console"))
            assertTrue(ErrorHistory.clear(server.address, operation).isNotEmpty())
            assertEquals(listOf("${ErrorHistory.REMOTE_FOLDER}/sub"), server.paths.filter { it.startsWith(ErrorHistory.REMOTE_FOLDER + "/") })
        }
    }

    @Test
    fun `checks ports`() {
        assertEquals(13, ServicePorts.all.size)
        assertEquals(13, ServicePorts.all.map { it.port }.toSet().size)
        val ports = PortCheck()
        assertEquals("Enter a port from 1 to 65535.", errorOf { ports.checkOwn("127.0.0.1", 0, operation) })
        TestTcpServer { }.use { server ->
            assertEquals("1 service answers at 127.0.0.1.", ports.checkOwn(" 127.0.0.1 ", server.port, operation))
            assertEquals(14, ports.results.value.size)
            assertEquals(PortState.Open, ports.results.value.last().state)
            assertEquals("Other port", ports.results.value.last().service.name)
            assertEquals("1 service answers at 127.0.0.1.", ports.checkOwn("127.0.0.1", 1, operation))
            assertEquals(PortState.Closed, ports.results.value.last().state)
            ports.reset()
            assertTrue(ports.results.value.all { it.state == PortState.Unknown })
            assertEquals("Nothing answers at 127.0.0.1. Check the address and that a payload is running.", ports.checkOwn("127.0.0.1", 1, operation))
        }
        assertEquals(15, ports.results.value.size)
        val cancelled = Operation().also { it.cancel() }
        assertThrows(CancellationException::class.java) { ports.checkOwn("127.0.0.1", 2, cancelled) }
        assertEquals(PortState.Unknown, ports.results.value.last().state)
        assertTrue(ServicePorts.all.all { it.name.isNotEmpty() && it.provider.isNotEmpty() })
    }
}
