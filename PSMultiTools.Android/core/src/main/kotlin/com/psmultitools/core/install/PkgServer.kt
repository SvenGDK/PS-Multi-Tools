package com.psmultitools.core.install

import com.psmultitools.core.io.ByteSize
import com.psmultitools.core.io.JsonText
import com.psmultitools.core.io.RandomSource
import com.psmultitools.core.io.UserException
import com.psmultitools.core.io.describe
import com.psmultitools.core.io.indexOf
import com.psmultitools.core.io.quietly
import com.psmultitools.core.io.sha256
import com.psmultitools.core.io.toHex
import com.psmultitools.core.net.ConsoleHttp
import com.psmultitools.core.text.Texts
import com.psmultitools.core.text.t
import java.io.Closeable
import java.io.IOException
import java.io.OutputStream
import java.net.BindException
import java.net.ServerSocket
import java.net.Socket
import java.net.URI
import java.net.URLDecoder
import java.util.BitSet
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.Executors

/** The open file of a package. After its release it closes as soon as nobody reads any more. */
private class SharedSource(val source: RandomSource) {
    var readers = 0
    var isReleased = false

    fun closeWhenUnused() {
        if (isReleased && readers == 0) quietly { source.close() }
    }
}

/** A package that the server offers. Its file stays open until the package is removed. */
class SharedPackage internal constructor(val id: String, val name: String, source: RandomSource, internal val icon: ByteArray?) {
    val size: Long = source.size

    /** Also protects [sent]. */
    private val lock = Any()
    private var shared = SharedSource(source)
    private val blocks = ((size + BLOCK_SIZE - 1) / BLOCK_SIZE).toInt()
    private val sent = BitSet(blocks)
    private var count = 0

    /** Time of the last sent block in milliseconds, 0 when the console has not loaded anything. */
    @Volatile
    var lastRequest: Long = 0
        private set

    /** Part of the file that the console has loaded, 0 to 1. Repeated requests do not count twice. */
    val progress: Double get() = if (blocks == 0) 1.0 else synchronized(lock) { count.toDouble() / blocks }

    val loaded: Long get() = (size * progress).toLong()

    /** Begins a new try. It waits for the console again and reads from the new file, because the old one can belong to a drive that was unplugged. */
    internal fun restart(source: RandomSource) = synchronized(lock) {
        lastRequest = 0
        if (shared.source !== source) {
            release()
            shared = SharedSource(source)
        }
    }

    internal fun release() = synchronized(lock) {
        shared.isReleased = true
        shared.closeWhenUnused()
    }

    internal fun read(position: Long, buffer: ByteArray, count: Int): Int {
        val open = synchronized(lock) {
            if (shared.isReleased) throw IOException("The file is closed.")
            shared.also { it.readers++ }
        }
        try {
            return open.source.read(position, buffer, 0, count)
        } finally {
            synchronized(lock) {
                open.readers--
                open.closeWhenUnused()
            }
        }
    }

    internal fun markSent(offset: Long, length: Int) {
        lastRequest = System.currentTimeMillis()
        val end = offset + length
        var block = (offset / BLOCK_SIZE).toInt()
        synchronized(lock) {
            // A block counts when its last byte was sent.
            while (block < blocks && minOf(size, (block + 1L) * BLOCK_SIZE) <= end) {
                if (!sent[block]) {
                    sent.set(block)
                    count++
                }
                block++
            }
        }
    }

    private companion object {
        const val BLOCK_SIZE = 1 shl 20
    }
}

/** A small web server that offers packages to a console. It supports ranges, because the console loads a package in parts and continues interrupted downloads. */
class PkgServer private constructor(private val listener: ServerSocket, private val log: (String) -> Unit) : Closeable {
    private val files = ConcurrentHashMap<String, SharedPackage>()
    private val manifests = ConcurrentHashMap<String, String>()
    private val clients: MutableSet<Socket> = ConcurrentHashMap.newKeySet()
    private val workers = Executors.newCachedThreadPool { Thread(it, "PKG server").apply { isDaemon = true } }

    val port: Int get() = listener.localPort

    val packages: List<SharedPackage> get() = files.values.toList()

