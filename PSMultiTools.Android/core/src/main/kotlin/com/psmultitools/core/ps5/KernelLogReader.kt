package com.psmultitools.core.ps5

import com.psmultitools.core.io.Operation
import com.psmultitools.core.io.UserException
import com.psmultitools.core.net.LineSplitter
import com.psmultitools.core.net.connect
import com.psmultitools.core.text.t
import java.io.IOException
import java.net.SocketTimeoutException

/** Receives the log of a console over TCP: port 9081 (etaHEN) or 3232 (klogsrv). */
object KernelLogReader {
    const val ETAHEN_PORT = 9081
    const val KLOGSRV_PORT = 3232
    private const val FLUSH_TIME = 400

    /**
     * Reads until the console closes the connection or the operation is cancelled.
     * @param onConnected Called once when the connection is open.
     * @param onLines Called with all lines of a block.
     */
    fun read(host: String, port: Int, operation: Operation, onConnected: () -> Unit = {}, onLines: (List<String>) -> Unit) {
        val socket = try {
            operation.connect(host.trim(), port)
        } catch (error: IOException) {
            throw UserException(t("No connection to {0}:{1}. Turn on the kernel log in etaHEN (port 9081) or send the klogsrv payload (port 3232).", host, port), error)
        }
        val splitter = LineSplitter()
        operation.guard(socket) {
            try {
                // A console that is switched off sends nothing any more. The system notices it with these packets.
                socket.keepAlive = true
                onConnected()
                val input = socket.getInputStream()
                val buffer = ByteArray(1 shl 16)
                while (true) {
                    // An unfinished line is shown when nothing more arrives for a moment.
                    socket.soTimeout = if (splitter.hasRest) FLUSH_TIME else 0
                    val read = try {
                        input.read(buffer)
                    } catch (_: SocketTimeoutException) {
                        onLines(listOf(splitter.takeRest()))
                        continue
                    }
                    if (read < 0) break
                    val lines = splitter.add(buffer, read)
                    if (lines.isNotEmpty()) onLines(lines)
                }
            } catch (error: IOException) {
                operation.throwIfCancelled()
                throw UserException(t("The console ended the connection."), error)
            } finally {
                if (splitter.hasRest) onLines(listOf(splitter.takeRest()))
            }
        }
    }

    /** Removes the priority number at the start of a line, for example "<118>". */
    fun withoutPriority(line: String): String {
        if (line.length < 3 || line[0] != '<') return line
        val end = line.indexOf('>')
        return if (end in 2..4 && (1 until end).all { line[it] in '0'..'9' }) line.substring(end + 1) else line
    }
}
