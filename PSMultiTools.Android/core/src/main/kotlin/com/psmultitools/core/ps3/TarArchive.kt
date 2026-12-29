package com.psmultitools.core.ps3

import com.psmultitools.core.io.FolderWriter
import com.psmultitools.core.io.FormatException
import com.psmultitools.core.io.Operation
import com.psmultitools.core.io.RandomSource
import com.psmultitools.core.io.StorageFolder
import com.psmultitools.core.io.UserException
import com.psmultitools.core.io.copyTo
import com.psmultitools.core.io.hasAt
import com.psmultitools.core.io.i64be
import com.psmultitools.core.io.readAt
import com.psmultitools.core.io.u8
import com.psmultitools.core.io.zeroTerminated
import com.psmultitools.core.text.t

/** Headers of TAR archives, as they are in firmware files of the PS3. */
internal object TarHeader {
    const val BLOCK_SIZE = 512

    /** Sum of all bytes, with spaces in the place of the checksum. */
    fun checksum(header: ByteArray): Int {
        var sum = 8 * ' '.code
        for (i in 0 until BLOCK_SIZE) if (i !in 0x94 until 0x9C) sum += header.u8(i)
        return sum
    }

    /** A number written with the digits 0 to 7. Null when the place holds something else. */
    fun octal(header: ByteArray, offset: Int, count: Int): Long? {
        var value = 0L
        var any = false
        for (i in offset until offset + count) {
            val sign = header.u8(i)
            if (sign in '0'.code..'7'.code) {
                value = value * 8 + sign - '0'.code
                any = true
            } else if (sign == 0 || sign == ' '.code) {
                if (any) break
            } else {
                return null
            }
        }
        return if (any) value else null
    }

    /** A wrong checksum alone does not matter, but without the word "ustar" as well this is no entry of an archive. */
    fun isValid(header: ByteArray): Boolean = octal(header, 0x94, 8) == checksum(header).toLong() || header.hasAt(0x101, "ustar")

    /** The size of an entry together with the bytes that fill up its last block. */
    fun padded(size: Long): Long = (size + BLOCK_SIZE - 1) / BLOCK_SIZE * BLOCK_SIZE
}

/** Extracts plain TAR archives. */
internal object TarArchive {
    private const val LONG_NAME = 'L'.code
    private const val FOLDER = '5'.code
    private val files = setOf(0, '0'.code, '7'.code)
    private const val MAX_NAME = 4096

    /** The year 1981 in seconds. Older times only stand for missing ones. */
    private const val FIRST_TIME = 347_155_200L

    /**
     * Extracts all files. Entries that point outside of the target folder are refused.
     * @param name Name of the archive for messages.
     * @return Number of extracted files.
     */
    fun extract(archive: RandomSource, name: String, folder: StorageFolder, operation: Operation): Int {
        operation.begin(t("Opening {0}", name))
        val writer = FolderWriter(folder)
        var count = 0
        var position = 0L
        var longName: String? = null
        while (position + TarHeader.BLOCK_SIZE <= archive.size) {
            operation.throwIfCancelled()
            val header = archive.readAt(position, TarHeader.BLOCK_SIZE)
            if (header[0].toInt() == 0) break
            // Large sizes are stored as number with the highest bit set.
            val size = if (header.u8(0x7C) and 0x80 != 0) header.i64be(0x80) else TarHeader.octal(header, 0x7C, 12) ?: -1
            if (!TarHeader.isValid(header)) throw if (position == 0L) UserException(t("{0} is not a readable archive.", name)) else damaged(name)
            val start = position + TarHeader.BLOCK_SIZE
            if (size < 0 || size > archive.size - start) throw damaged(name)
            val type = header.u8(0x9C)
            if (type == LONG_NAME) {
                if (size > MAX_NAME) throw damaged(name)
                longName = archive.readAt(start, size.toInt()).zeroTerminated(0, size.toInt())
            } else {
                val path = longName ?: pathOf(header)
                longName = null
                if (type == FOLDER || type in files && path.endsWith('/')) {
                    writer.folder(path)
                } else if (type in files && path.isNotEmpty()) {
                    operation.report(start, archive.size, t("Extracting {0}", path.substringAfterLast('/')))
                    val file = writer.write(path) { archive.copyTo(it, operation, start, size, start, archive.size) }
                    TarHeader.octal(header, 0x88, 12)?.takeIf { it >= FIRST_TIME }?.let { file.setModified(it * 1000) }
                    count++
                }
            }
            position = start + TarHeader.padded(size)
        }
        operation.report(1, 1)
        return count
    }

    private fun pathOf(header: ByteArray): String {
        val name = header.zeroTerminated(0, 100)
        // Only the POSIX form has the start of long paths in a place of its own.
        val prefix = if (header.hasAt(0x101, "ustar\u0000")) header.zeroTerminated(0x159, 155) else ""
        return if (prefix.isEmpty()) name else "$prefix/$name"
    }

    private fun damaged(name: String) = FormatException(t("{0} is damaged or uses an unknown compression method.", name))
}
