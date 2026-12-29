// Files and images in a PFSC container with Kraken blocks.
//
// Ported from LibProsperoPkg - A library for building and inspecting PS5 packages.
// Copyright (C) 2026 SvenGDK. License: GPL-3.0
package com.psmultitools.core.extract

import com.psmultitools.core.io.RandomSource
import com.psmultitools.core.io.UserException
import com.psmultitools.core.io.i32le
import com.psmultitools.core.io.i64le
import com.psmultitools.core.io.readFully
import com.psmultitools.core.io.readUpTo
import com.psmultitools.core.io.u16le
import com.psmultitools.core.io.u32le
import com.psmultitools.core.text.mark
import com.psmultitools.core.text.t
import java.io.EOFException

/** The decoder and a buffer for one thread. They are large, so all files share them. */
internal class KrakenWork {
    val decoder = KrakenDecoder()
    val block by lazy(LazyThreadSafetyMode.NONE) { ByteArray(KrakenDecoder.BLOCK_SIZE) }
}

/** Reads and decompresses blocks of up to 256 KB. Several threads can use it at the same time. */
internal class KrakenBlocks(private val source: RandomSource, private val works: Pool<KrakenWork>) {
    /**
     * Reads one block.
     * @param firstSize Packed size of the first half.
     * @param flags How the halves are stored, see [KrakenDecoder].
     * @param size Size of the block.
     * @param pattern The order of the bytes, see [ByteOrders].
     * @param decodedSize Size with the zeros at the end that some containers have.
     */
    fun read(place: Long, packedSize: Int, firstSize: Int, flags: Int, target: ByteArray, offset: Int, size: Int, pattern: Int = 0, decodedSize: Int = size): KrakenResult {
        if (pattern == 0 && decodedSize == size && packedSize == size) {
            source.readFully(place, target, offset, size)
            return KrakenResult.Success
        }
        works.use { work ->
            source.readFully(place, work.decoder.packed, 0, packedSize)
            return decode(work, packedSize, firstSize, flags, target, offset, size, pattern, decodedSize)
        }
    }

    /**
     * Reads a block of an old package, which does not tell how the halves are stored.
     * @param isTable True for a part of the file system. It never has differences in place of its literals.
     * @return Null when the bytes do not show for certain how they are stored.
     */
    fun readOld(place: Long, packedSize: Int, firstSize: Int, isTable: Boolean, target: ByteArray, offset: Int, size: Int, pattern: Int): KrakenResult? {
        if (packedSize == size) return read(place, packedSize, firstSize, 0, target, offset, size, pattern)
        works.use { work ->
            source.readFully(place, work.decoder.packed, 0, packedSize)
            val hasTwo = size > KrakenDecoder.HALF_SIZE
            val end = if (hasTwo) firstSize else packedSize
            var first = work.decoder.findFlags(0, end, minOf(size, KrakenDecoder.HALF_SIZE), isFirst = true)
            var second = if (hasTwo) work.decoder.findFlags(end, packedSize, size - KrakenDecoder.HALF_SIZE, isFirst = false) else 0
            if (isTable && first < 0) first = KrakenDecoder.MATCHES
            if (isTable && second < 0) second = KrakenDecoder.MATCHES
            if (first < 0 || second < 0) return null
            return decode(work, packedSize, end, first or (second shl 4), target, offset, size, pattern, size)
        }
    }

    private fun decode(work: KrakenWork, packedSize: Int, firstSize: Int, flags: Int, target: ByteArray, offset: Int, size: Int, pattern: Int, decodedSize: Int): KrakenResult {
        if (pattern == 0 && decodedSize == size) return work.decoder.decode(packedSize, firstSize, flags, target, offset, size)
        val isStored = packedSize == size && decodedSize == size
        if (!isStored) {
            val result = work.decoder.decode(packedSize, firstSize, flags, work.block, 0, decodedSize)
            if (result != KrakenResult.Success) return result
        }
        ByteOrders.restore(if (isStored) work.decoder.packed else work.block, size, pattern, target, offset)
        return KrakenResult.Success
    }
}

