package com.psmultitools.core.net

import com.psmultitools.core.io.Operation
import com.psmultitools.core.io.quietly
import java.io.BufferedInputStream
import java.io.ByteArrayOutputStream
import java.io.Closeable
import java.io.EOFException
import java.io.IOException
import java.io.InputStream
import java.net.Socket

/** No connection was made, so the request did not reach the service. */
class NotConnectedException(cause: IOException) : IOException(cause.message, cause)

/**
 * The answer of a service on a console whose content is read piece by piece. For files that are too large for the memory.
 * It belongs into [Operation.guard], so cancelling ends a read that waits for data. The names of the headers are in lower case.
 */
class HttpStream private constructor(private val socket: Socket, private val input: InputStream, val status: Int, val headers: Map<String, String>) : Closeable {
    val isSuccess: Boolean get() = status in 200..299

    private val isChunked = headers["transfer-encoding"]?.contains("chunked", ignoreCase = true) == true

    /** Size of the content, -1 when the service does not tell it. */
    val length: Long = if (isChunked) -1 else headers["content-length"]?.toLongOrNull()?.takeIf { it >= 0 } ?: -1

    /** The content from its start to its end. It fails when the connection ends too early. */
    val content: InputStream = if (isChunked) Chunks(input) else if (length >= 0) Limited(input, length) else input

    /** The whole content of a small answer, null when it is larger than [maxSize]. */
    fun readAll(maxSize: Int): ByteArray? {
        if (length > maxSize) return null
        val data = ByteArrayOutputStream()
        val buffer = ByteArray(1 shl 16)
        while (true) {
            val read = try {
                content.read(buffer)
            } catch (error: IOException) {
                // Without a length the end of the connection is the end of the answer, and some servers end it the hard way.
                if (length < 0 && !isChunked && data.size() > 0 && error !is java.net.SocketTimeoutException) break
                throw error
            }
            if (read < 0) break
            data.write(buffer, 0, read)
            if (data.size() > maxSize) return null
        }
        return data.toByteArray()
    }

    override fun close() = socket.close()

    /** The content of an answer with a known length. */
    private class Limited(private val input: InputStream, private var left: Long) : InputStream() {
        override fun read(): Int {
            val one = ByteArray(1)
            return if (read(one, 0, 1) < 0) -1 else one[0].toInt() and 0xFF
        }

        override fun read(buffer: ByteArray, offset: Int, count: Int): Int {
            if (count == 0) return 0
            if (left == 0L) return -1
            val read = input.read(buffer, offset, minOf(count.toLong(), left).toInt())
            if (read < 0) throw EOFException()
            left -= read
            return read
        }
    }

    /** An answer in parts, each with its size in front. */
    private class Chunks(private val input: InputStream) : InputStream() {
        private var left = 0L
        private var isFirst = true
        private var isDone = false

        override fun read(): Int {
            val one = ByteArray(1)
            return if (read(one, 0, 1) < 0) -1 else one[0].toInt() and 0xFF
        }

        override fun read(buffer: ByteArray, offset: Int, count: Int): Int {
            if (count == 0) return 0
            if (left == 0L && !isDone) {
                if (!isFirst) readLine(input)
                isFirst = false
                left = readLine(input).substringBefore(';').trim().toLongOrNull(16)?.takeIf { it >= 0 } ?: throw IOException("Wrong size of a part.")
                isDone = left == 0L
            }
            if (isDone) return -1
            val read = input.read(buffer, offset, minOf(count.toLong(), left).toInt())
            if (read < 0) throw EOFException()
            left -= read
            return read
        }
    }

    companion object {
        private const val MAX_LINE = 64 shl 10

        /**
         * Sends a GET request and reads the head of the answer. Error codes of the service are no exception here.
         * Fails with a [NotConnectedException] when nobody answers at the address.
         * @param path Path with query, already encoded.
         * @param answerTime Longest pause between two pieces of the answer.
         */
        fun open(host: String, port: Int, path: String, operation: Operation, connectTime: Int = 5000, answerTime: Int = 30_000): HttpStream {
            require(path.none { it <= ' ' }) { "The path has to be encoded: $path" }
            val socket = try {
                operation.connect(host, port, connectTime)
            } catch (error: IOException) {
                throw NotConnectedException(error)
            }
            try {
                return operation.watch(socket) {
                    socket.soTimeout = answerTime
                    val name = host.trim().let { if (':' in it) "[$it]" else it }
                    val address = if (port == 80) name else "$name:$port"
                    socket.getOutputStream().write("GET $path HTTP/1.1\r\nHost: $address\r\nUser-Agent: PSMultiTools\r\nAccept: */*\r\nConnection: close\r\n\r\n".toByteArray())
                    read(socket)
                }
            } catch (error: Exception) {
                quietly { socket.close() }
                throw error
            }
        }

        private fun read(socket: Socket): HttpStream {
            val input = BufferedInputStream(socket.getInputStream(), 1 shl 16)
            while (true) {
                val first = readLine(input)
                val status = first.takeIf { it.startsWith("HTTP/") }?.split(' ')?.getOrNull(1)?.toIntOrNull() ?: throw IOException("Not an HTTP answer: ${first.take(80)}")
                val headers = LinkedHashMap<String, String>()
                while (true) {
                    val line = readLine(input)
                    if (line.isEmpty()) break
                    val colon = line.indexOf(':')
                    if (colon > 0) headers[line.substring(0, colon).trim().lowercase()] = line.substring(colon + 1).trim()
                    if (headers.size > 200) throw IOException("The header is too long.")
                }
                if (status !in 100..199) return HttpStream(socket, input, status, headers)
            }
        }

        private fun readLine(input: InputStream): String {
            val line = ByteArrayOutputStream(80)
            while (true) {
                val value = input.read()
                if (value < 0) throw EOFException()
                if (value == '\n'.code) break
                line.write(value)
                if (line.size() > MAX_LINE) throw IOException("The header is too long.")
            }
            return line.toString("ISO-8859-1").trimEnd('\r')
        }
    }
}
