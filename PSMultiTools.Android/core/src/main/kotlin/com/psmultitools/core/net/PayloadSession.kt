package com.psmultitools.core.net

import com.psmultitools.core.io.Operation
import com.psmultitools.core.io.RandomSource
import com.psmultitools.core.io.UserException
import com.psmultitools.core.text.t
import java.io.IOException
import java.net.SocketException

/** Sends a payload to a console and passes on everything it prints until it closes the connection. */
object PayloadSession {
    private const val CONNECT_TIME = 8000
    private const val BLOCK_SIZE = 1 shl 16

    /** More text than this is only passed on line by line. */
    private const val MAX_TEXT = 4 shl 20

    /**
     * @param name Name of the payload for messages.
     * @param onLine Called for every complete line of the payload.
     * @return The complete text.
     */
    fun run(host: String, port: Int, name: String, payload: RandomSource, operation: Operation, onLine: (String) -> Unit): String {
        val total = payload.size
        if (total == 0L) throw UserException(t("{0} is empty.", name))
        operation.begin(t("Connecting to {0}", host))
        val socket = try {
            operation.connect(host, port, CONNECT_TIME)
        } catch (error: IOException) {
            throw UserException(t("No connection to {0}:{1}. Start the payload loader on the console first.", host, port), error)
        }
        return operation.guard(socket) {
            val buffer = ByteArray(BLOCK_SIZE)
            val output = socket.getOutputStream()
            var sent = 0L
            operation.report(0, total, t("Sending {0}", name))
            while (sent < total) {
                val read = payload.read(sent, buffer)
                if (read <= 0) break
                output.write(buffer, 0, read)
                sent += read
                operation.report(sent, total)
            }
            socket.shutdownOutput()
            operation.begin(t("Waiting for the payload"))

            val all = StringBuilder()
            val splitter = LineSplitter()
            fun pass(line: String, end: String) {
                if (all.length + line.length < MAX_TEXT) all.append(line).append(end)
                onLine(line)
            }
            val input = socket.getInputStream()
            while (true) {
                val read = try {
                    input.read(buffer)
                } catch (error: SocketException) {
                    // Some payloads end without closing the connection.
                    if (operation.isCancelled || error.message?.contains("reset", ignoreCase = true) != true) throw error
                    -1
                }
                if (read < 0) break
                splitter.add(buffer, read).forEach { pass(it, "\n") }
            }
            if (splitter.hasRest) pass(splitter.takeRest(), "")
            all.toString()
        }
    }
}
