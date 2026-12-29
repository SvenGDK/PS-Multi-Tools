package com.psmultitools.core.net

import com.psmultitools.core.io.HttpStatusException
import com.psmultitools.core.io.RandomSource
import com.psmultitools.core.io.UserException
import com.psmultitools.core.io.quietly
import com.psmultitools.core.text.t
import java.io.IOException
import java.io.InputStream
import java.net.URI
import java.net.URLDecoder

/**
 * A file on a web server that is read in parts, so a package can be opened without downloading it. The server has to support ranges.
 * Reading on from the last position uses the same connection. Several threads can read at different places.
 */
class HttpSource private constructor(val url: String, override val size: Long, private val tag: String?) : RandomSource {
    private class Part(val answer: WebAnswer, val stream: InputStream, var position: Long)

    private val idle = ArrayDeque<Part>()

    @Volatile private var isClosed = false

    /** File name of the address, "" when it has none. */
    val name: String get() = nameOf(url)

    override fun read(position: Long, buffer: ByteArray, offset: Int, count: Int): Int {
        if (position >= size) return -1
        if (count == 0) return 0
        var attempt = 1
        while (true) {
            var part: Part? = null
            try {
                part = take(position) ?: open(position)
                val read = part.stream.read(buffer, offset, minOf(count.toLong(), size - position).toInt())
                if (read < 0) throw IOException("The server ended the connection.")
                part.position += read
                give(part)
                return read
            } catch (error: IOException) {
                quietly { part?.answer?.close() }
                if (isClosed || ++attempt > ATTEMPTS) throw error
                Thread.sleep(300L * attempt)
            }
        }
    }

    override fun close() {
        isClosed = true
        val open = synchronized(idle) { idle.toList().also { idle.clear() } }
        open.forEach { quietly { it.answer.close() } }
    }

    private fun take(position: Long): Part? = synchronized(idle) {
        val index = idle.indexOfFirst { it.position == position }
        if (index < 0) null else idle.removeAt(index)
    }

    private fun give(part: Part) {
        val old = synchronized(idle) {
            idle.addLast(part)
            if (isClosed || idle.size > MAX_IDLE) idle.removeFirst() else null
        }
        quietly { old?.answer?.close() }
    }

    private fun open(position: Long): Part {
        if (isClosed) throw IOException("The file is closed.")
        val answer = Web.open(url) {
            it.setRequestProperty("Range", "bytes=$position-")
            it.setRequestProperty("Accept-Encoding", "identity")
            if (tag != null) it.setRequestProperty("If-Range", tag)
        }
        if (answer.status != 206) {
            answer.close()
            if (answer.status in 200..299) throw UserException(t("The file on the server has changed. Start again."))
            throw HttpStatusException(answer.status)
        }
        return Part(answer, answer.stream(), position)
    }

    companion object {
        private const val ATTEMPTS = 4
        private const val MAX_IDLE = 4

        /** Checks the address and reads the size of the file. */
        fun open(url: String): HttpSource {
            if (!Web.isAddress(url)) throw UserException(t("The address has to start with http:// or https://."))
            val address = url.trim()
            Web.open(address) {
                it.setRequestProperty("Range", "bytes=0-0")
                it.setRequestProperty("Accept-Encoding", "identity")
            }.use { answer ->
                if (answer.status == 404) throw UserException(t("Nothing found at {0}.", address))
                if (answer.status !in 200..299) throw HttpStatusException(answer.status)
                val size = answer.header("Content-Range")?.substringAfter('/')?.toLongOrNull()
                if (answer.status != 206 || size == null) throw UserException(t("The server cannot send a part of a file. Download the package first."))
                // A weak mark is no proof that the bytes are the same.
                return HttpSource(answer.url, size, answer.header("ETag")?.takeIf { it.startsWith('"') } ?: answer.header("Last-Modified"))
            }
        }

        fun nameOf(url: String): String = try {
            URLDecoder.decode(URI(url).rawPath.orEmpty().substringAfterLast('/').replace("+", "%2B"), "UTF-8")
        } catch (_: Exception) {
            ""
        }
    }
}
