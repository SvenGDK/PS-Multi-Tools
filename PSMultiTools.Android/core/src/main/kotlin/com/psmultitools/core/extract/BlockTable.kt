// Reads naps_pkg_layout.dat, the table with the place of every block of the inner image of a PS5 package.
//
// Ported from LibProsperoPkg - A library for building and inspecting PS5 packages.
// Copyright (C) 2026 SvenGDK. License: GPL-3.0
//
// All values are little-endian:
//   header    16 bytes  number of starts - 1 (24 bits), 2 = Kraken (2), number of keys - 1 (2),
//                       number of patterns (4), number of units of 256 KB (24);
//                       number of 64 KB blocks of the packed image (24), number of records - 2 (24)
//   blocks     8 each   one empty entry for each 64 KB block of the packed image
//   patterns   8 each   orders of bytes, see ByteOrders
//   starts     6 each   place in the image without compression (5 bytes) and a mark: 0x40 for gaps and for the end.
//                       One for every file with content and every gap, then the empty area, the tables
//                       of the file system and the end of the image. Images without data have only the last two
//   index     10 each   for 8 units: number of the first record (3 bytes) and 7 distances to it.
//                       One entry more than needed when the number of units is a multiple of 8
//   records    9 each   on the next multiple of 8
//
// A record is a block or a full position:
//   block      place in the package modulo 256 KB (18 bits), 0 (2), place in the image without compression modulo
//              256 KB (18), packed size of the first 128 KB - 1 (17), kind of both halves (3 + 3), 0 (7),
//              number of the pattern (4) or 0
//   position   end of the block in front of it modulo 256 KB (18), 1 (1), place of the next block in
//              steps of 32 KB, always even (28), key (2), the same in steps of 128 KB, always even (24)
// The packed size of a block follows from the place of the next one. The table ends with a position and one more record.
package com.psmultitools.core.extract

import com.psmultitools.core.io.RandomSource
import com.psmultitools.core.io.i64le
import com.psmultitools.core.io.readAt
import com.psmultitools.core.io.u32le
import com.psmultitools.core.io.u8
import com.psmultitools.core.text.mark
import com.psmultitools.core.text.t

/**
 * The blocks of an inner image in the order of their place in the image without compression. A block has up to 256 KB.
 * @property tablesStart Place of the tables of the file system in the image without compression.
 * @property imageSize Size of the image without compression.
 * @property isOld True for a table of LibProsperoPkg up to version 2.6.0. These tables do not tell how the halves of a block are packed, and they
 * have no blocks for packed files over 256 KB.
 */
internal class BlockTable private constructor(private val blocks: Blocks, val tablesStart: Long, val imageSize: Long, val isOld: Boolean) {
    /** Numbers stand in arrays, because a large game has about a million blocks. */
    private class Blocks(capacity: Int) {
        var count = 0
            private set
        var places = LongArray(capacity)
            private set
        var packedSizes = IntArray(capacity)
            private set
        var bits = LongArray(capacity)
            private set
        var patterns = ByteArray(capacity)
            private set
        var starts = LongArray(capacity)
            private set
        var sizes = IntArray(capacity)
            private set

        fun add(place: Long, packedSize: Int, record: Long, pattern: Byte, start: Long = 0, size: Int = 0) {
            if (count == places.size) grow(maxOf(16, count * 2))
            places[count] = place
            packedSizes[count] = packedSize
            bits[count] = record
            patterns[count] = pattern
            starts[count] = start
            sizes[count] = size
            count++
        }

        private fun grow(capacity: Int) {
            places = places.copyOf(capacity)
            packedSizes = packedSizes.copyOf(capacity)
            bits = bits.copyOf(capacity)
            patterns = patterns.copyOf(capacity)
            starts = starts.copyOf(capacity)
            sizes = sizes.copyOf(capacity)
        }

        fun placeInUnit(number: Int): Long = bits[number] ushr 20 and UNIT_MASK
        fun firstPackedSize(number: Int): Int = (bits[number] ushr 38 and 0x1FFFF).toInt() + 1
        fun firstKind(number: Int): Int = (bits[number] ushr 55 and 7).toInt()
        fun secondKind(number: Int): Int = (bits[number] ushr 58 and 7).toInt()
    }

    val count: Int get() = blocks.count

    /** Place in the packed image. */
    fun place(number: Int): Long = blocks.places[number]

    /** The block is stored as it is when this is its [size]. */
    fun packedSize(number: Int): Int = blocks.packedSizes[number]

    /** Place in the image without compression. */
    fun start(number: Int): Long = blocks.starts[number]

    fun size(number: Int): Int = blocks.sizes[number]

    /** Packed size of the first 128 KB. */
    fun firstPackedSize(number: Int): Int = blocks.firstPackedSize(number)

    /** The order of the bytes, see [ByteOrders]. */
    fun pattern(number: Int): Int = blocks.patterns[number].toInt()

    /** How both halves are packed, see [KrakenDecoder]. */
    fun flags(number: Int): Int = flagsOf(blocks.firstKind(number)) or (flagsOf(blocks.secondKind(number)) shl 4)

