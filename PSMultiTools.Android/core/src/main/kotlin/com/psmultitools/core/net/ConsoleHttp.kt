package com.psmultitools.core.net

import com.psmultitools.core.io.HttpStatusException
import com.psmultitools.core.io.Operation
import java.io.BufferedInputStream
import java.io.ByteArrayOutputStream
import java.io.EOFException
import java.io.IOException
import java.io.InputStream
import java.net.SocketTimeoutException
import java.net.URLEncoder

/** Answer of a web service. The names of the headers are in lower case. */
class HttpAnswer(val status: Int, val headers: Map<String, String>, val body: ByteArray) {
    val text: String get() = body.toString(Charsets.UTF_8)

    val isSuccess: Boolean get() = status in 200..299

    fun requireSuccess(): HttpAnswer = if (isSuccess) this else throw HttpStatusException(status)
}

/**
 * A small HTTP client for services on consoles. Every request has its own connection and is sent exactly once: some of these services install
 * or delete something, and their small servers do not know connections that stay open.
 */
object ConsoleHttp {
    private const val MAX_HEADER = 64 shl 10

    fun get(host: String, port: Int, path: String, operation: Operation, connectTime: Int = 4000, answerTime: Int = 30_000): HttpAnswer =
        send(host, port, "GET", path, operation, connectTime = connectTime, answerTime = answerTime)

    fun postJson(host: String, port: Int, path: String, json: String, operation: Operation, answerTime: Int = 30_000): HttpAnswer =
        send(host, port, "POST", path, operation, json.toByteArray(), "application/json", answerTime = answerTime)

    /**
     * Sends a request and reads the answer completely. Error codes of the server are no exception here.
     * @param path Path with query, already encoded.
     * @param maxSize Larger answers are cut off.
     */
    fun send(
        host: String,
        port: Int,
        method: String,
        path: String,
        operation: Operation,
        body: ByteArray? = null,
        contentType: String? = null,
        headers: Map<String, String> = emptyMap(),
        connectTime: Int = 4000,
        answerTime: Int = 30_000,
        maxSize: Int = 32 shl 20,
    ): HttpAnswer {
        require(path.none { it <= ' ' }) { "The path has to be encoded: $path" }
        return operation.guard(operation.connect(host, port, connectTime)) { socket ->
            socket.soTimeout = answerTime
            val name = host.trim().let { if (':' in it) "[$it]" else it }
            val head = StringBuilder("$method $path HTTP/1.1\r\nHost: $name:$port\r\nUser-Agent: PSMultiTools\r\nAccept: */*\r\nConnection: close\r\n")
            headers.forEach { (key, value) -> head.append("$key: $value\r\n") }
            if (contentType != null) head.append("Content-Type: $contentType\r\n")
            if (body != null) head.append("Content-Length: ${body.size}\r\n")
            head.append("\r\n")
            // One block, because some servers read the request only once.
            val request = head.toString().toByteArray()
            socket.getOutputStream().write(if (body == null) request else request + body)
            read(BufferedInputStream(socket.getInputStream(), 1 shl 16), method, maxSize)
        }
    }

    private fun read(input: InputStream, method: String, maxSize: Int): HttpAnswer {
        var status: Int
        var headers: Map<String, String>
        do {
            val first = readLine(input)
            if (!first.startsWith("HTTP/")) throw IOException("Not an HTTP answer: ${first.take(80)}")
            status = first.split(' ').getOrNull(1)?.toIntOrNull() ?: throw IOException("Not an HTTP answer: ${first.take(80)}")
            headers = LinkedHashMap<String, String>().apply {
                while (true) {
                    val line = readLine(input)
                    if (line.isEmpty()) break
                    val colon = line.indexOf(':')
                    if (colon > 0) put(line.substring(0, colon).trim().lowercase(), line.substring(colon + 1).trim())
                    if (size > 200) throw IOException("The header is too long.")
                }
            }
        } while (status in 100..199)

        val body = ByteArrayOutputStream()
        val length = headers["content-length"]?.toLongOrNull()
        when {
            method == "HEAD" || status == 204 || status == 304 -> Unit
            headers["transfer-encoding"]?.contains("chunked", ignoreCase = true) == true -> readChunks(input, body, maxSize)
            else -> readBody(input, body, length, maxSize)
        }
        return HttpAnswer(status, headers, body.toByteArray())
    }

    private fun readBody(input: InputStream, body: ByteArrayOutputStream, length: Long?, maxSize: Int) {
        val buffer = ByteArray(1 shl 16)
        while (body.size() < maxSize && (length == null || body.size() < length)) {
            val read = try {
                input.read(buffer, 0, if (length == null) buffer.size else minOf(buffer.size.toLong(), length - body.size()).toInt())
            } catch (error: IOException) {
                // Without a length the end of the connection is the end of the answer, and some servers end it the hard way.
                if (length == null && body.size() > 0 && error !is SocketTimeoutException) return
                throw error
            }
            if (read < 0) {
                if (length != null) throw EOFException()
                return
            }
            body.write(buffer, 0, read)
        }
    }

    private fun readChunks(input: InputStream, body: ByteArrayOutputStream, maxSize: Int) {
        while (body.size() < maxSize) {
            val size = readLine(input).substringBefore(';').trim().toLongOrNull(16) ?: throw IOException("Wrong size of a part.")
            if (size == 0L) return
            readBody(input, body, body.size() + size, Int.MAX_VALUE)
            readLine(input)
        }
    }

    private fun readLine(input: InputStream): String {
        val line = ByteArrayOutputStream(80)
        while (true) {
            val value = input.read()
            if (value < 0) {
                if (line.size() == 0) throw EOFException()
                break
            }
            if (value == '\n'.code) break
            line.write(value)
            if (line.size() > MAX_HEADER) throw IOException("The header is too long.")
        }
        return line.toString("ISO-8859-1").trimEnd('\r')
    }

    /** Encodes a value for a query or path. A space becomes %20, because not every small server knows the plus sign. */
    fun encode(value: String): String = URLEncoder.encode(value, "UTF-8").replace("+", "%20").replace("%7E", "~").replace("*", "%2A")

    /** Encodes a path and keeps its slashes. */
    fun encodePath(path: String): String = path.split('/').joinToString("/") { encode(it) }
}
