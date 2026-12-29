package com.psmultitools.core.archives

import com.psmultitools.core.io.FileNames
import com.psmultitools.core.io.FolderWriter
import com.psmultitools.core.io.Operation
import com.psmultitools.core.io.RandomSource
import com.psmultitools.core.io.StorageFile
import com.psmultitools.core.io.StorageFolder
import com.psmultitools.core.io.UserException
import com.psmultitools.core.io.asInputStream
import com.psmultitools.core.io.requireSpace
import com.psmultitools.core.text.t
import org.apache.commons.compress.MemoryLimitException
import org.apache.commons.compress.PasswordRequiredException
import org.apache.commons.compress.archivers.sevenz.SevenZFile
import org.apache.commons.compress.archivers.tar.TarArchiveInputStream
import org.apache.commons.compress.archivers.zip.ZipFile
import org.apache.commons.compress.compressors.bzip2.BZip2CompressorInputStream
import org.apache.commons.compress.compressors.xz.XZCompressorInputStream
import java.io.FilterInputStream
import java.io.IOException
import java.io.InputStream
import java.nio.ByteBuffer
import java.nio.channels.ClosedChannelException
import java.nio.channels.NonWritableChannelException
import java.nio.channels.SeekableByteChannel
import java.util.concurrent.CancellationException
import java.util.zip.GZIPInputStream

/** Extracts ZIP, 7z and TAR archives and single files that are packed with GZ, BZ2 or XZ. RAR has no free reader, so its archives are left to other apps. */
object ArchiveExtractor {
    private const val BLOCK = 1 shl 17
    private val tars = listOf(".tar", ".tgz", ".tbz2", ".txz", ".tar.gz", ".tar.bz2", ".tar.xz")
    private val packed = listOf(".gz", ".bz2", ".xz")

    fun isArchive(name: String): Boolean = endingOf(name) != null

    /** The name without the ending of the archive, for the folder of its files. */
    fun folderName(name: String): String = name.dropLast(endingOf(name)?.length ?: 0).ifBlank { name }

    private fun endingOf(name: String): String? = (tars + ".zip" + ".7z" + packed).filter { name.endsWith(it, ignoreCase = true) }.maxByOrNull { it.length }

    /**
     * Extracts everything. Entries that point outside of the folder are refused, links are left out.
     * @return Number of extracted files.
     */
    fun extract(archive: StorageFile, folder: StorageFolder, operation: Operation): Int {
        operation.begin(t("Opening {0}", archive.name))
        val ending = endingOf(archive.name) ?: throw UserException(t("{0} is not a readable archive.", archive.name))
        val output = Output(folder, operation)
        try {
            operation.guard(archive.open()) { source ->
                when (ending) {
                    ".zip" -> zip(source, output)
                    ".7z" -> sevenZip(source, output)
                    in tars -> tar(source, ending, output)
                    else -> decompressed(progress(source, output), ending).use { output.write(folderName(archive.name), it, archive.modified) }
                }
            }
        } catch (error: SavingProblem) {
            throw error.reason
        } catch (error: PasswordRequiredException) {
            throw UserException(t("The archive is protected by a password. Extract it with an archive program."), error)
        } catch (error: MemoryLimitException) {
            throw OutOfMemoryError(error.message)
        } catch (error: Exception) {
            operation.throwIfCancelled()
            // Damaged archives lead to all kinds of errors inside of the library.
            if (error is UserException || error is CancellationException || error is InterruptedException) throw error
            throw UserException(t("{0} is damaged or uses an unknown compression method.", archive.name), error)
        }
        operation.report(1, 1)
        return output.count
    }

    private fun zip(source: RandomSource, output: Output) = ZipFile.builder().setSeekableByteChannel(SourceChannel(source)).get().use { zip ->
        val entries = zip.entriesInPhysicalOrder.toList()
        if (entries.any { it.generalPurposeBit.usesEncryption() }) throw UserException(t("The archive is protected by a password. Extract it with an archive program."))
        output.prepare(entries.sumOf { maxOf(0, it.size) })
        for (entry in entries) {
            when {
                entry.isDirectory -> output.folder(entry.name)
                entry.isUnixSymlink -> output.skipLink(entry.name)
                else -> zip.getInputStream(entry).use { output.write(entry.name, it, entry.time) }
            }
        }
    }

    private fun sevenZip(source: RandomSource, output: Output) {
        SevenZFile.builder().setSeekableByteChannel(SourceChannel(source)).setMaxMemoryLimitKiB(mostMemory()).get().use { archive ->
            output.prepare(archive.entries.sumOf { maxOf(0, it.size) })
            while (true) {
                val entry = archive.nextEntry ?: break
                val name = entry.name.orEmpty()
                when {
                    entry.isDirectory -> output.folder(name)
                    entry.isAntiItem -> continue
                    // The upper half of the attributes has the rights of a Unix file. 0xA000 stands for a link.
                    entry.hasWindowsAttributes && (entry.windowsAttributes ushr 16) and 0xF000 == 0xA000 -> output.skipLink(name)
                    else -> output.write(name, archive.getInputStream(entry), if (entry.hasLastModifiedDate) entry.lastModifiedTime.toMillis() else 0)
                }
            }
        }
    }