    /** The first bit of a kind tells that the half starts new. The others are the ones of the decoder. */
    private fun flagsOf(kind: Int): Int = (kind ushr 1) or (kind and 1 shl 2)

    /** Number of the block that has a byte or starts behind it, [count] when there is none. */
    fun find(position: Long): Int {
        var low = 0
        var high = count - 1
        while (low <= high) {
            val middle = (low + high) ushr 1
            if (blocks.starts[middle] + blocks.sizes[middle] <= position) low = middle + 1 else high = middle - 1
        }
        return low
    }

    /** True when blocks that follow each other have exactly these bytes, and nothing else. */
    fun hasPart(start: Long, size: Long): Boolean {
        var number = find(start)
        var position = start
        while (position < start + size && number < count && blocks.starts[number] == position && isReadable(number)) position += blocks.sizes[number++]
        return position == start + size
    }

    /** Some old tables have the packed size of the complete block in place of the one of its first half, so the place of the second half is not known. */
    private fun isReadable(number: Int): Boolean {
        val size = blocks.sizes[number]
        return !isOld || blocks.packedSizes[number] == size || size <= KrakenDecoder.HALF_SIZE || blocks.firstPackedSize(number) < blocks.packedSizes[number]
    }

    /** The bytes of a table from [start] on, with its patterns, starts and records. */
    private class Reader(file: RandomSource) {
        private val head = if (file.size < HEADER_SIZE) throw damaged(t(mark("LibProsperoPkg", "it is too short"))) else file.readAt(0, HEADER_SIZE)
        private val first = head.i64le(0)
        private val second = head.i64le(8)
        private val starts = (first and 0xFFFFFF).toInt() + 1
        private val patterns = (first ushr 28).toInt() and 15
        private val units = (first ushr 32).toInt() and 0xFFFFFF
        private val records = (second ushr 24 and 0xFFFFFF).toInt() + 2

        // The empty entries in front of the patterns are not needed. All other places count from there.
        private val patternsAt = HEADER_SIZE + (second and 0xFFFFFF) * 8
        private val startsAt = patterns * PATTERN_SIZE
        private val indexAt = startsAt + starts * START_SIZE
        private val indexEnd = indexAt + (units / UNITS_PER_GROUP + 1) * GROUP_SIZE

        /** The records start at a multiple of 8, which the header and the empty entries do not change. */
        private val recordsAt = (indexEnd + 7) and 7.inv()
        private val data: ByteArray

        /** Up to version 2.6.0 the library wrote six more bytes in front of the records and did not round up. */
        private val oldRecordsAt = indexEnd + START_SIZE
        private val places = LongArray(if (starts > MOST_PARTS) 0 else starts)

        init {
            if (starts < 2 || starts > MOST_PARTS || records > MOST_PARTS || patternsAt + recordsAt > file.size) throw damaged(t(mark("LibProsperoPkg", "its header does not fit to its size")))
            data = file.readAt(patternsAt, minOf(file.size - patternsAt, maxOf(recordsAt, oldRecordsAt) + records.toLong() * RECORD_SIZE).toInt())
            for (i in places.indices) {
                places[i] = data.u32le(startsAt + i * START_SIZE) or (data.u8(startsAt + i * START_SIZE + 4).toLong() shl 32)
                if (i > 0 && places[i] < places[i - 1]) throw damaged(t(mark("LibProsperoPkg", "the starts of its files are not in order")))
            }
        }

        fun read(): BlockTable {
            val exact = readRecords(recordsAt)?.takeIf { placeBlocks(it) }
            val blocks = exact ?: readRecords(oldRecordsAt)?.let { placeOldBlocks(it) } ?: throw damaged(t(mark("LibProsperoPkg", "its records do not fit to its files")))
            for (i in 0 until blocks.count) {
                val pattern = blocks.patterns[i].toInt()
                if (pattern != 0 && !isKnown(pattern)) throw damaged(t(mark("LibProsperoPkg", "it has blocks with the unknown pattern {0}"), pattern))
            }
            return BlockTable(blocks, places[starts - 2], places[starts - 1], isOld = exact == null)
        }

        /** True when a pattern is in the table and is the one that is known by this number. */
        private fun isKnown(pattern: Int): Boolean {
            if (pattern > patterns || !ByteOrders.isKnown(pattern)) return false
            val parts = ByteOrders.partsOf(pattern)
            return (0 until PATTERN_SIZE).all { data.u8((pattern - 1) * PATTERN_SIZE + it) == (parts.getOrNull(it) ?: 0) }
        }