/**
 * Orders for the bytes of a block. Similar bytes are next to each other then, which makes the packed block smaller. The data is seen as vectors of 8 or
 * 16 bytes with a few parts. The first part of all vectors comes first, then the second part of all vectors, and so on. Every 64 KB have an order of
 * their own, and the bytes at the end that are no complete vector stay where they are.
 */
internal object ByteOrders {
    private const val UNIT = 0x10000

    /** The sizes of the parts for each pattern. */
    private val PARTS = arrayOf(
        intArrayOf(), intArrayOf(4, 4), intArrayOf(2, 2, 4), intArrayOf(1, 1, 6), intArrayOf(1, 1, 1, 1, 1, 1, 1, 1), intArrayOf(8, 2, 2, 4), intArrayOf(1, 1, 6, 2, 2, 4),
        intArrayOf(1, 1, 6, 1, 1, 6), intArrayOf(4, 4, 4, 4), intArrayOf(8, 8), intArrayOf(8, 4, 4), intArrayOf(2, 6), intArrayOf(2, 6, 2, 6),
    )

    fun isKnown(pattern: Int): Boolean = pattern in PARTS.indices

    /** The sizes of the parts of a vector, nothing for the usual order. */
    fun partsOf(pattern: Int): IntArray = PARTS[pattern]

    /** Brings [size] bytes back into their order. */
    fun restore(input: ByteArray, size: Int, pattern: Int, output: ByteArray, offset: Int) {
        val parts = PARTS[pattern]
        val stride = parts.sum()
        if (stride == 0) {
            System.arraycopy(input, 0, output, offset, size)
            return
        }
        for (start in 0 until size step UNIT) {
            val bytes = minOf(UNIT, size - start)
            val vectors = bytes / stride
            var from = start
            var inside = offset + start
            for (part in parts) {
                var to = inside
                for (i in 0 until vectors) {
                    for (j in 0 until part) output[to + j] = input[from + j]
                    from += part
                    to += stride
                }
                inside += part
            }
            System.arraycopy(input, from, output, offset + from, bytes - vectors * stride)
        }
    }
}

/** The content of a container of version 2 or 3. Several threads can read at the same time. */
internal class KrakenImage private constructor(container: RandomSource, works: Pool<KrakenWork>, override val size: Long, private val table: Table) : RandomSource {
    /**
     * The blocks in their order.
     * @property starts The place of each block in the content, and the end of the last one.
     * @property decodedSizes Sizes with the zeros at the end that a container of version 2 can have.
     */
    private class Table(val count: Int) {
        val places = LongArray(count)
        val packedSizes = IntArray(count)
        val firstSizes = IntArray(count)
        val flags = ShortArray(count)
        val patterns = ByteArray(count)
        val starts = LongArray(count + 1)
        val decodedSizes = IntArray(count)

        fun sizeOf(number: Int): Int = (starts[number + 1] - starts[number]).toInt()

        /** The number of the block with a byte. Not all blocks have the same size. */
        fun find(position: Long): Int {
            var number = starts.binarySearch(position)
            if (number < 0) return -number - 2
            // Empty blocks have the same start as the next one.
            while (sizeOf(number) == 0) number++
            return number
        }
    }

    private val blocks = KrakenBlocks(container, works)
    private val source = container
    private val cache = BlockCache(CACHED_BLOCKS, KrakenDecoder.BLOCK_SIZE) { number, target -> readBlock(number.toInt(), target, 0) }