    /**
     * Offers a package. A second try keeps the parts that the console has already, except when it had the whole package.
     * @param key Tells files with the same name apart, for example the path. The address depends on it, so a paused download on the console never continues with another file.
     */
    fun share(name: String, source: RandomSource, key: String, icon: ByteArray? = null): SharedPackage {
        val id = sha256("$key|$name|${source.size}".toByteArray()).toHex(0, 6).lowercase()
        val known = files[id]
        if (known != null && known.loaded < known.size) {
            known.restart(source)
            return known
        }
        known?.let(::remove)
        return SharedPackage(id, name, source, icon).also { files[id] = it }
    }

    fun remove(item: SharedPackage) {
        files.remove(item.id)?.release()
    }

    /** The address of a package for a console that reaches this device under [host]. */
    fun addressOf(item: SharedPackage, host: String): String = "http://$host:$port/pkg/${item.id}.pkg"

    fun iconOf(item: SharedPackage, host: String): String? = if (item.icon == null) null else "http://$host:$port/pkg/${item.id}.png"

    /** Offers the description that the installer of GoldHEN loads first, and returns its address. */
    fun manifestOf(content: SendPackage, url: String, host: String): String {
        val id = sha256("manifest|$url|${content.size}".toByteArray()).toHex(0, 6).lowercase()
        manifests[id] = "{\"originalFileSize\":${content.size},\"packageDigest\":\"${content.digest}\",\"numberOfSplitFiles\":1," +
            "\"pieces\":[{\"url\":${JsonText.quote(url)},\"fileOffset\":0,\"fileSize\":${content.size},\"hashValue\":\"${"0".repeat(40)}\"}]}"
        return "http://$host:$port/pkg/$id.json"
    }

    override fun close() {
        quietly { listener.close() }
        clients.forEach { quietly { it.close() } }
        workers.shutdownNow()
        files.values.forEach { it.release() }
        files.clear()
    }

    private fun accept() {
        while (!listener.isClosed) {
            val client = try {
                listener.accept()
            } catch (_: IOException) {
                if (listener.isClosed) return
                Thread.sleep(200)
                continue
            }
            clients += client
            try {
                workers.execute { serve(client) }
            } catch (_: java.util.concurrent.RejectedExecutionException) {
                quietly { client.close() }
                return
            }
        }
    }

    private fun serve(client: Socket) {
        try {
            client.use {
                client.tcpNoDelay = true
                client.soTimeout = IDLE_TIME
                val input = client.getInputStream()
                val output = client.getOutputStream()
                val buffer = ByteArray(MAX_HEADER)
                var filled = 0
                while (true) {
                    var end = buffer.indexOf(END_OF_HEADER, 0, filled)
                    while (end < 0) {
                        if (filled == buffer.size) {
                            respond(output, 431, "", keepAlive = false, headOnly = false)
                            return
                        }
                        val read = input.read(buffer, filled, buffer.size - filled)
                        if (read < 0) return
                        filled += read
                        end = buffer.indexOf(END_OF_HEADER, 0, filled)
                    }
                    val request = Request.parse(String(buffer, 0, end, Charsets.ISO_8859_1))
                    System.arraycopy(buffer, end + 4, buffer, 0, filled - end - 4)
                    filled -= end + 4
                    if (request == null) {
                        respond(output, 400, "", keepAlive = false, headOnly = false)
                        return
                    }
                    if (!answer(output, request, client.inetAddress.hostAddress.orEmpty())) return
                }
            }
        } catch (_: IOException) {
            // The console closes connections at any time.
        } catch (error: RuntimeException) {
            log(describe(error))
        } finally {
            clients -= client
        }
    }

