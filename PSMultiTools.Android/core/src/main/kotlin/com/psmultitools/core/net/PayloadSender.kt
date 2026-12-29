package com.psmultitools.core.net

import com.psmultitools.core.io.ByteSize
import com.psmultitools.core.io.Operation
import com.psmultitools.core.io.RandomSource
import com.psmultitools.core.io.UserException
import com.psmultitools.core.text.Texts
import com.psmultitools.core.text.t
import java.io.ByteArrayOutputStream
import java.io.IOException
import java.net.Socket

/** Sends files to a TCP service on a console, such as an ELF loader. One connection per file, no header, the end of the connection is the end of the file. */
object PayloadSender {
    private const val BLOCK_SIZE = 1 shl 16
    private const val MAX_ANSWER = 1 shl 20

    /**
     * Sends a file with progress and returns what the service answers within the wait time, "" when nothing. The wait ends early when the service closes the connection.
     * @param header Bytes that a service expects in front of the file.
     * @param onText Called with every piece of text that arrives while the function waits.
     */
    fun send(host: String, port: Int, name: String, source: RandomSource, operation: Operation, wait: Long = 2000, header: ByteArray = ByteArray(0), onText: (String) -> Unit = {}): String {
        if (source.size == 0L) throw UserException(t("{0} is empty.", name))
        operation.begin(t("Connecting to {0}:{1}", host.trim(), port))
        val socket = try {
            operation.connect(host, port)
        } catch (error: IOException) {
            operation.throwIfCancelled()
            throw UserException(t("No connection to {0}:{1}. Check the address and that the service on the console is running.", host.trim(), port), error)
        }
        return operation.guard(socket) {
            val total = source.size
            var sent = 0L
            try {
                val output = socket.getOutputStream()
                if (header.isNotEmpty()) output.write(header)
                operation.report(0, total, t("Sending {0}", name))
                val buffer = ByteArray(BLOCK_SIZE)
                while (sent < total) {
                    val read = source.read(sent, buffer)
                    if (read <= 0) break
                    output.write(buffer, 0, read)
                    sent += read
                    operation.report(sent, total)
                }
                // The service sees the end of the file, but can still answer.
                socket.shutdownOutput()
            } catch (error: IOException) {
                operation.throwIfCancelled()
                val answer = read(socket, 300, operation) {}
                val reason = t("{0}:{1} ended the connection after {2} of {3}.", host.trim(), port, ByteSize.format(sent), ByteSize.format(total))
                throw UserException(Texts.sentences(reason, if (answer.isEmpty()) null else t("Answer: {0}", answer)), error)
            }
            if (wait <= 0) return@guard ""
            operation.begin(t("Waiting for an answer"))
            read(socket, wait, operation, onText)
        }
    }

    private fun read(socket: Socket, wait: Long, operation: Operation, onText: (String) -> Unit): String {
        val answer = ByteArrayOutputStream()
        val buffer = ByteArray(BLOCK_SIZE)
        val end = System.nanoTime() + wait * 1_000_000
        try {
            while (answer.size() < MAX_ANSWER) {
                val left = (end - System.nanoTime()) / 1_000_000
                if (left <= 0) break
                socket.soTimeout = left.toInt().coerceAtLeast(1)
                val read = socket.getInputStream().read(buffer)
                if (read < 0) break
                answer.write(buffer, 0, read)
                onText(String(buffer, 0, read, Charsets.UTF_8).replace("\u0000", ""))
            }
        } catch (_: IOException) {
            // The end of the wait time, or the service has closed the connection without a goodbye.
            operation.throwIfCancelled()
        }
        return answer.toString("UTF-8").replace("\u0000", "").trim()
    }
}
