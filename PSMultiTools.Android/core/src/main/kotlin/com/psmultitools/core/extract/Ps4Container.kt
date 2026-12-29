// Ported from LibOrbisPkg, Copyright (c) 2018-2020 Maxton. License: LGPL-3.0
package com.psmultitools.core.extract

import com.psmultitools.core.io.RandomSource
import com.psmultitools.core.io.UserException
import com.psmultitools.core.io.i32be
import com.psmultitools.core.io.i64be
import com.psmultitools.core.io.readAt
import com.psmultitools.core.io.u32be
import com.psmultitools.core.io.zeroTerminated
import com.psmultitools.core.text.t
import java.io.EOFException

/** The header and the metadata files of a PS4 package. */
internal class Ps4Container private constructor(head: ByteArray, val entries: List<PackageEntry>) {
    val contentId: String = contentIdOf(head)

    /** False for packages that Sony finished. */
    val isFake: Boolean = head.i32be(0x04) >= 0
    val imageOffset: Long = head.i64be(0x410)
    val imageSize: Long = head.i64be(0x418)

    /** Images of newer packages mix the key with the seed once more. */
    val hasNewKeys: Boolean = head.i64be(0x408) and 0x2000000000000000 != 0L

    /** Size of the package as its header states it. */
    val size: Long = head.i64be(0x430)

    fun find(id: Long): PackageEntry? = entries.firstOrNull { it.id == id }

    companion object {
        private const val MAGIC = 0x7F434E54
        private const val SMALLEST = 0x1000
        private const val MOST_ENTRIES = 1L shl 14

        /** The PS5 uses the same container, with other types of content. */
        private const val FIRST_PS5_TYPE = 0x20L

        private fun contentIdOf(head: ByteArray) = head.zeroTerminated(0x40, 0x30, Charsets.US_ASCII)

        /** @param name Name of the file for messages. */
        fun read(file: RandomSource, name: String): Ps4Container {
            if (file.size < SMALLEST) throw UserException(t("{0} is not a PS4 package.", name))
            val head = file.readAt(0, SMALLEST)
            if (head.i32be(0) != MAGIC) throw UserException(t("{0} is not a PS4 package.", name))
            if (head.u32be(0x74) >= FIRST_PS5_TYPE) throw UserException(t("{0} is a PS5 package.", name))
            val count = head.u32be(0x10)
            val table = head.u32be(0x18)
            try {
                if (count > MOST_ENTRIES || table + count * PackageEntry.ROW_SIZE > file.size) throw EOFException()
                return Ps4Container(head, PackageEntry.readTable(file, 0, table, count.toInt(), isPs4 = true))
            } catch (error: EOFException) {
                throw UserException(t("{0} is damaged or incomplete.", name), error)
            }
        }
    }
}
