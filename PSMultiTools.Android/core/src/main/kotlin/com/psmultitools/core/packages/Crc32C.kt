// Ported from LibProsperoPkg - A library for building and inspecting PS5 packages.
// Copyright (C) 2026 SvenGDK
// License: GNU General Public License, version 3
package com.psmultitools.core.packages

import com.psmultitools.core.io.i32le

/** The checksum CRC-32C (Castagnoli) of playgo-chunk.crc and of disc backups. Android 8 has none. The checksum of "123456789" is 0xE3069283. */
internal object Crc32C {
    /** The polynomial 0x1EDC6F41 with its bits in the other order. */
    private const val POLYNOMIAL = 0x82F63B78.toInt()

    /** Eight tables, so eight bytes go into the checksum at once. */
    private val tables = Array(8) { IntArray(256) }.also { tables ->
        for (i in 0 until 256) {
            var value = i
            repeat(8) { value = if (value and 1 != 0) (value ushr 1) xor POLYNOMIAL else value ushr 1 }
            tables[0][i] = value
        }
        for (table in 1 until 8) for (i in 0 until 256) {
            val before = tables[table - 1][i]
            tables[table][i] = (before ushr 8) xor tables[0][before and 0xFF]
        }
    }

    fun of(data: ByteArray, offset: Int = 0, count: Int = data.size - offset): Int {
        val (t0, t1, t2, t3) = tables
        val t4 = tables[4]
        val t5 = tables[5]
        val t6 = tables[6]
        val t7 = tables[7]
        var crc = -1
        var at = offset
        val end = offset + count
        while (end - at >= 8) {
            val low = data.i32le(at) xor crc
            val high = data.i32le(at + 4)
            crc = t7[low and 0xFF] xor t6[(low ushr 8) and 0xFF] xor t5[(low ushr 16) and 0xFF] xor t4[low ushr 24] xor
                t3[high and 0xFF] xor t2[(high ushr 8) and 0xFF] xor t1[(high ushr 16) and 0xFF] xor t0[high ushr 24]
            at += 8
        }
        while (at < end) crc = (crc ushr 8) xor t0[(crc xor data[at++].toInt()) and 0xFF]
        return crc.inv()
    }
}
