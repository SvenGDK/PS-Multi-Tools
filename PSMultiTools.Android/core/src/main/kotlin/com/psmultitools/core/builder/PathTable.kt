// Ported from LibProsperoPkg - A library for building and inspecting PS5 packages.
// Copyright (C) 2026 SvenGDK
// License: GNU General Public License, version 3
package com.psmultitools.core.builder

import com.psmultitools.core.io.putI32le
import com.psmultitools.core.io.putI64le

/**
 * A table of an image with the hash of every path: one has the numbers of the nodes, the other one the sizes of the files. It starts with a header of 64
 * bytes. Behind it are 16 bytes for each path, sorted by the hash.
 */
internal class PathTable {
    private class Row(val hash: Long, val value: Long)

    private val rows = ArrayList<Row>()

    /**
     * Adds a node.
     * @param file Number of the file in the order of the data. Folders have none.
     */
    fun addNode(path: String, node: Int, isFolder: Boolean, isSystem: Boolean, file: Int, isEmpty: Boolean = false) {
        var value = node.toLong() and 0xFFFFFF
        if (isEmpty) value = value or EMPTY
        if (isFolder) value = value or FOLDER
        if (isSystem) value = value or SYSTEM
        rows += Row(hash(path), value or ((if (isFolder) NO_FILE else file.toLong()) shl 40))
    }

    /** Adds the size of a file. */
    fun addSize(path: String, size: Long, file: Int) {
        rows += Row(hash(path), (size and 0xFFFFFFFFFFL) or (file.toLong() shl 40))
    }

    fun toBytes(): ByteArray {
        val table = ByteArray(HEADER_SIZE + rows.size * ROW_SIZE)
        table.putI32le(0x00, 1)
        table.putI32le(0x04, ROW_SIZE)
        table.putI32le(0x08, HEADER_SIZE)
        table.putI32le(0x20, MAGIC)
        table.putI32le(0x2C, rows.size)
        writeSeed(table, 0x30)
        // The hashes have no sign.
        rows.sortBy { it.hash xor Long.MIN_VALUE }
        rows.forEachIndexed { i, row ->
            table.putI64le(HEADER_SIZE + i * ROW_SIZE, row.hash)
            table.putI64le(HEADER_SIZE + i * ROW_SIZE + 8, row.value)
        }
        return table
    }

    companion object {
        /** The mark of tables with hashes: 0x7F and "FLT". */
        const val MAGIC = 0x544C467F

        private const val HEADER_SIZE = 0x40
        private const val ROW_SIZE = 16

        // The start values and the constant of the hash. They are the same for all packages.
        private const val SEED_1 = 0x92CA8AAB26A24F51uL.toLong()
        private const val SEED_2 = 0x09BBB761A41BC44DL
        private const val ROUND = 0x8000000080008081uL.toLong()

        private const val EMPTY = 0x20000000L
        private const val FOLDER = 0x40000000L
        private const val SYSTEM = 0x80000000L
        private const val NO_FILE = 0xFFFFFFL

        /** Writes the 16 bytes that the hashes start with. */
        fun writeSeed(target: ByteArray, place: Int) {
            target.putI64le(place, SEED_1)
            target.putI64le(place + 8, SEED_2)
        }

        /** The hash of a path. Upper and lower case are the same. */
        fun hash(path: String): Long {
            val text = path.uppercase()
            var a = SEED_1
            var b = SEED_1.rotateLeft(11)
            var c = SEED_1.rotateLeft(23)
            var tail = 0L
            if (text.isNotEmpty()) {
                val words = (text.length - 1) shr 3
                for (i in 0 until words) {
                    a = a xor word(text, i * 8, 8)
                    val first = ((c xor b).rotateLeft(5) xor a).rotateRight(11)
                    val second = ((c xor a).rotateLeft(17) xor b).rotateLeft(11)
                    val third = ((b xor a).rotateLeft(1) xor c).rotateRight(5)
                    a = (second.inv() and third) xor first xor ROUND
                    b = (third.inv() and first) xor second
                    c = (first.inv() and second) xor third
                }
                tail = word(text, words * 8, text.length - words * 8)
            }
            val last = tail xor a xor SEED_2
            val first = (c xor b).rotateLeft(5) xor last
            val second = (c xor last).rotateLeft(17) xor b
            val third = (b xor last).rotateLeft(1) xor c
            return (second.rotateLeft(11).inv() and third.rotateRight(5)) xor first.rotateRight(11) xor ROUND
        }

        private fun word(text: String, offset: Int, count: Int): Long {
            var word = 0L
            for (i in 0 until count) word = word or ((text[offset + i].code.toLong() and 0xFF) shl (8 * i))
            return word
        }
    }
}