    override fun read(position: Long, buffer: ByteArray, offset: Int, count: Int): Int {
        if (position < 0) throw EOFException()
        if (position >= size) return -1
        val wanted = minOf(count.toLong(), size - position).toInt()
        var done = 0
        var number = table.find(position)
        while (done < wanted) {
            val blockSize = table.sizeOf(number)
            val inside = (position + done - table.starts[number]).toInt()
            val part = minOf(blockSize - inside, wanted - done)
            when {
                // Empty blocks have no data that could be decompressed.
                blockSize == 0 -> {}
                part == blockSize -> readBlock(number, buffer, offset + done)
                table.packedSizes[number] == blockSize && table.decodedSizes[number] == blockSize && table.patterns[number].toInt() == 0 ->
                    source.readFully(table.places[number] + inside, buffer, offset + done, part)
                else -> cache.copy(number.toLong(), inside, buffer, offset + done, part)
            }
            done += part
            number++
        }
        return wanted
    }

    private fun readBlock(number: Int, target: ByteArray, offset: Int) {
        val table = table
        val result = blocks.read(
            table.places[number], table.packedSizes[number], table.firstSizes[number], table.flags[number].toInt(), target, offset, table.sizeOf(number),
            table.patterns[number].toInt(), table.decodedSizes[number],
        )
        if (result != KrakenResult.Success) throw DamagedImageException(t(mark("LibProsperoPkg", "Block {0} is damaged ({1})."), number, result.name))
    }

