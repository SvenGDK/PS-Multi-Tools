// Ported from LibOrbisPkg, Copyright (c) 2018-2020 Maxton. License: LGPL-3.0
// Ported from LibProsperoPkg - A library for building and inspecting PS5 packages.
// Copyright (C) 2026 SvenGDK. License: GPL-3.0
package com.psmultitools.core.extract

import com.psmultitools.core.io.Operation
import com.psmultitools.core.io.RandomSource
import com.psmultitools.core.io.RandomTarget
import com.psmultitools.core.io.i32be
import com.psmultitools.core.io.readAt
import com.psmultitools.core.io.readFully
import com.psmultitools.core.io.u32be
import com.psmultitools.core.io.zeroTerminated
import java.io.EOFException

/**
 * A metadata file in the container of a package.
 * @property offset Place in the file that holds the container.
 * @property row The bytes of the entry in the table of the container. They are a part of its key.
 */
internal class PackageEntry(val id: Long, val name: String, val offset: Long, val size: Long, val isEncrypted: Boolean, val keyIndex: Int, val row: ByteArray) {
    /** True for a table or key of the container itself. */
    val isTable: Boolean get() = name.startsWith('.')

    /** Size in the file. Encrypted data has whole blocks of 16 bytes. */
    private val storedSize: Long get() = if (isEncrypted) (size + 15) / 16 * 16 else size

    fun fitsInto(file: RandomSource): Boolean = storedSize <= file.size - offset

    /** Writes the content of the entry. Without the [key] of the package the bytes stay as they are stored. */
    fun copyTo(target: RandomTarget, file: RandomSource, key: ByteArray?, hash: Hash, operation: Operation) =
        readParts(file, key, hash) { position, data, count ->
            operation.throwIfCancelled()
            target.write(position, data, 0, count)
        }

    /** The content of a small entry. */
    fun read(file: RandomSource, key: ByteArray? = null, hash: Hash = PackageKeys.SHA256): ByteArray {
        if (!fitsInto(file) || size > MOST_IN_MEMORY) throw EOFException()
        val result = ByteArray(size.toInt())
        readParts(file, key, hash) { position, data, count -> System.arraycopy(data, 0, result, position.toInt(), count) }
        return result
    }

    private inline fun readParts(file: RandomSource, key: ByteArray?, noinline hash: Hash, write: (position: Long, data: ByteArray, count: Int) -> Unit) {
        val cipher = if (key == null) null else PackageKeys.cipherOf(row, key, hash)
        val total = if (cipher == null) size else storedSize
        val stored = ByteArray(minOf(total, AT_ONCE).toInt())
        val plain = if (cipher == null) stored else ByteArray(stored.size)
        var done = 0L
        while (done < total) {
            val count = minOf(stored.size.toLong(), total - done).toInt()
            file.readFully(offset + done, stored, 0, count)
            cipher?.update(stored, 0, count, plain, 0)
            write(done, plain, minOf(count.toLong(), size - done).toInt())
            done += count
        }
    }

    companion object {
        /** Size of an entry in the table of the container. */
        const val ROW_SIZE = 32

        // Entries that every container has.
        const val KEYS = 0x10L
        const val IMAGE_KEY = 0x20L
        const val NAMES = 0x200L
        const val PARAM_SFO = 0x1000L

        private const val AT_ONCE = 1L shl 20
        private const val MOST_IN_MEMORY = 256L shl 20
        private const val MOST_NAMES = 16L shl 20

        /**
         * Reads the table of a container.
         * @param start Place of the container in the file. All places in the table count from there.
         */
        fun readTable(file: RandomSource, start: Long, table: Long, count: Int, isPs4: Boolean): List<PackageEntry> {
            val rows = file.readAt(start + table, count * ROW_SIZE)
            val names = (rows.indices step ROW_SIZE).firstOrNull { rows.u32be(it) == NAMES }?.let { readNames(file, start + rows.u32be(it + 16), rows.u32be(it + 20), isPs4) } ?: ByteArray(0)
            return (rows.indices step ROW_SIZE).map { at ->
                val id = rows.u32be(at)
                val place = rows.i32be(at + 4)
                // Place 0 is the first name of the list, but also the value of all entries without a name.
                val stored = if (place > 0 || isPs4 && place == 0 && id == PARAM_SFO) names.zeroTerminated(place, minOf(names.size, 256), Charsets.US_ASCII) else ""
                // The last bytes of a row have no meaning. They count as zeros.
                val row = rows.copyOfRange(at, at + 24).copyOf(ROW_SIZE)
                PackageEntry(id, nameOf(id, stored, isPs4), start + row.u32be(16), row.u32be(20), row.i32be(8) < 0, row.i32be(12) ushr 12 and 15, row)
            }
        }

        private fun readNames(file: RandomSource, place: Long, size: Long, isPs4: Boolean): ByteArray {
            if (size < MOST_NAMES && size <= file.size - place) return file.readAt(place, size.toInt())
            // Most names are known without the list, but a PS5 package without it is not complete.
            if (isPs4) return ByteArray(0)
            throw EOFException()
        }

        private fun nameOf(id: Long, stored: String, isPs4: Boolean): String {
            if (stored.isNotEmpty() && stored.none { it.isISOControl() }) return stored.replace('\\', '/')
            val number = id.toString(16).padStart(4, '0')
            return if (isPs4) EntryNames.ofPs4(id) ?: "entry_$number.bin" else EntryNames.ofPs5(id) ?: ".entry_$number"
        }
    }
}
