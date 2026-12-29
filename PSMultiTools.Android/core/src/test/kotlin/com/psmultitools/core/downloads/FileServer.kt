package com.psmultitools.core.downloads

import com.psmultitools.core.io.quietly
import java.io.BufferedInputStream
import java.io.Closeable
import java.io.InputStream
import java.io.OutputStream
import java.net.InetAddress
import java.net.ServerSocket
import java.net.Socket
import java.util.concurrent.CopyOnWriteArrayList
import javax.net.ssl.SSLContext
import kotlin.concurrent.thread

/** A small web server for tests. The script answers each request and decides itself when the connection breaks. */
internal class FileServer(tls: SSLContext? = null, private val answer: (Request) -> Unit) : Closeable {
    private val listener: ServerSocket = InetAddress.getByName("127.0.0.1").let { address -> tls?.serverSocketFactory?.createServerSocket(0, 50, address) ?: ServerSocket(0, 50, address) }
    private val scheme = if (tls == null) "http" else "https"
    val requests = CopyOnWriteArrayList<Request>()

    init {
        thread(isDaemon = true) {
            while (!listener.isClosed) {
                val client = runCatching { listener.accept() }.getOrNull() ?: break
                thread(isDaemon = true) { quietly { client.use(::serve) } }
            }
        }
    }

    fun address(path: String, host: String = "localhost"): String = "$scheme://$host:${listener.localPort}$path"

    private fun serve(client: Socket) {
        val input = BufferedInputStream(client.getInputStream())
        val first = lineOf(input).split(' ')
        if (first.size < 3) return
        val headers = generateSequence { lineOf(input).ifEmpty { null } }.associate { it.substringBefore(':').lowercase() to it.substringAfter(':').trim() }
        val request = Request(first[0], first[1], headers, client.getOutputStream())
        requests += request
        answer(request)
    }

    private fun lineOf(input: InputStream): String {
        val line = StringBuilder()
        while (true) {
            val value = input.read()
            if (value < 0 || value == '\n'.code) return line.toString().trimEnd('\r')
            line.append(value.toChar())
        }
    }

    override fun close() = listener.close()

    class Request(val method: String, val path: String, val headers: Map<String, String>, val output: OutputStream) {
        /** First byte that the client wants, null when it wants the whole file. */
        val from: Int? get() = headers["range"]?.removePrefix("bytes=")?.substringBefore('-')?.toInt()

        fun head(status: Int, vararg headers: Pair<String, Any?>) {
            val lines = headers.filter { it.second != null }.joinToString("") { "${it.first}: ${it.second}\r\n" }
            output.write("HTTP/1.1 $status Test\r\n${lines}Connection: close\r\n\r\n".toByteArray())
            output.flush()
        }

        /** Sends a file as usual servers do. [cutAfter] ends the connection after so many bytes. */
        fun file(data: ByteArray, tag: String? = "\"1\"", cutAfter: Int? = null, vararg headers: Pair<String, Any?>) {
            val start = from
            val isRange = start != null && (this.headers["if-range"] == null || this.headers["if-range"] == tag)
            if (isRange && start >= data.size) return head(416, "Content-Range" to "bytes */${data.size}")
            val end = if (isRange) this.headers.getValue("range").substringAfter('-').toIntOrNull()?.plus(1) ?: data.size else data.size
            val part = data.copyOfRange(if (isRange) start else 0, end)
            head(if (isRange) 206 else 200, "Content-Length" to part.size, "ETag" to tag, "Content-Range" to if (isRange) "bytes $start-${end - 1}/${data.size}" else null, *headers)
            output.write(part, 0, minOf(part.size, cutAfter ?: part.size))
            output.flush()
        }
    }
}
