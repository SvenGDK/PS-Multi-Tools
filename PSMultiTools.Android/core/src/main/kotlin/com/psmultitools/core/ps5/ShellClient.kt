package com.psmultitools.core.ps5

import com.psmultitools.core.io.Operation
import com.psmultitools.core.io.UserException
import com.psmultitools.core.io.quietly
import com.psmultitools.core.io.u8
import com.psmultitools.core.net.connect
import com.psmultitools.core.text.t
import java.io.ByteArrayOutputStream
import java.io.Closeable
import java.io.IOException
import java.net.Socket
import java.net.SocketTimeoutException

/** Values that the shell server shows after the connection. */
data class ConsoleStatus(val model: String, val serial: String, val software: String, val socTemperature: String, val cpuTemperature: String, val cpuFrequency: String)

/** Connection to shsrv, a simple shell on the PS5 (telnet, port 2323). It is ready when its prompt "/$ " arrives. */
class ShellClient private constructor(private val socket: Socket) : Closeable {
    /** Text shown before the first prompt. */
    var greeting: String = ""
        private set

    /** Runs a command and returns its output without the echo and the prompt. */
    fun run(command: String, operation: Operation): String = operation.watch(socket) {
        try {
            socket.getOutputStream().write((command + "\r\n").toByteArray())
            val answer = readToPrompt(ANSWER_TIME)
            // Some versions repeat the command in the first line.
            if (answer == command || answer.startsWith(command + "\n")) answer.substring(command.length).trim() else answer
        } catch (error: IOException) {
            operation.throwIfCancelled()
            throw UserException(t("The PS5 closed the connection to the shell."), error)
        }
    }

    override fun close() = socket.close()

    private fun readToPrompt(time: Int): String {
        val data = ByteArrayOutputStream()
        val buffer = ByteArray(4096)
        val input = socket.getInputStream()
        val end = System.nanoTime() + time * 1_000_000L
        while (data.size() < MAX_ANSWER) {
            val left = (end - System.nanoTime()) / 1_000_000
            val read = try {
                if (left <= 0) throw SocketTimeoutException()
                socket.soTimeout = left.toInt()
                input.read(buffer)
            } catch (_: SocketTimeoutException) {
                if (data.size() == 0) throw UserException(t("The shell server on the PS5 did not answer in time."))
                break
            }
            if (read < 0) break
            data.write(buffer, 0, read)
            val text = clean(data.toByteArray()).removeSuffix("\n")
            if (text.endsWith("$ ")) return text.substring(0, text.lastIndexOf('\n').coerceAtLeast(0)).trim()
        }
        return clean(data.toByteArray()).trim()
    }

    companion object {
        const val PORT = 2323

        /** The server starts a program for each connection, which can take several seconds. */
        private const val GREETING_TIME = 30_000
        private const val ANSWER_TIME = 15_000
        private const val MAX_ANSWER = 4 shl 20
        private const val COMMAND = 0xFF

        fun connect(host: String, operation: Operation, port: Int = PORT): ShellClient {
            var shell: ShellClient? = null
            try {
                val opened = ShellClient(operation.connect(host.trim(), port) { it.tcpNoDelay = true }).also { shell = it }
                operation.watch(opened) { it.greeting = it.readToPrompt(GREETING_TIME) }
                return opened
            } catch (error: Exception) {
                quietly { shell?.close() }
                operation.throwIfCancelled()
                throw if (error is IOException) UserException(t("No connection to {0}:{1}. Send the shsrv payload to the PS5 first.", host, port), error) else error
            }
        }

        /** Reads the values of the greeting. Fails when none of them is there. */
        fun parseStatus(greeting: String): ConsoleStatus {
            val values = HashMap<String, String>()
            for (line in greeting.split('\n')) {
                val colon = line.indexOf(':')
                if (colon > 0) line.substring(0, colon).trim().lowercase().let { key -> if (key !in values) values[key] = line.substring(colon + 1).trim() }
            }
            val found = listOf("model", "s/n", "s/w", "soc temp", "cpu temp", "cpu freq").map { values[it].orEmpty() }
            if (found.all { it.isEmpty() }) throw UserException(t("The shell server sent no console data. Its version may be too old."))
            return ConsoleStatus(found[0], found[1], found[2], found[3], found[4], found[5])
        }

        /** Text without telnet commands and carriage returns. */
        private fun clean(source: ByteArray): String {
            val text = ByteArray(source.size)
            var length = 0
            var i = 0
            while (i < source.size) {
                val value = source.u8(i++)
                if (value != COMMAND) {
                    if (value != '\r'.code && value != 0) text[length++] = value.toByte()
                    continue
                }
                // The rest of the command can still be on its way.
                if (i == source.size) break
                val command = source.u8(i++)
                // The byte 0xFF itself is sent twice. These four commands have an option behind them.
                if (command == COMMAND) text[length++] = value.toByte() else if (command in 0xFB..0xFE) i++
            }
            return String(text, 0, length, Charsets.UTF_8)
        }
    }
}
