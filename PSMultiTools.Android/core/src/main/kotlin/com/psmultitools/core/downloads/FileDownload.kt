package com.psmultitools.core.downloads

import com.psmultitools.core.io.ByteSize
import com.psmultitools.core.io.FileNames
import com.psmultitools.core.io.HttpStatusException
import com.psmultitools.core.io.Operation
import com.psmultitools.core.io.RandomTarget
import com.psmultitools.core.io.StorageFile
import com.psmultitools.core.io.StorageFolder
import com.psmultitools.core.io.UserException
import com.psmultitools.core.io.isLocked
import com.psmultitools.core.io.quietly
import com.psmultitools.core.io.readAll
import com.psmultitools.core.io.requireSpace
import com.psmultitools.core.io.requireUnlocked
import com.psmultitools.core.io.toHex
import com.psmultitools.core.io.write
import com.psmultitools.core.net.TransferSpeed
import com.psmultitools.core.net.UntrustedHost
import com.psmultitools.core.net.Web
import com.psmultitools.core.net.WebAddress
import com.psmultitools.core.net.WebAnswer
import com.psmultitools.core.text.Texts
import com.psmultitools.core.text.t
import java.io.Closeable
import java.io.IOException
import java.io.InputStream
import java.net.HttpURLConnection
import java.net.SocketTimeoutException
import java.security.MessageDigest
import java.util.concurrent.CancellationException
import java.util.concurrent.atomic.AtomicReference

/** What a server says about a file before the transfer. [size] is null when the server does not tell it. */
data class RemoteFile(val url: String, val fileName: String, val size: Long?, val canResume: Boolean)

/**
 * Downloads one file, continues partial downloads and checks the size and an optional SHA-256 value.
 */
class FileDownload internal constructor(private val accepted: UntrustedHost?, private val firstWait: Long, private val patience: Int) {
    /** @param accepted A server with an unknown certificate that the user has accepted. */
    constructor(accepted: UntrustedHost? = null) : this(accepted, 1000, 45_000)

    /** Asks the server for name and size. */
    fun probe(url: String, operation: Operation = Operation()): RemoteFile = try {
        // A request for the first byte also works on servers that refuse HEAD, and tells whether a transfer can be continued.
        request(url, operation, 25_000) { it.setRequestProperty("Range", "bytes=0-0") }.use { answer ->
            val range = ContentRange.of(answer)
            RemoteFile(url, nameOf(answer, url), range?.total ?: if (answer.status == 200 && answer.length >= 0) answer.length else null, answer.status == 206)
        }
    } catch (problem: ConnectionProblem) {
        throw problem.error
    }

    /**
     * Transfers the file into a folder. An existing file with this name is replaced at the end. While it runs, the data is in "name.part".
     * After a failure the next call continues there, as long as the server still offers the same file. A cancelled download leaves nothing behind.
     * @param sha256 The expected value, null when it is not known.
     */
    fun download(url: String, folder: StorageFolder, name: String, operation: Operation, sha256: String? = null): StorageFile {
        val fileName = FileNames.clean(name, "download")
        val part = PartialFile(folder, fileName, url)
        try {
            var attempt = 0
            while (true) {
                try {
                    transfer(url, folder, part, operation)
                    break
                } catch (problem: ConnectionProblem) {
                    operation.throwIfCancelled()
                    if (!problem.isTemporary || attempt == MOST_ATTEMPTS - 1) throw problem.error
                    operation.sleep(firstWait shl attempt++)
                }
            }
            if (sha256?.length == 64 && !part.open().use { sha256Of(it, fileName, operation) }.equals(sha256, ignoreCase = true)) {
                part.discard()
                throw UserException(t("The checksum of the downloaded file is wrong. The file was deleted. Try again."))
            }
        } catch (error: CancellationException) {
            part.discard()
            throw error
        } catch (error: Exception) {
            // Nothing has arrived, so there is nothing to continue.
            quietly { if (part.open().use { it.size } == 0L) part.discard() }
            throw error
        }
        return part.finish()
    }

    private fun transfer(url: String, folder: StorageFolder, part: PartialFile, operation: Operation) = part.open().use { target ->
        val known = part.version
        val have = if (known == null) 0 else target.size
        val answer = request(url, operation, patience, isRangeErrorFine = have > 0) {
            if (have > 0) {
                it.setRequestProperty("Range", "bytes=$have-")
                // With this header the server sends the whole file when it has changed.
                it.setRequestProperty("If-Range", known)
            }
        }
        operation.guard(answer) {
            val range = ContentRange.of(answer)
            // The partial file is complete already.
            if (answer.status == 416 && range?.total == have) return@guard
            val version = versionOf(answer)
            val isResumed = have > 0 && answer.status == 206 && range?.from == have && (version == null || version == known)
            if (!isResumed && (answer.status == 416 || (answer.status == 206 && range?.from != 0L))) {
                part.forgetVersion()
                throw ConnectionProblem(IOException(t("The partial download no longer matches the file on the server.")))
            }
            val start = if (isResumed) have else 0
            if (!isResumed) {
                target.truncate(0)
                part.rememberVersion(version)
            }
            val total = if (answer.length >= 0) start + answer.length else null
            if (total != null) folder.requireSpace(total - start)
            val stream = network(operation) { answer.stream() }
            val done = copy(stream, target, start, total, operation)
            if (total != null && done != total) throw ConnectionProblem(IOException(t("The connection ended before the file was complete.")))
        }
    }