    /** Returns false when the connection has to be closed. */
    private fun answer(output: OutputStream, request: Request, client: String): Boolean {
        val isHead = request.method == "HEAD"
        val keep = request.keepAlive
        if (!isHead && request.method != "GET") {
            respond(output, 405, "", keepAlive = false, headOnly = false, moreHeaders = "Allow: GET, HEAD\r\n")
            return false
        }
        if (request.path == "/") {
            respond(output, 200, indexPage(), keep, isHead)
            return keep
        }
        val name = request.path.removePrefix("/pkg/")
        val id = if (name == request.path) "" else name.substringBeforeLast('.')
        val file = files[id]
        val icon = file?.icon
        val manifest = if (name.endsWith(".json")) manifests[id] else null
        when {
            file != null && name.endsWith(".pkg") -> return send(output, request, file, client, isHead)
            icon != null && name.endsWith(".png") -> respond(output, 200, icon, "image/png", keep, isHead)
            manifest != null -> {
                log(t("{0}: description of the package", client))
                respond(output, 200, manifest.toByteArray(), "application/json", keep, isHead)
            }
            else -> {
                log(t("{0}: {1} does not exist", client, request.path))
                respond(output, 404, page("404", "<p>${t("There is nothing here.")}</p>"), keep, isHead)
            }
        }
        return keep
    }

    private fun send(output: OutputStream, request: Request, file: SharedPackage, client: String, isHead: Boolean): Boolean {
        val keep = request.keepAlive
        val tag = "\"${file.id}\""
        val range = if (request.ifRange != null && request.ifRange != tag) Range(0, file.size - 1, isPartial = false) else Range.parse(request.range, file.size)
        if (range == null) {
            log(t("{0}: {1}, the range {2} is not possible", client, file.name, request.range))
            respond(output, 416, "", keep, isHead, "Content-Range: bytes */${file.size}\r\n")
            return keep
        }
        val length = if (file.size == 0L) 0 else range.to - range.from + 1
        log(if (range.isPartial) t("{0}: {1}, bytes {2} to {3}", client, file.name, range.from, range.to) else if (isHead) t("{0}: {1}, header only", client, file.name) else "$client: ${file.name}")
        val header = StringBuilder(if (range.isPartial) "HTTP/1.1 206 Partial Content\r\n" else "HTTP/1.1 200 OK\r\n")
            .append("Content-Type: application/octet-stream\r\nContent-Length: $length\r\nAccept-Ranges: bytes\r\nETag: $tag\r\n")
            .append("Content-Disposition: attachment; filename*=UTF-8''${ConsoleHttp.encode(file.name)}\r\n")
        if (range.isPartial) header.append("Content-Range: bytes ${range.from}-${range.to}/${file.size}\r\n")
        header.append(if (keep) "Connection: keep-alive\r\n\r\n" else "Connection: close\r\n\r\n")
        output.write(header.toString().toByteArray(Charsets.ISO_8859_1))
        if (isHead) return keep

        val buffer = ByteArray(1 shl 18)
        var done = 0L
        while (done < length) {
            val read = try {
                file.read(range.from + done, buffer, minOf(buffer.size.toLong(), length - done).toInt())
            } catch (error: Exception) {
                // The offer of a cancelled package ends in the middle of a transfer.
                if (files[file.id] === file) log("${file.name}: ${describe(error)}")
                return false
            }
            if (read <= 0) return false
            output.write(buffer, 0, read)
            file.markSent(range.from + done, read)
            done += read
        }
        return keep
    }

    private fun respond(output: OutputStream, status: Int, html: String, keepAlive: Boolean, headOnly: Boolean, moreHeaders: String = "") =
        respond(output, status, html.toByteArray(), "text/html; charset=utf-8", keepAlive, headOnly, moreHeaders)

    private fun respond(output: OutputStream, status: Int, body: ByteArray, type: String, keepAlive: Boolean, headOnly: Boolean, moreHeaders: String = "") {
        val reason = when (status) {
            200 -> "OK"
            400 -> "Bad Request"
            404 -> "Not Found"
            405 -> "Method Not Allowed"
            416 -> "Range Not Satisfiable"
            else -> "Error"
        }
        val header = "HTTP/1.1 $status $reason\r\nContent-Type: $type\r\nContent-Length: ${body.size}\r\n${moreHeaders}Connection: ${if (keepAlive) "keep-alive" else "close"}\r\n\r\n"
        output.write(if (headOnly) header.toByteArray(Charsets.ISO_8859_1) else header.toByteArray(Charsets.ISO_8859_1) + body)
    }

    private fun indexPage(): String {
        val list = packages.joinToString("") { "<li><a href=\"/pkg/${it.id}.pkg\">${escape(it.name)}</a> (${ByteSize.format(it.size)})</li>" }
        return page("PS Multi Tools", if (list.isEmpty()) "<p>${t("PKG web server")}. ${t("No file is offered.")}</p>" else "<p>${t("PKG web server")}</p><ul>$list</ul>")
    }