    companion object {
        private const val CACHED_BLOCKS = 16
        private const val HEADER_SIZE = 0x48
        private const val ENTRY_SIZE = 16

        /** The header and one entry. */
        const val SMALLEST = HEADER_SIZE + ENTRY_SIZE

        // Containers of version 2 have pieces of 128 KB, and their first block starts behind this place.
        private const val PIECE_SIZE = KrakenDecoder.HALF_SIZE
        private const val OLD_HEADER_SIZE = 0x400

        private const val BLOCK_SECTION = 3
        private const val DATA_SECTION = 7
        private const val PLACE = 0xFFFFFFFFFFFL

        /** 1 TB of data. More is a sign of a damaged number. */
        private const val MOST_BLOCKS = 1 shl 22

        /** True when the first bytes are the ones of a container of version 2 or 3. */
        fun isContainer(head: ByteArray): Boolean = head.size >= 6 && head.i32le(0) == ZlibImage.MAGIC && head.u16le(4) in 2..3

        fun open(container: RandomSource, works: Pool<KrakenWork>): KrakenImage {
            val head = container.readUpTo(0, OLD_HEADER_SIZE)
            if (container.size < SMALLEST || !isContainer(head)) throw DamagedImageException(t(mark("LibProsperoPkg", "This is not a PFS compression container of version 2 or 3.")))
            val size = head.i64le(0x18)
            if (size < 0) throw damagedHeader()
            return KrakenImage(container, works, size, if (head.u16le(4) == 2) readOldTable(container, head, size) else readTable(container, head, size))
        }

        private fun readTable(container: RandomSource, head: ByteArray, size: Long): Table {
            var table = 0L
            var tableSize = 0L
            var data = -1L
            val sections = container.readUpTo(HEADER_SIZE.toLong(), head.u16le(6) * ENTRY_SIZE)
            for (at in 0..sections.size - ENTRY_SIZE step ENTRY_SIZE) {
                val place = sections.u32le(at + 2) or (sections.u16le(at + 6).toLong() shl 32)
                when (sections[at].toInt()) {
                    BLOCK_SECTION -> {
                        table = place
                        tableSize = sections.u32le(at + 10) or (sections.u16le(at + 14).toLong() shl 32)
                    }
                    DATA_SECTION -> data = place
                }
            }
            if (data >= 0 && data !in SMALLEST..container.size) throw damagedHeader()
            // The tables are in front of the data.
            if (data < 0 || tableSize < ENTRY_SIZE || table > data || tableSize > data - table) throw DamagedImageException(t(mark("LibProsperoPkg", "The compression container has no block table.")))
            if (head.u32le(8) > KrakenDecoder.BLOCK_SIZE) throw DamagedImageException(t(mark("LibProsperoPkg", "The blocks of the compression container are too large.")))
            if (tableSize / ENTRY_SIZE - 1 > MOST_BLOCKS) throw damagedHeader()

            val result = Table((tableSize / ENTRY_SIZE).toInt() - 1)
            val entries = container.readNumbers(table, (result.count + 1) * 2)
            var end = 0L
            for (i in 0 until result.count) {
                val first = entries[i * 2]
                val second = entries[i * 2 + 1]
                val place = first and PLACE
                val packedSize = (entries[i * 2 + 2] and PLACE) - place
                val blockSize = (entries[i * 2 + 3] and PLACE) - (second and PLACE)
                val pattern = (first ushr 44).toInt() and 15
                if (second and PLACE != end || packedSize !in 0..KrakenDecoder.BLOCK_SIZE || blockSize !in 0..KrakenDecoder.BLOCK_SIZE || place + packedSize > container.size - data
                    || !ByteOrders.isKnown(pattern)) throw damagedBlock(i)
                result.starts[i] = end
                end += blockSize
                result.places[i] = data + place
                result.packedSizes[i] = packedSize.toInt()
                result.firstSizes[i] = ((second ushr 44).toInt() and 0x1FFFF) + 1
                result.flags[i] = ((first ushr 48).toInt() and 0xFF).toShort()
                result.patterns[i] = pattern.toByte()
                result.decodedSizes[i] = blockSize.toInt()
            }
            result.starts[result.count] = end
            if (end != size) throw DamagedImageException(t(mark("LibProsperoPkg", "The blocks of the compression container do not have all of its data.")))
            return result
        }

        private fun readOldTable(container: RandomSource, head: ByteArray, size: Long): Table {
            val count = if (size == 0L) 0 else (size - 1) / PIECE_SIZE + 1
            val table = if (head.size < OLD_HEADER_SIZE) -1 else head.i64le(0x30)
            val data = head.i64le(0x40)
            if (data !in SMALLEST..container.size || count != head.u32le(0x14) || head.u32le(0x0C) != PIECE_SIZE.toLong() || count > MOST_BLOCKS * 2L
                || table !in 0..data || (count + 1) * 8 > data - table) throw damagedHeader()

            val entries = container.readNumbers(table, count.toInt() + 1)
            val result = Table((count.toInt() + 1) / 2)
            for (i in 0 until result.count) {
                val pieces = minOf(2, count.toInt() - i * 2)
                val start = entries[i * 2] and OLD_PLACE
                val middle = entries[i * 2 + 1] and OLD_PLACE
                val end = entries[i * 2 + pieces] and OLD_PLACE
                if (middle < start || end < middle || end - start > KrakenDecoder.BLOCK_SIZE || end > container.size) throw damagedBlock(i)
                // A piece that is not packed has its full size.
                var flags = (entries[i * 2] ushr 61).toInt() or (if (middle - start == PIECE_SIZE.toLong()) KrakenDecoder.STORED else 0)
                if (pieces == 2) flags = flags or (((entries[i * 2 + 1] ushr 61).toInt() or (if (end - middle == PIECE_SIZE.toLong()) KrakenDecoder.STORED else 0)) shl 4)
                result.starts[i] = i * KrakenDecoder.BLOCK_SIZE.toLong()
                result.places[i] = start
                result.packedSizes[i] = (end - start).toInt()
                result.firstSizes[i] = (middle - start).toInt()
                result.flags[i] = flags.toShort()
                result.decodedSizes[i] = pieces * PIECE_SIZE
            }
            result.starts[result.count] = size
            return result
        }

        /** The three highest bits of an entry are its flags. */
        private const val OLD_PLACE = -1L ushr 3

        private fun damagedHeader() = DamagedImageException(t(mark("LibProsperoPkg", "The header of the compression container is damaged.")))

        private fun damagedBlock(number: Int): UserException = DamagedImageException(t(mark("LibProsperoPkg", "Block {0} in the table of the compression container is damaged."), number))
    }
}