    private fun copy(stream: InputStream, target: RandomTarget, start: Long, total: Long?, operation: Operation): Long {
        val progress = Progress(operation, start, total)
        val buffer = ByteArray(BLOCK)
        var position = start
        var filled = 0
        try {
            while (true) {
                // Data comes in small pieces. Collecting them saves many slow calls on a phone.
                val read = network(operation) { stream.read(buffer, filled, buffer.size - filled) }
                if (read < 0) break
                filled += read
                progress.add(read)
                if (filled < buffer.size) continue
                target.write(position, buffer, 0, filled)
                position += filled
                filled = 0
            }
        } catch (problem: ConnectionProblem) {
            // The next attempt continues behind these bytes.
            target.write(position, buffer, 0, filled)
            throw problem
        }
        target.write(position, buffer, 0, filled)
        progress.end()
        return position + filled
    }

    private fun request(url: String, operation: Operation, answerTime: Int, isRangeErrorFine: Boolean = false, prepare: (HttpURLConnection) -> Unit): WebAnswer {
        val address = WebAddress.clean(url) ?: throw UserException(t("The address has to start with http:// or https://."))
        val open = AtomicReference<HttpURLConnection?>()
        val answer = try {
            operation.watch(Closeable { open.get()?.disconnect() }) {
                Web.open(address, operation, answerTime = answerTime) {
                    open.set(it)
                    // Otherwise Android asks for a packed answer, and its size would not be the one of the file.
                    it.setRequestProperty("Accept-Encoding", "identity")
                    prepare(it)
                    accepted?.accept(it)
                }
            }
        } catch (error: IOException) {
            throw ConnectionProblem(error, isTemporary = !UntrustedHost.isCertificateProblem(error))
        }
        if (answer.status in 200..299 || (isRangeErrorFine && answer.status == 416)) return answer
        answer.close()
        if (answer.status == 404 || answer.status == 410) throw UserException(t("The file is no longer available on the server."))
        throw ConnectionProblem(HttpStatusException(answer.status), isTemporary = answer.status in setOf(429, 502, 503, 504))
    }

    /** Errors while the content is on its way always have the same reason, but each system describes them in its own words. */
    private inline fun <T> network(operation: Operation, block: () -> T): T = try {
        operation.throwIfCancelled()
        block()
    } catch (error: IOException) {
        operation.throwIfCancelled()
        throw ConnectionProblem(IOException(if (error is SocketTimeoutException) t("The server stopped sending data.") else t("The connection ended before the file was complete."), error))
    }

    private fun sha256Of(source: RandomTarget, name: String, operation: Operation): String {
        operation.begin(t("Checking {0}", name))
        val digest = MessageDigest.getInstance("SHA-256")
        val buffer = ByteArray(BLOCK)
        var done = 0L
        while (true) {
            val read = source.read(done, buffer)
            if (read <= 0) return digest.digest().toHex()
            digest.update(buffer, 0, read)
            done += read
            operation.report(done, source.size)
        }
    }

    private companion object {
        const val MOST_ATTEMPTS = 5
        const val BLOCK = 1 shl 18

        /** The version of a file as the server names it: a mark or a date. Null when it does not name one. */
        fun versionOf(answer: WebAnswer): String? =
            // A weak mark is no proof that the bytes are the same.
            (answer.header("ETag")?.trim()?.takeIf { it.length > 2 && it.startsWith('"') && it.endsWith('"') } ?: answer.header("Last-Modified")?.trim()?.takeIf { it.isNotEmpty() })

        /** The name the server sends, else the last part of the address. */
        fun nameOf(answer: WebAnswer, url: String): String = FileNames.clean(ContentDisposition.nameIn(answer.header("Content-Disposition")) ?: WebAddress.fileNameOf(url), "download")
    }
}

/** Trouble with the server. The transfer can go on after a temporary one. */
private class ConnectionProblem(val error: IOException, val isTemporary: Boolean = true) : Exception(error)

/** Shows amount, speed and remaining time. */
private class Progress(private val operation: Operation, start: Long, private val total: Long?) {
    private val status = TransferSpeed(total ?: 0).apply { done = start }
    private var lastTime = System.nanoTime()
    private var window = 0L