    private fun page(title: String, body: String) = "<!DOCTYPE html><html lang=\"${Texts.current.code}\" dir=\"${if (Texts.current.isRightToLeft) "rtl" else "ltr"}\"><head><meta charset=\"utf-8\">" +
        "<meta name=\"viewport\" content=\"width=device-width\"><title>$title</title></head><body style=\"font-family:sans-serif\"><h1>$title</h1>$body</body></html>"

    private fun escape(text: String) = text.replace("&", "&amp;").replace("<", "&lt;").replace(">", "&gt;").replace("\"", "&quot;")

    /** One range: "bytes=0-99", "bytes=100-" or "bytes=-500". Several ranges, other units and everything that is no range are ignored, as HTTP wants it. */
    private class Range(val from: Long, val to: Long, val isPartial: Boolean) {
        companion object {
            /** Null when the file does not have the range. */
            fun parse(text: String?, size: Long): Range? {
                val all = Range(0, size - 1, isPartial = false)
                if (text == null || !text.startsWith("bytes=", ignoreCase = true)) return all
                val parts = text.substring(6).split('-', limit = 2).map { it.trim() }
                if (parts.size != 2) return all
                val (first, last) = parts
                if (first.isEmpty()) {
                    val count = number(last) ?: return all
                    return if (count == 0L || size == 0L) null else Range(maxOf(0, size - count), size - 1, isPartial = true)
                }
                val from = number(first) ?: return all
                val to = minOf(size - 1, if (last.isEmpty()) Long.MAX_VALUE else number(last) ?: return all)
                return if (from > to) null else Range(from, to, isPartial = true)
            }

            /** Null when the text has other signs than digits. A number that is too large stands behind the end of every file. */
            private fun number(text: String): Long? = if (text.isEmpty() || text.any { it !in '0'..'9' }) null else text.toLongOrNull() ?: Long.MAX_VALUE
        }
    }

    private class Request(val method: String, val path: String, val range: String?, val ifRange: String?, val keepAlive: Boolean) {
        companion object {
            fun parse(text: String): Request? {
                val lines = text.split("\r\n")
                val first = lines[0].split(' ')
                if (first.size != 3 || !first[2].startsWith("HTTP/1.") || first[1].isEmpty()) return null
                val headers = lines.drop(1).filter { it.indexOf(':') > 0 }.associate { it.substringBefore(':').trim().lowercase() to it.substringAfter(':').trim() }
                return try {
                    // A proxy sends the complete address instead of the path. The console may add a query.
                    val path = (if (first[1].startsWith('/')) first[1] else URI(first[1]).rawPath.orEmpty()).substringBefore('?').substringBefore('#')
                    val connection = headers["connection"].orEmpty()
                    val keep = if (first[2] == "HTTP/1.1") !connection.contains("close", ignoreCase = true) else connection.contains("keep-alive", ignoreCase = true)
                    Request(first[0], URLDecoder.decode(path.replace("+", "%2B"), "UTF-8"), headers["range"], headers["if-range"], keep)
                } catch (_: Exception) {
                    null
                }
            }
        }
    }

    companion object {
        const val DEFAULT_PORT = 19397
        private const val MAX_HEADER = 16 shl 10
        private const val IDLE_TIME = 60_000
        private val END_OF_HEADER = "\r\n\r\n".toByteArray()

        /** Starts the server. The log gets one line per request, from worker threads. Port 0 takes any free port. */
        fun start(port: Int = DEFAULT_PORT, log: (String) -> Unit = {}): PkgServer {
            val listener = try {
                ServerSocket().apply {
                    reuseAddress = true
                    bind(java.net.InetSocketAddress(port), 50)
                }
            } catch (error: BindException) {
                throw UserException(t("Port {0} is in use by another program. Choose another port.", port), error)
            } catch (error: IOException) {
                throw UserException(t("The web server could not start on port {0}. {1}", port, error.message), error)
            }
            val server = PkgServer(listener, log)
            Thread({ server.accept() }, "PKG server").apply { isDaemon = true }.start()
            return server
        }
    }
}
