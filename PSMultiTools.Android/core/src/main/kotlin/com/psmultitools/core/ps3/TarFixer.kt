package com.psmultitools.core.ps3

import com.psmultitools.core.Outcome
import com.psmultitools.core.io.Operation
import com.psmultitools.core.io.RandomSource
import com.psmultitools.core.io.StorageFile
import com.psmultitools.core.io.StorageFolder
import com.psmultitools.core.io.UserException
import com.psmultitools.core.io.copyTo
import com.psmultitools.core.io.hasAt
import com.psmultitools.core.io.readAt
import com.psmultitools.core.io.uniqueName
import com.psmultitools.core.io.write
import com.psmultitools.core.io.zeroTerminated
import com.psmultitools.core.text.t

/**
 * Gives the entries of a TAR archive the owner and the checksums that PS3 firmware archives have, so the archive can go back into a firmware file.
 *
 * The owner depends on the version of the firmware. The first entry that still has one of Sony tells which one the archive needs. Without such an entry it is the one of firmware 3.55.
 * The rights and times stay. They differ inside the archives of Sony, too.
 */
object TarFixer {
    private val firmware355 = ByteArray(TarHeader.BLOCK_SIZE).also {
        put(it, 0x6C, "0001752\u00000001274")
        put(it, 0x101, "ustar  ")
        put(it, 0x109, "pup_tool")
        put(it, 0x129, "psnes")
    }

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
        val headers = archive.open().use { readHeaders(it, operation) }
        if (headers.isEmpty()) throw UserException(t("{0} is not a TAR archive.", archive.name))
        val model = headers.map { it.second }.firstOrNull(::hasOwnerOfSony) ?: firmware355
        return archive.edit().use { file ->
            headers.map { (position, header) ->
                operation.throwIfCancelled()
                val name = header.zeroTerminated(0, 100)
                val before = ownerOf(header)
                fixHeader(header, model)
                file.write(position, header)
                val after = ownerOf(header)
                operation.log(if (before == after) name else t("{0}: {1} becomes {2}", name, before, after))
                name
            }
        }
    }

    /** All headers and their positions. They are checked before the first one is changed. */
    private fun readHeaders(file: RandomSource, operation: Operation): List<Pair<Long, ByteArray>> {
        val headers = ArrayList<Pair<Long, ByteArray>>()
        var position = 0L
        while (position + TarHeader.BLOCK_SIZE <= file.size) {
            operation.report(position, file.size, t("Reading the archive"))
            val header = file.readAt(position, TarHeader.BLOCK_SIZE)
            if (header[0].toInt() == 0) break
            val size = TarHeader.octal(header, 0x7C, 12)
            if (size == null || !TarHeader.isValid(header)) {
                if (headers.isEmpty()) return headers
                throw UserException(t("The archive is damaged: there is no valid entry at position {0}. Nothing was changed.", position))
            }
            headers += position to header
            position += TarHeader.BLOCK_SIZE + TarHeader.padded(size)
        }
        return headers
    }

    /** @param model A header with the owner that all entries get. */
    private fun fixHeader(header: ByteArray, model: ByteArray) {
        // The IDs of user and group. Further behind follow the word "ustar", the names of both and the number of the device.
        model.copyInto(header, 0x6C, 0x6C, 0x7C)
        model.copyInto(header, 0x101, 0x101, 0x159)
        put(header, 0x94, TarHeader.checksum(header).toString(8).padStart(6, '0') + "\u0000 ")
    }

    private fun put(header: ByteArray, offset: Int, text: String) {
        text.toByteArray(Charsets.ISO_8859_1).copyInto(header, offset)
    }

    /** True for an owner from an archive of Sony. */
    private fun hasOwnerOfSony(header: ByteArray): Boolean {
        if (!header.hasAt(0x101, "ustar  \u0000")) return false
        val user = header.zeroTerminated(0x109, 32)
        val userId = TarHeader.octal(header, 0x6C, 8)
        val group = header.zeroTerminated(0x129, 32)
        val groupId = TarHeader.octal(header, 0x74, 8)
        // Firmware 3.42, 3.55 and later. Older programs wrote the rights 0644 (420) in the place of the user ID.
        if (group == "psnes" && groupId == 700L) return userId != null && userId != 420L
        // All other versions, vsh.tar of every version, and the archives inside of firmware 4.46. Their rights also tell what an entry is, which the programs of today leave out.
        val rights = TarHeader.octal(header, 0x64, 8) ?: 0
        return rights >= 0x4000 && user == group && userId == groupId && (user == "root" && userId == 0L || user == "tetsu" && userId == 500L)
    }

    private fun ownerOf(header: ByteArray): String = "${header.zeroTerminated(0x109, 32)}(${idOf(header, 0x6C)}):${header.zeroTerminated(0x129, 32)}(${idOf(header, 0x74)})"

    private fun idOf(header: ByteArray, offset: Int): Long = TarHeader.octal(header, offset, 8) ?: 0
}