    init {
        if (total != null) operation.report(start, maxOf(1, total), textOf(start), amount = "") else operation.begin(textOf(start))
    }

    fun add(bytes: Int) {
        if (total != null) {
            val text = status.add(bytes.toLong())
            operation.report(minOf(status.done, total), maxOf(1, total), text, amount = "")
            return
        }
        val now = System.nanoTime()
        status.skip(bytes.toLong())
        window += bytes
        if (now - lastTime < 500_000_000) return
        operation.begin(Texts.listOf(listOf(textOf(status.done), ByteSize.formatSpeed(window * 1e9 / (now - lastTime)))))
        lastTime = now
        window = 0
    }

    fun end() = operation.report(1, 1, textOf(status.done), amount = "")

    private fun textOf(done: Long): String = if (total == null) ByteSize.format(done) else t("{0} of {1}", ByteSize.format(done), ByteSize.format(total))
}

/** The data of a download that is not complete yet: "name.part" and, in "name.part.id", which file on the server it belongs to. */
private class PartialFile(private val folder: StorageFolder, private val name: String, private val url: String) {
    /** Android keeps partial files that an earlier installation of the app has left, but this one cannot write to them. */
    private val partName = generateSequence(1) { it + 1 }.map { if (it == 1) "$name.part" else "$name ($it).part" }.first { !folder.isLocked(it) && !folder.isLocked("$it.id") }
    private var data: StorageFile
    private var mark: StorageFile?

    /** The version of the file on the server, null when the data is not good for continuing. */
    var version: String? = null
        private set

    init {
        val entries = folder.list()
        fun find(name: String) = entries.firstOrNull { it.name == name } ?: entries.firstOrNull { it.name.equals(name, ignoreCase = true) }
        if (find(name) is StorageFolder) throw UserException(t("{0} already exists.", name))
        folder.requireUnlocked(name)
        val existing = find(partName) as? StorageFile
        mark = find("$partName.id") as? StorageFile
        val lines = mark?.takeIf { existing != null && it.size in 1..MAX_MARK }?.open()?.use { it.readAll() }?.toString(Charsets.UTF_8)?.lines().orEmpty()
        if (lines.size >= 2 && lines[0] == url && lines[1].isNotEmpty()) version = lines[1]
        data = existing ?: folder.write(partName, ByteArray(0))
    }

    fun open(): RandomTarget = data.edit()

    fun rememberVersion(version: String?) {
        if (version == null) return forgetVersion()
        mark = folder.write("$partName.id", "$url\n$version\n".toByteArray())
        this.version = version
    }

    fun forgetVersion() {
        version = null
        mark?.delete()
        mark = null
    }

    fun discard() {
        quietly { data.delete() }
        quietly { mark?.delete() }
    }

    fun finish(): StorageFile {
        when (val old = folder.find(name)) {
            null -> {}
            is StorageFile -> old.delete()
            is StorageFolder -> throw UserException(t("{0} already exists.", name))
        }
        val file = data.rename(name) as StorageFile
        quietly { mark?.delete() }
        return file
    }

    private companion object {
        const val MAX_MARK = 1L shl 16
    }
}

/** The header "Content-Range": bytes 100-199/200, or bytes with a star in place of an unknown value. */
private class ContentRange(val from: Long?, val total: Long?) {
    companion object {
        private val PATTERN = Regex("bytes\\s+(?:([0-9]{1,18})-[0-9]{1,18}|\\*)/(?:([0-9]{1,18})|\\*)", RegexOption.IGNORE_CASE)

        fun of(answer: WebAnswer): ContentRange? = answer.header("Content-Range")?.let { PATTERN.matchEntire(it.trim()) }?.let { ContentRange(it.groupValues[1].toLongOrNull(), it.groupValues[2].toLongOrNull()) }
    }
}

/** The header "Content-Disposition", which can have a file name in two forms. */
internal object ContentDisposition {
    private val VALUE = Regex(";\\s*(filename\\*?)\\s*=\\s*(?:\"((?:[^\"\\\\]|\\\\.)*)\"|([^;]*))", RegexOption.IGNORE_CASE)

    fun nameIn(header: String?): String? {
        val values = VALUE.findAll(header ?: return null).associate { it.groupValues[1].lowercase() to (it.groupValues[2].replace(Regex("\\\\(.)"), "$1").ifEmpty { it.groupValues[3].trim() }) }
        // The form with a star has the letters that do not fit into the other one: UTF-8'en'name.
        val complete = values["filename*"]?.split('\'', limit = 3)?.takeIf { it.size == 3 && it[0].equals("UTF-8", ignoreCase = true) }?.let { WebAddress.decode(it[2]) }
        return (complete?.ifBlank { null } ?: values["filename"])?.ifBlank { null }
    }
}