        /** The records of all blocks, or null when there is no list of records at this place. */
        private fun readRecords(at: Int): Blocks? {
            // The list starts with the position 0 and ends with a record that has only one bit besides two places.
            if (at + records.toLong() * RECORD_SIZE > data.size || data.i64le(at) and 0x7FFFFFFFFFFF != POSITION_BIT) return null
            if (data.i64le(at + (records - 1) * RECORD_SIZE) ushr 18 and 3 != 2L) return null

            val blocks = Blocks(records)
            var place = 0L
            for (i in 0 until records - 1) {
                val bits = data.i64le(at + i * RECORD_SIZE)
                val next = data.i64le(at + (i + 1) * RECORD_SIZE)
                if (bits and POSITION_BIT != 0L) {
                    // The position is a multiple of 64 KB. The place inside of it is in the next record.
                    place = (bits ushr 19 and 0xFFFFFFE shl 15) or (next and 0xFFFF)
                    continue
                }
                var packedSize = (next - bits and UNIT_MASK).toInt()
                if (packedSize == 0) packedSize = UNIT_SIZE
                blocks.add(place, packedSize, bits, (data.u8(at + i * RECORD_SIZE + 8) ushr 4).toByte())
                place += packedSize
            }
            return blocks
        }

        /** Cuts every part of the image into blocks. Returns false when the records do not fit to them. */
        private fun placeBlocks(blocks: Blocks): Boolean {
            var number = 0
            for (i in 0 until starts - 1) {
                // Gaps have no blocks.
                if (data.u8(startsAt + i * START_SIZE + 5) == UNUSED) continue
                var at = places[i]
                while (at < places[i + 1]) {
                    if (number == blocks.count) return false
                    val size = minOf(UNIT_SIZE.toLong(), places[i + 1] - at).toInt()
                    if (blocks.placeInUnit(number) != at and UNIT_MASK || blocks.packedSizes[number] > size) return false
                    blocks.starts[number] = at
                    blocks.sizes[number] = size
                    number++
                    at += UNIT_SIZE
                }
            }
            return number == blocks.count
        }

        /**
         * The blocks of an old table. Modules have a record for every 256 KB, all other files have only one. The blocks of larger files are only
         * known when the next record shows that nothing in them is packed. They are left out otherwise.
         */
        private fun placeOldBlocks(records: Blocks): Blocks? {
            val tables = places[starts - 2]
            val end = places[starts - 1]
            val tableBlocks = (end - tables + UNIT_SIZE - 1) / UNIT_SIZE
            if (tableBlocks <= 0 || records.count < tableBlocks) return null

            val blocks = Blocks(records.count)
            var next = 0
            for (i in 0 until starts - 3) {
                val at = places[i]
                val size = places[i + 1] - at
                if (size == 0L) {
                    // Empty files have a record here, too.
                    next++
                    continue
                }
                if (next + 1 >= records.count) return null
                val isSplit = size > UNIT_SIZE && records.packedSizes[next] == UNIT_SIZE && records.firstKind(next) == INDEPENDENT && records.secondKind(next) == INDEPENDENT
                val count = if (isSplit) (size + UNIT_SIZE - 1) / UNIT_SIZE else 1
                if (next + count >= records.count) return null

                val place = records.places[next]
                if (size <= UNIT_SIZE) {
                    blocks.add(place, minOf(records.packedSizes[next].toLong(), size).toInt(), records.bits[next], records.patterns[next], at, size.toInt())
                } else if (isSplit || records.places[next + 1] - place >= size) {
                    if (blocks.count + size / UNIT_SIZE > MOST_PARTS) return null
                    for (done in 0 until size step UNIT_SIZE.toLong()) {
                        val part = minOf(UNIT_SIZE.toLong(), size - done).toInt()
                        blocks.add(place + done, part, 0, 0, at + done, part)
                    }
                }
                next += count.toInt()
            }

            // The tables are the last blocks. Between them and the files are only blocks of the empty area.
            for (i in 0 until tableBlocks.toInt()) {
                val at = tables + i.toLong() * UNIT_SIZE
                val number = records.count - tableBlocks.toInt() + i
                blocks.add(records.places[number], records.packedSizes[number], records.bits[number], records.patterns[number], at, minOf(UNIT_SIZE.toLong(), end - at).toInt())
            }
            return blocks
        }
    }

    companion object {
        /** Name of the table in the outer image. */
        const val FILE_NAME = "naps_pkg_layout.dat"

        private const val UNIT_SIZE = KrakenDecoder.BLOCK_SIZE
        private const val UNIT_MASK = UNIT_SIZE - 1L
        private const val HEADER_SIZE = 16
        private const val PATTERN_SIZE = 8
        private const val START_SIZE = 6
        private const val UNITS_PER_GROUP = 8
        private const val GROUP_SIZE = 10
        private const val RECORD_SIZE = 9
        private const val UNUSED = 0x40
        private const val POSITION_BIT = 1L shl 18

        /** The kind of a half that is a single array. */
        private const val INDEPENDENT = 1

        /** More files or blocks than any game has. A damaged number does not take all the memory this way. */
        private const val MOST_PARTS = 1 shl 22

        /** Reads a table. Tables of older versions of LibProsperoPkg are understood, too. */
        fun read(file: RandomSource): BlockTable = Reader(file).read()

        private fun damaged(reason: String) = DamagedImageException(t(mark("LibProsperoPkg", "The block table ({0}) cannot be read: {1}."), FILE_NAME, reason))
    }
}
