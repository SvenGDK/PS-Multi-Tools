package com.psmultitools.core.ps3

import com.psmultitools.core.Outcome
import com.psmultitools.core.io.Operation
import com.psmultitools.core.io.RandomSource
import com.psmultitools.core.io.StorageFile
import com.psmultitools.core.io.StorageFolder
import com.psmultitools.core.io.UserException
import com.psmultitools.core.io.copyTo
import com.psmultitools.core.io.readAt
import com.psmultitools.core.io.uniqueName
import com.psmultitools.core.io.write
import com.psmultitools.core.io.zeroTerminated
import com.psmultitools.core.text.t

/** Gives the entries of a TAR archive the owner and the checksums that PS3 firmware archives have, so the archive can go back into a firmware file. */
object TarFixer {
    /**
     * Changes archives. The files inside stay the same.
     * @param copies Folder for a copy of each archive with .bak at the end of its name, null for no copies.
     */
    fun fix(archives: List<StorageFile>, copies: StorageFolder?, operation: Operation): Outcome {
        var entries = 0
        archives.forEachIndexed { i, archive ->
            val part = operation.part(i.toDouble() / archives.size, (i + 1.0) / archives.size)
            part.begin(t("Fixing {0}", archive.name))
            if (copies != null) {
                val copy = archive.open().use { source ->
                    copies.write(copies.uniqueName(archive.name + ".bak")) { source.copyTo(it, part, status = t("Copying {0}", archive.name)) }
                }
                operation.log(t("Copy: {0}", copy.location))
            }
            operation.log(archive.location)
            val names = fix(archive, part)
            for (name in names) operation.log("  $name")
            entries += names.size
        }
        return Outcome(t(entries, "The header of {0} entry was fixed.", "The headers of {0} entries were fixed.", entries), files = archives)
    }

    /**
     * Changes one archive in place.
     * @return Names of all entries.
     */
    fun fix(archive: StorageFile, operation: Operation): List<String> {
        // Files that are no archives are only read.
        val places = archive.open().use { findHeaders(it, operation) }
        if (places.isEmpty()) throw UserException(t("{0} is not a TAR archive.", archive.name))
        return archive.edit().use { file ->
            places.map { position ->
                operation.throwIfCancelled()
                val header = file.readAt(position, TarHeader.BLOCK_SIZE)
                val name = header.zeroTerminated(0, 100)
                val before = ownerOf(header)
                fixHeader(header)
                file.write(position, header)
                val after = ownerOf(header)
                operation.log(if (before == after) name else t("{0}: {1} becomes {2}", name, before, after))
                name
            }
        }
    }

    /** Positions of all headers. They are checked before the first one is changed. */
    private fun findHeaders(file: RandomSource, operation: Operation): List<Long> {
        val places = ArrayList<Long>()
        var position = 0L
        while (position + TarHeader.BLOCK_SIZE <= file.size) {
            operation.report(position, file.size, t("Reading the archive"))
            val header = file.readAt(position, TarHeader.BLOCK_SIZE)
            if (header[0].toInt() == 0) break
            val size = TarHeader.octal(header, 0x7C, 12)
            if (size == null || !TarHeader.isValid(header)) {
                if (places.isEmpty()) return places
                throw UserException(t("The archive is damaged: there is no valid entry at position {0}. Nothing was changed.", position))
            }
            places += position
            position += TarHeader.BLOCK_SIZE + TarHeader.padded(size)
        }
        return places
    }

    private fun fixHeader(header: ByteArray) {
        put(header, 0x6C, "0000644")
        put(header, 0x74, "0001274")
        put(header, 0x101, "ustar  \u0000")
        put(header, 0x109, "make_pup2", 32)
        put(header, 0x129, "psnes", 32)
        header.fill(0, 0x149, 0x159)
        header.fill(' '.code.toByte(), 0x94, 0x9C)
        val sum = "0" + TarHeader.checksum(header).toString(8)
        put(header, 0x94, sum.take(7) + "\u0000")
    }

    /** @param size Size of the place, which is filled up with zeros. */
    private fun put(header: ByteArray, offset: Int, text: String, size: Int = text.length) {
        header.fill(0, offset, offset + size)
        for (i in text.indices) header[offset + i] = text[i].code.toByte()
    }

    private fun ownerOf(header: ByteArray): String = "${header.zeroTerminated(0x109, 32)}(${idOf(header, 0x6C)}):${header.zeroTerminated(0x129, 32)}(${idOf(header, 0x74)})"

    private fun idOf(header: ByteArray, offset: Int): Long = TarHeader.octal(header, offset, 8) ?: 0
}