    private fun tar(source: RandomSource, ending: String, output: Output) {
        TarArchiveInputStream(decompressed(progress(source, output), ending), "UTF-8").use { archive ->
            while (true) {
                val entry = archive.nextEntry ?: break
                when {
                    entry.isDirectory -> output.folder(entry.name)
                    entry.isSymbolicLink || entry.isLink -> output.skipLink(entry.name)
                    entry.isFile -> output.write(entry.name, archive, entry.lastModifiedTime.toMillis())
                }
            }
        }
    }

    /** The content of a file with one of the endings for packed files, also ".tgz". */
    private fun decompressed(stream: InputStream, ending: String): InputStream = when {
        ending.endsWith("gz") -> GZIPInputStream(stream, 1 shl 16)
        ending.endsWith("bz2") -> BZip2CompressorInputStream(stream, true)
        ending.endsWith("xz") -> XZCompressorInputStream.builder().setInputStream(stream).setDecompressConcatenated(true).setMemoryLimitKiB(mostMemory()).get()
        else -> stream
    }

    /** Archives with a very large dictionary would end the app. */
    private fun mostMemory(): Int = (Runtime.getRuntime().maxMemory() / 2 / 1024).coerceAtMost(Int.MAX_VALUE.toLong()).toInt()

    /** These formats do not tell how much they contain, so the progress is the place in the archive. */
    private fun progress(source: RandomSource, output: Output): InputStream {
        output.isMeasured = false
        return object : FilterInputStream(source.asInputStream().buffered(1 shl 16)) {
            private var done = 0L

            override fun read(): Int = super.read().also { if (it >= 0) count(1) }

            override fun read(buffer: ByteArray, offset: Int, count: Int): Int = super.read(buffer, offset, count).also { if (it > 0) count(it) }

            override fun skip(count: Long): Long = super.skip(count).also { count(it.toInt()) }

            private fun count(bytes: Int) {
                done += bytes
                output.operation.report(done, source.size)
            }
        }
    }

    /** An error of the drive that takes the files. It is no fault of the archive. */
    private class SavingProblem(val reason: Exception) : RuntimeException(reason)

    private class Output(private val target: StorageFolder, val operation: Operation) {
        private val writer = FolderWriter(target)
        private val buffer = ByteArray(BLOCK)
        private var total = 0L
        private var done = 0L

        /** True when the sizes of the entries give the progress. */
        var isMeasured = true
        var count = 0
            private set

        fun prepare(size: Long) {
            total = size
            target.requireSpace(size)
        }

        fun folder(name: String) {
            saving { writer.folder(pathOf(name)) }
        }

        fun skipLink(name: String) = operation.log(t("{0} is a link and was left out.", name))

        fun write(name: String, stream: InputStream, time: Long) {
            val path = pathOf(name)
            operation.begin(t("Extracting {0}", FileNames.clean(path.substringAfterLast('/'))))
            saving { writer.create(path) }.use { file ->
                var position = 0L
                while (true) {
                    val read = stream.read(buffer)
                    if (read < 0) break
                    saving { file.target.write(position, buffer, 0, read) }
                    position += read
                    done += read
                    if (isMeasured) operation.report(done, maxOf(1, total)) else operation.throwIfCancelled()
                }
                saving { file.commit().also { if (time > OLDEST_TIME) it.setModified(time) } }
            }
            count++
        }

        /** TAR archives often begin their names with "./". */
        private fun pathOf(name: String): String = name.replace('\\', '/').split('/').filter { it != "." }.joinToString("/")

        private inline fun <R> saving(block: () -> R): R = try {
            block()
        } catch (error: IOException) {
            throw SavingProblem(error)
        } catch (error: UserException) {
            throw SavingProblem(error)
        }
    }

    /** 1980 is the first year of the ZIP format. It stands for "not known". */
    private const val OLDEST_TIME = 347_155_200_000L

    /** Lets the library read from any storage. */
    private class SourceChannel(private val source: RandomSource) : SeekableByteChannel {
        private val buffer = ByteArray(1 shl 16)
        private var place = 0L
        private var isOpen = true

        override fun read(target: ByteBuffer): Int {
            if (!isOpen) throw ClosedChannelException()
            if (!target.hasRemaining()) return 0
            val read = source.read(place, buffer, 0, minOf(target.remaining(), buffer.size))
            if (read > 0) {
                target.put(buffer, 0, read)
                place += read
            }
            return read
        }

        override fun position(): Long = place

        override fun position(newPosition: Long): SeekableByteChannel = apply { place = newPosition }

        override fun size(): Long = source.size

        override fun isOpen(): Boolean = isOpen

        override fun close() {
            isOpen = false
        }

        override fun write(source: ByteBuffer): Int = throw NonWritableChannelException()

        override fun truncate(size: Long): SeekableByteChannel = throw NonWritableChannelException()
    }
}
