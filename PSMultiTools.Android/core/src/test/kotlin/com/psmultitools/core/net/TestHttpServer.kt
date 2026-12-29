package com.psmultitools.core.net

import com.psmultitools.core.io.quietly
import java.io.Closeable
import java.io.InputStream
import java.net.InetAddress
import java.net.ServerSocket
import java.net.Socket
import java.util.concurrent.CopyOnWriteArrayList
import kotlin.concurrent.thread

/** A request that a test server got. */
class TestRequest(val method: String, val path: String, val headers: Map<String, String>, val body: ByteArray) {
    val text: String get() = body.toString(Charsets.UTF_8)
}

/** The answer of a test server. [cutAfter] ends the connection after so many bytes of the body. */
class TestAnswer(val status: Int = 200, val body: ByteArray = ByteArray(0), val type: String = "application/json", val headers: Map<String, String> = emptyMap(), val cutAfter: Int? = null) {
    constructor(status: Int, text: String) : this(status, text.toByteArray())
}

/** A small HTTP server for tests. Every request gets its own connection. */
class TestHttpServer(port: Int = 0, private val answer: (TestRequest) -> TestAnswer) : Closeable {
    private val listener = ServerSocket(port, 50, InetAddress.getByName("127.0.0.1"))
    val port: Int get() = listener.localPort
    val requests = CopyOnWriteArrayList<TestRequest>()

    init {
        thread(isDaemon = true) {
            while (!listener.isClosed) {
                val client = runCatching { listener.accept() }.getOrNull() ?: break
                thread(isDaemon = true) { quietly { client.use(::serve) } }
            }
        }
    }

    private fun serve(client: Socket) {
        val input = client.getInputStream().buffered()
        val first = readLine(input).split(' ')
        val headers = generateSequence { readLine(input).takeIf { it.isNotEmpty() } }.associate { it.substringBefore(':').lowercase() to it.substringAfter(':').trim() }
        val body = ByteArray(headers["content-length"]?.toInt() ?: 0)
        var filled = 0
        while (filled < body.size) filled += input.read(body, filled, body.size - filled)
        val request = TestRequest(first[0], first[1], headers, body)
        requests += request
        val result = answer(request)
        val output = client.getOutputStream()
        val more = result.headers.entries.joinToString("") { "${it.key}: ${it.value}\r\n" }
        output.write("HTTP/1.1 ${result.status} Test\r\nContent-Type: ${result.type}\r\nContent-Length: ${result.body.size}\r\n${more}Connection: close\r\n\r\n".toByteArray())
        if (request.method != "HEAD") output.write(result.body, 0, result.cutAfter ?: result.body.size)
        output.flush()
    }

    private fun readLine(input: InputStream): String {
        val line = StringBuilder()
        while (true) {
            val value = input.read()
            if (value < 0 || value == '\n'.code) return line.toString().trimEnd('\r')
            line.append(value.toChar())
        }
    }

    override fun close() = listener.close()

    companion object {
        /** An answer for a file with support for ranges. */
        fun file(request: TestRequest, data: ByteArray, tag: String = "\"1\"", cutAfter: Int? = null): TestAnswer {
            val range = request.headers["range"]?.removePrefix("bytes=")?.split('-') ?: return TestAnswer(200, data, "application/octet-stream", mapOf("ETag" to tag), cutAfter)
            val from = range[0].toInt()
            val to = range[1].toIntOrNull() ?: (data.size - 1)
            return TestAnswer(206, data.copyOfRange(from, to + 1), "application/octet-stream", mapOf("ETag" to tag, "Content-Range" to "bytes $from-$to/${data.size}"), cutAfter)
        }
    }
}
