// Ported from LibProsperoPkg - A library for building and inspecting PS5 packages.
// Copyright (C) 2026 SvenGDK
// License: GNU General Public License, version 3
package com.psmultitools.core.builder

import com.psmultitools.core.io.putI32le
import com.psmultitools.core.io.putI64le

/**
 * Writes naps_pkg_layout.dat, the table with the place of every block of the inner image. The image itself has only the bare packed blocks, so nothing in it
 * can be read without this table.
 *
 *     header    16 bytes  number of starts - 1 (24 bits), 2 = Kraken (2), number of keys - 1 (2), number of patterns (4), number of units of 256 KB (24);
 *                         number of 64 KB blocks of the packed image (24), number of records - 2 (24)
 *     blocks     8 each   one empty entry for each 64 KB block of the packed image
 *     starts     6 each   place in the plain image (5 bytes) and a mark: 0x40 for gaps and for the end
 *     index     10 each   for 8 units: number of the first record (3 bytes) and 7 distances to it. One entry more than needed when the number of units is a
 *                         multiple of 8
 *     records    9 each   on the next multiple of 8
 *
 * A record is a block or a full position:
 *
 *     block      place in the package modulo 256 KB (18 bits), 0 (2), place in the plain image modulo 256 KB (18), packed size of the first
 *                128 KB - 1 (17), kind of both halves (3 + 3), 0
 *     position   end of the block in front of it modulo 256 KB (18), 1 (1), place of the next block in steps of 32 KB, always even (28), key (2), the same
 *                in steps of 128 KB, always even (24)
 *
 * The packed size of a block follows from the place of the next one. Every 16th record is a position. The table ends with a position and one more record.
 */
internal object BlockTableWriter {
    const val FILE_NAME = "naps_pkg_layout.dat"

    private const val HEADER_SIZE = 16
    private const val START_SIZE = 6
    private const val UNITS_PER_GROUP = 8
    private const val GROUP_SIZE = 10
    private const val RECORD_SIZE = 9
    private const val UNUSED = 0x40
    private const val UNIT_SIZE = ImageLayout.UNIT_SIZE
    private const val UNIT_MASK = UNIT_SIZE - 1L
    private const val POSITION = 1L shl 18

    /**
     * Builds the table. All blocks of the layout have to be packed.
     * @param imageBlocks Number of 64 KB blocks of the packed image.
     */
    fun write(layout: ImageLayout, imageBlocks: Int): ByteArray {
        val units = ((layout.end + UNIT_SIZE - 1) / UNIT_SIZE).toInt()
        val starts = layout.starts.size
        val startsAt = HEADER_SIZE + imageBlocks * 8
        val indexAt = startsAt + starts * START_SIZE
        val recordsAt = (indexAt + (units / UNITS_PER_GROUP + 1) * GROUP_SIZE + 7) and 7.inv()
        val table = ByteArray((recordsAt + (layout.records + 2) * RECORD_SIZE + 14) and 7.inv())
        table.putI64le(0, (starts - 1).toLong() or (2L shl 24) or (units.toLong() shl 32))
        table.putI64le(8, imageBlocks.toLong() or (layout.records.toLong() shl 24))
        for (i in 0 until starts) {
            val entry = startsAt + i * START_SIZE
            table.putI32le(entry, layout.starts[i].toInt())
            table[entry + 4] = (layout.starts[i] shr 32).toByte()
            table[entry + 5] = if (layout.isUnused(i)) UNUSED.toByte() else 0
        }

        var record = 0

        fun put(bits: Long) = table.putI64le(recordsAt + record++ * RECORD_SIZE, bits)

        fun putPosition(previousEnd: Long, block: Long, place: Long) {
            table[recordsAt + record * RECORD_SIZE + 8] = (place * 2 shr 15).toByte()
            put((previousEnd and UNIT_MASK) or POSITION or (block * 2 shl 19) or (place * 2 shl 49))
        }

        // The first record of every unit. Units behind the last block have the number of the last record.
        val first = IntArray((units / UNITS_PER_GROUP + 1) * UNITS_PER_GROUP) { layout.records + 1 }
        var unit = 0
        var end = 0L
        for (block in layout.blocks) {
            if (block.hasPosition) putPosition(end, block.offset / FileSystem.BLOCK_SIZE, block.offset / UNIT_SIZE)
            while (unit.toLong() * UNIT_SIZE <= block.start) first[unit++] = record
            // The mark for stored halves is not written. It follows from the sizes.
            put(
                (block.offset and UNIT_MASK) or (block.start and UNIT_MASK shl 20) or ((block.firstPackedSize - 1).toLong() shl 38) or
                    ((block.kinds and 7).toLong() shl 55) or ((block.kinds shr 4 and 7).toLong() shl 58),
            )
            end = block.offset + block.packedSize
        }
        putPosition(end, 0, end / UNIT_SIZE)
        put((end and UNIT_MASK) or (1L shl 19) or (layout.end and UNIT_MASK shl 20))

        for (group in 0 until first.size / UNITS_PER_GROUP) {
            val entry = indexAt + group * GROUP_SIZE
            val start = first[group * UNITS_PER_GROUP]
            table[entry] = start.toByte()
            table[entry + 1] = (start shr 8).toByte()
            table[entry + 2] = (start shr 16).toByte()
            for (i in 1 until UNITS_PER_GROUP) table[entry + 2 + i] = (first[group * UNITS_PER_GROUP + i] - start).toByte()
        }
        return table
    }
}
