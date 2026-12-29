package com.psmultitools.core.ps3

import com.psmultitools.core.Outcome
import com.psmultitools.core.io.ByteSize
import com.psmultitools.core.io.Counts
import com.psmultitools.core.io.FileNames
import com.psmultitools.core.io.Operation
import com.psmultitools.core.io.RandomSource
import com.psmultitools.core.io.StorageFile
import com.psmultitools.core.io.StorageFolder
import com.psmultitools.core.io.UserException
import com.psmultitools.core.io.copyTo
import com.psmultitools.core.io.hasAt
import com.psmultitools.core.io.i64be
import com.psmultitools.core.io.readAt
import com.psmultitools.core.io.readUpTo
import com.psmultitools.core.io.requireSpace
import com.psmultitools.core.io.slice
import com.psmultitools.core.io.write
import com.psmultitools.core.text.Texts
import com.psmultitools.core.text.t
import java.io.Closeable

/**
 * A file in a firmware file.
 * @property id Number that tells what the file is.
 * @property name Usual name, or the number with the ending .bin.
 */
data class Ps3PupEntry(val id: Long, val name: String, val offset: Long, val size: Long)

/**
 * PS3 firmware file (PS3UPDAT.PUP): a plain list of files. The packages inside are encrypted and stay as they are.
 * @property imageVersion Build number.
 */
class Ps3PupFile private constructor(private val source: RandomSource, val packageVersion: Long, val imageVersion: Long, val entries: List<Ps3PupEntry>) : Closeable {
    /** Text of version.txt, for example "4.92", or "". */
    val version: String = entries.firstOrNull { it.id == 0x100L }?.takeIf { it.size in 1..255 }?.let { file ->
        String(source.readAt(file.offset, file.size.toInt()), Charsets.US_ASCII).replace('\uFFFD', '?').substringBefore('\n').trim('\u0000', ' ', '\r')
    }.orEmpty()

    /**
     * Writes all files into a folder.
     * @param extractArchives Also extracts the TAR archives into folders with their name.
     */
    fun extract(folder: StorageFolder, extractArchives: Boolean, operation: Operation) {
        val total = entries.sumOf { it.size }
        folder.requireSpace(if (extractArchives) total * 2 else total)
        val copying = if (extractArchives) operation.part(0.0, 0.6) else operation
        var done = 0L
        for (entry in entries) {
            folder.write(entry.name) { source.copyTo(it, copying, entry.offset, entry.size, done, maxOf(1, total), t("Unpacking {0}", entry.name)) }
            operation.log("${java.lang.Long.toHexString(entry.id).padStart(3, '0')}  ${entry.name}, ${ByteSize.format(entry.size)}")
            done += entry.size
        }
        if (!extractArchives) return
        val archives = entries.filter { FileNames.extension(it.name) == ".tar" && it.size > 0 }
        archives.forEachIndexed { i, archive ->
            val name = FileNames.stem(archive.name)
            val step = operation.part(0.6 + 0.4 * i / archives.size, 0.6 + 0.4 * (i + 1) / archives.size)
            val files = TarArchive.extract(source.slice(archive.offset, archive.size), archive.name, folder.folder(name), step)
            operation.log(t(files, "{0}: {1} file extracted into the folder {2}", "{0}: {1} files extracted into the folder {2}", archive.name, files, name))
        }
    }

    override fun close() = source.close()

    companion object {
        private const val HEADER_SIZE = 0x30
        private const val ENTRY_SIZE = 0x20
        private const val MAX_ENTRIES = 1024

        fun open(file: StorageFile): Ps3PupFile {
            val source = file.open()
            try {
                return read(source, file.name)
            } catch (error: Throwable) {
                source.close()
                throw error
            }
        }

        private fun read(source: RandomSource, name: String): Ps3PupFile {
            val head = source.readUpTo(0, HEADER_SIZE)
            if (head.size < HEADER_SIZE || !head.hasAt(0, "SCEUF\u0000\u0000\u0000")) throw UserException(t("{0} is not a PS3 firmware file.", name))
            val count = head.i64be(24)
            if (count !in 1..MAX_ENTRIES || HEADER_SIZE + count * ENTRY_SIZE > source.size) throw damaged()
            val table = source.readAt(HEADER_SIZE.toLong(), count.toInt() * ENTRY_SIZE)
            val entries = (0 until count.toInt()).map { i ->
                val at = i * ENTRY_SIZE
                val entry = Ps3PupEntry(table.i64be(at), nameOf(table.i64be(at)), table.i64be(at + 8), table.i64be(at + 16))
                if (entry.offset !in 0..source.size || entry.size !in 0..source.size - entry.offset) throw damaged()
                entry
            }
            return Ps3PupFile(source, head.i64be(8), head.i64be(16), entries)
        }

        private fun nameOf(id: Long): String = when (id) {
            0x100L -> "version.txt"
            0x101L -> "license.txt"
            0x102L -> "promo_flags.txt"
            0x103L -> "update_flags.txt"
            0x104L -> "patch_build.txt"
            0x200L -> "ps3swu.self"
            0x201L -> "vsh.tar"
            0x202L -> "dots.txt"
            0x203L -> "patch_data.pkg"
            0x300L -> "update_files.tar"
            0x501L -> "spkg_hdr.tar"
            0x601L -> "ps3swu2.self"
            else -> java.lang.Long.toHexString(id) + ".bin"
        }

        private fun damaged() = UserException(t("The firmware file is damaged or incomplete."))
    }
}

/** Extracts firmware files of the PS3. */
object Ps3PupExtractor {
    /** Version, size and number of files, for example "Firmware 4.92, 197.3 MB, 9 files". Fails for other files. */
    fun describe(file: StorageFile): String =
        Ps3PupFile.open(file).use { Texts.listOf(listOf(t("Firmware {0}", it.version), ByteSize.format(file.size), Counts.files(it.entries.size))) }

    /**
     * Writes all files of the firmware into a folder.
     * @param extractArchives Also extracts the TAR archives inside. The packages of the firmware, such as CORE_OS_PACKAGE.pkg, are in update_files.tar.
     */
    fun extract(file: StorageFile, folder: StorageFolder, extractArchives: Boolean, operation: Operation): Outcome = Ps3PupFile.open(file).use { pup ->
        pup.extract(folder, extractArchives, operation)
        val count = pup.entries.size
        Outcome(t(count, "Firmware {0} was unpacked: {1} file.", "Firmware {0} was unpacked: {1} files.", pup.version, count), files = listOf(folder))
    }
}
