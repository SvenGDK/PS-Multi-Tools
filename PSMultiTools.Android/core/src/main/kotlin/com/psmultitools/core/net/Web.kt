package com.psmultitools.core.net

import com.psmultitools.core.io.HttpStatusException
import com.psmultitools.core.io.Operation
import com.psmultitools.core.io.UserException
import com.psmultitools.core.text.t
import kotlinx.serialization.SerializationException
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonElement
import java.io.ByteArrayOutputStream
import java.io.Closeable
import java.io.IOException
import java.io.InputStream
import java.net.HttpURLConnection
import java.net.URI

/** An open answer of a web server. */
class WebAnswer(val connection: HttpURLConnection, val url: String) : Closeable {
    val status: Int = connection.responseCode

    /** Size of the content, -1 when the server does not tell it. */
    val length: Long get() = connection.getHeaderField("Content-Length")?.toLongOrNull() ?: -1

    fun header(name: String): String? = connection.getHeaderField(name)

    fun stream(): InputStream = if (status >= 400) connection.errorStream ?: ByteArray(0).inputStream() else connection.inputStream

    override fun close() = connection.disconnect()
}

/** Requests to servers in the internet. Certificates are always checked. */
object Web {
    /** The app adds its version. */
    @Volatile
    var userAgent: String = "PSMultiTools"

    private const val MAX_REDIRECTS = 10

    /**
     * Opens an address and follows redirections, also from http to https. An address with https never leads to one without. Cancelling the operation ends the
     * wait for the server. For the content of the answer, [Operation.guard] does the same.
     * @param prepare Changes the connection before it is opened, for example its headers.
     */
    fun open(url: String, operation: Operation? = null, method: String = "GET", connectTime: Int = 15_000, answerTime: Int = 25_000, prepare: (HttpURLConnection) -> Unit = {}): WebAnswer {
        var address = WebAddress.clean(url) ?: throw UserException(t("The address has to start with http:// or https://."))
        val job = operation ?: Operation()
        repeat(MAX_REDIRECTS) {
            job.throwIfCancelled()
            val connection = URI(address).toURL().openConnection() as HttpURLConnection
            connection.requestMethod = method
            connection.instanceFollowRedirects = false
            connection.connectTimeout = connectTime
            connection.readTimeout = answerTime
            connection.setRequestProperty("User-Agent", userAgent)
            val answer = try {
                job.watch(Closeable { connection.disconnect() }) {
                    prepare(connection)
                    WebAnswer(connection, address)
                }
            } catch (error: IOException) {
                connection.disconnect()
                throw error
            }
            val target = if (answer.status in setOf(301, 302, 303, 307, 308)) answer.header("Location") else null
            if (target == null) return answer
            answer.close()
            val next = try {
                WebAddress.clean(URI(address).resolve(WebAddress.encode(target)).toString())
            } catch (_: IllegalArgumentException) {
                null
            } ?: throw IOException("The server leads to an address that is not valid.")
            if (address.startsWith("https:", ignoreCase = true) && !next.startsWith("https:", ignoreCase = true)) throw IOException("The server leads to an address without encryption.")
            address = next
        }
        throw IOException("Too many redirections.")
    }

    /** Text of a page, or null when it does not exist. */
    fun text(url: String, operation: Operation? = null, maxSize: Int = 32 shl 20): String? = bytes(url, operation, maxSize)?.toString(Charsets.UTF_8)

    /** A small file such as a cover, or null when it does not exist. */
    fun bytes(url: String, operation: Operation? = null, maxSize: Int = 32 shl 20): ByteArray? {
        val job = operation ?: Operation()
        return job.guard(open(url, job)) { answer ->
            if (answer.status == 404) return@guard null
            if (answer.status !in 200..299) throw HttpStatusException(answer.status)
            val data = ByteArrayOutputStream(maxOf(0, minOf(answer.length, maxSize.toLong())).toInt())
            val buffer = ByteArray(1 shl 16)
            answer.stream().use { stream ->
                while (true) {
                    job.throwIfCancelled()
                    val read = stream.read(buffer)
                    if (read < 0) break
                    data.write(buffer, 0, read)
                    if (data.size() > maxSize) throw UserException(t("The file at {0} is too large.", url))
                }
            }
            data.toByteArray()
        }
    }

    fun json(url: String, operation: Operation? = null): JsonElement {
        val text = text(url, operation) ?: throw UserException(t("Nothing found at {0}.", url))
        return try {
            Json.parseToJsonElement(text)
        } catch (error: SerializationException) {
            throw IOException("The answer of the server is damaged.", error)
        }
    }

    /** True for a complete address with http or https. Requests of this class also take addresses with blanks, everything else needs [WebAddress.clean]. */
    fun isAddress(text: String): Boolean = WebAddress.clean(text) != null
}
