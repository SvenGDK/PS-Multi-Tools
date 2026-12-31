package com.psmultitools.core.discs

import com.psmultitools.core.io.FormatException
import com.psmultitools.core.io.RandomSource
import com.psmultitools.core.io.UserException
import com.psmultitools.core.io.hasAt
import com.psmultitools.core.io.i32le
import com.psmultitools.core.io.i64le
import com.psmultitools.core.io.readAt
import com.psmultitools.core.io.readFully
import com.psmultitools.core.io.readUpTo
import com.psmultitools.core.io.u16le
import com.psmultitools.core.io.u32le
import com.psmultitools.core.io.u8
import com.psmultitools.core.text.t
import java.io.Closeable
import java.io.EOFException
import java.util.zip.DataFormatException
import java.util.zip.Inflater

/** Formats of compressed disc images. */
enum class CompressedIsoFormat(val label: String) {
    /** CSO version 1, for the PSP and all emulators. */
    Cso("CSO"),

    /** CSO version 2: each block uses deflate or LZ4. */
    Cso2("CSO"),

    /** ZSO: LZ4, faster to read than CSO. */
    Zso("ZSO"),

    /** DAX, an old PSP format. Only for reading. */
    Dax("DAX"),
    ;

    /** File extension with point. */
    val extension: String get() = "." + label.lowercase()
}

/** CSO (version 1 and 2), ZSO or DAX file as source of the original image. */
class CompressedIsoSource(private val source: RandomSource, private val ownsSource: Boolean = true) : RandomSource {
    val format: CompressedIsoFormat

    /** Bytes of the original image in one compressed block. */
    val blockSize: Int

    /** Size of the original image. */
    override val size: Long

    private val shift: Int
    private val table: PagedNumbers
    private val daxSizes: ByteArray?
    private val daxPlain: BooleanArray?

    private val inflaters = InflaterPair()
    private val block: ByteArray
    private var current = -1L
    private var window = ByteArray(0)
    private var windowStart = 0L
    private var windowSize = 0

    init {
        val head = source.readUpTo(0, DAX_HEADER_SIZE)
        if (!isCompressed(head) || head.size < HEADER_SIZE) throw UserException(t("This is not a CSO, ZSO or DAX file."))
        if (head[0] == 'D'.code.toByte()) {
            if (head.size < DAX_HEADER_SIZE) throw EOFException()
            format = CompressedIsoFormat.Dax
            size = head.u32le(4)
            blockSize = DAX_BLOCK_SIZE
            shift = 0
            val version = head.u32le(8)
            val areas = head.u32le(12)
            if (version > 1) throw UserException(t("DAX version {0} is not supported.", version))
            if (size == 0L) throw UserException(t("The header of the compressed image is damaged."))
            val frames = ((size + DAX_BLOCK_SIZE - 1) / DAX_BLOCK_SIZE).toInt()
            table = PagedNumbers(source, DAX_HEADER_SIZE.toLong(), frames.toLong())
            daxSizes = source.readAt(DAX_HEADER_SIZE + 4L * frames, 2 * frames)
            daxPlain = if (version == 1L && areas > 0) {
                if (areas > frames) throw damaged(0)
                plainFrames(source.readAt(DAX_HEADER_SIZE + 6L * frames, areas.toInt() * 8), frames)
            } else {
                null
            }
        } else {
            val version = head.u8(0x14)
            format = if (head[0] == 'Z'.code.toByte()) CompressedIsoFormat.Zso else if (version == 2) CompressedIsoFormat.Cso2 else CompressedIsoFormat.Cso
            size = head.i64le(8)
            val bytes = head.u32le(0x10)
            shift = head.u8(0x15)
            if (version > 2) throw UserException(t("CSO version {0} is not supported.", version))
            if (bytes !in 0x200L..MAX_BLOCK_SIZE.toLong() || size <= 0 || shift > 20) throw UserException(t("The header of the compressed image is damaged."))
            blockSize = bytes.toInt()
            // The size of the header is not reliable. Many programs write 0, the table always follows at 0x18.
            table = PagedNumbers(source, HEADER_SIZE.toLong(), (size - 1) / blockSize + 2)
            if (table.end > source.size) throw UserException(t("The compressed image is incomplete."))
            daxSizes = null
            daxPlain = null
        }
        block = ByteArray(blockSize)
    }

    internal val blockCount: Long get() = (size - 1) / blockSize + 1

    @Synchronized
    override fun read(position: Long, buffer: ByteArray, offset: Int, count: Int): Int {
        if (position >= size) return -1
        val wanted = minOf(count.toLong(), size - position).toInt()
        var done = 0
        while (done < wanted) {
            val number = (position + done) / blockSize
            val inside = ((position + done) % blockSize).toInt()
            val part = minOf(wanted - done, sizeOf(number) - inside)
            try {
                if (number != current) {
                    if (part == sizeOf(number)) {
                        load(number, buffer, offset + done, wanted - done)
                        done += part
                        continue
                    }
                    current = -1
                    load(number, block, 0, wanted - done)
                    current = number
                }
            } catch (error: Exception) {
                // The good blocks before a damaged one can still be used.
                if (done > 0) return done
                throw error
            }
            System.arraycopy(block, inside, buffer, offset + done, part)
            done += part
        }
        return done
    }

    override fun close() {
        synchronized(this) { inflaters.close() }
        if (ownsSource) source.close()
    }

    /** Bytes of the original image in a block. Only the last one can be shorter. */
    internal fun sizeOf(number: Long): Int = minOf(blockSize.toLong(), size - number * blockSize).toInt()

    /** Where a block is stored and how it is compressed. */
    internal fun locate(number: Long): StoredBlock {
        if (daxSizes != null) {
            return StoredBlock(number, table[number].toLong() and 0xFFFFFFFFL, daxSizes.u16le(2 * number.toInt()), if (daxPlain?.get(number.toInt()) == true) BlockMethod.None else BlockMethod.Zlib)
        }
        val entry = table[number]
        val start = (entry and FLAG.inv()).toLong() shl shift
        val end = (table[number + 1] and FLAG.inv()).toLong() shl shift
        val isMarked = (entry and FLAG) != 0
        // Alignment can make a block longer than its data, never longer than twice the original.
        if (end < start || end - start > blockSize * 2L + (1L shl shift)) throw damaged(number)
        val length = (end - start).toInt()
        val method = when {
            format == CompressedIsoFormat.Cso2 -> if (length >= blockSize) BlockMethod.None else if (isMarked) BlockMethod.Lz4 else BlockMethod.Deflate
            isMarked -> BlockMethod.None
            format == CompressedIsoFormat.Zso -> BlockMethod.Lz4
            else -> BlockMethod.Deflate
        }
        // The last block may end at the end of the file, before the length that the table names.
        val stored = if (method == BlockMethod.None) sizeOf(number) else minOf(length, blockSize * 2 + 1024)
        return StoredBlock(number, start, minOf(stored.toLong(), maxOf(0, source.size - start)).toInt(), method)
    }

    /** Decompresses one block into the target. Can be used from several threads, each with its own inflaters. */
    internal fun decompress(place: StoredBlock, data: ByteArray, offset: Int, target: ByteArray, targetOffset: Int, inflaters: InflaterPair) {
        val wanted = sizeOf(place.number)
        val written = try {
            when (place.method) {
                BlockMethod.None -> minOf(wanted, place.length).also { System.arraycopy(data, offset, target, targetOffset, it) }
                BlockMethod.Lz4 -> Lz4Block.decompress(data, offset, place.length, target, targetOffset, wanted)
                else -> inflaters.inflate(place.method == BlockMethod.Zlib, data, offset, place.length, target, targetOffset, wanted)
            }
        } catch (_: FormatException) {
            throw damaged(place.number)
        } catch (_: DataFormatException) {
            throw damaged(place.number)
        }
        if (written < wanted) throw damaged(place.number)
    }

    /** Loads a block and reads ahead, because blocks are small and every access to a USB drive takes its time. */
    private fun load(number: Long, target: ByteArray, offset: Int, expected: Int) {
        val place = locate(number)
        if (place.offset < windowStart || place.offset + place.length > windowStart + windowSize) {
            val count = minOf(maxOf(place.length, expected.coerceIn(READ_AHEAD, MOST_AHEAD)).toLong(), maxOf(place.length.toLong(), source.size - place.offset)).toInt()
            windowSize = 0
            if (window.size < count) window = ByteArray(count)
            source.readFully(place.offset, window, 0, count)
            windowStart = place.offset
            windowSize = count
        }
        decompress(place, window, (place.offset - windowStart).toInt(), target, offset, inflaters)
    }

    /** The compressed bytes of a block. */
    internal class StoredBlock(val number: Long, val offset: Long, val length: Int, val method: BlockMethod)

    internal enum class BlockMethod { None, Deflate, Zlib, Lz4 }

    companion object {
        internal const val HEADER_SIZE = 0x18
        internal const val MAX_BLOCK_SIZE = 0x40000

        /** Bit in the table for blocks that are not compressed (version 1) or use LZ4 (version 2). */
        internal const val FLAG = Int.MIN_VALUE
        private const val DAX_HEADER_SIZE = 0x20
        private const val DAX_BLOCK_SIZE = 0x2000
        private const val READ_AHEAD = 1 shl 16
        private const val MOST_AHEAD = 1 shl 20

        /** True when the first bytes belong to a CSO, ZSO or DAX file. */
        fun isCompressed(head: ByteArray): Boolean = head.hasAt(0, "CISO") || head.hasAt(0, "ZISO") || head.hasAt(0, "DAX\u0000")

        /** The frames that are not compressed. The ranges name their first frame and their number of frames. */
        private fun plainFrames(ranges: ByteArray, frames: Int): BooleanArray {
            val changes = IntArray(frames + 1)
            for (i in ranges.indices step 8) {
                val first = ranges.u32le(i)
                if (first >= frames) continue
                changes[first.toInt()]++
                changes[minOf(frames.toLong(), first + ranges.u32le(i + 4)).toInt()]--
            }
            var open = 0
            return BooleanArray(frames) { i ->
                open += changes[i]
                open > 0
            }
        }

        private fun damaged(number: Long) = FormatException(t("The compressed image is damaged in block {0}.", number))
    }
}

/** Decompresses deflate data, with and without the zlib header. Not for several threads at the same time. */
internal class InflaterPair : Closeable {
    private var plain: Inflater? = null
    private var withHeader: Inflater? = null

    /** Returns the number of bytes, which is lower than wanted when the data ends early. */
    fun inflate(hasHeader: Boolean, source: ByteArray, offset: Int, count: Int, target: ByteArray, targetOffset: Int, wanted: Int): Int {
        val inflater = if (hasHeader) withHeader ?: Inflater().also { withHeader = it } else plain ?: Inflater(true).also { plain = it }
        inflater.reset()
        inflater.setInput(source, offset, count)
        var done = 0
        var isPadded = false
        while (done < wanted) {
            val part = inflater.inflate(target, targetOffset + done, wanted - done)
            done += part
            if (part > 0) continue
            if (inflater.finished() || !inflater.needsInput() || isPadded) break
            // Without the header the library may ask for one more byte behind the data.
            inflater.setInput(PADDING)
            isPadded = true
        }
        // zlib data ends with a checksum, which is only compared at its end. The last block can have more data than the image needs.
        if (hasHeader && done == wanted && !inflater.finished()) {
            val rest = ByteArray(1024)
            do {
                val count = inflater.inflate(rest)
            } while (count > 0)
        }
        return done
    }

    override fun close() {
        plain?.end()
        withHeader?.end()
        plain = null
        withHeader = null
    }

    private companion object {
        val PADDING = ByteArray(1)
    }
}

/** A long list of 32-bit numbers in a file. Only the part in use is in memory. */
internal class PagedNumbers(private val source: RandomSource, private val offset: Long, private val count: Long) {
    private val pages = object : LinkedHashMap<Long, ByteArray>(8, 0.75f, true) {
        override fun removeEldestEntry(eldest: MutableMap.MutableEntry<Long, ByteArray>): Boolean = size > MOST_PAGES
    }

    /** Position behind the list. */
    val end: Long get() = offset + 4 * count

    operator fun get(index: Long): Int {
        if (index !in 0 until count) throw EOFException()
        val page = pages.getOrPut(index / PAGE_NUMBERS) {
            val start = index / PAGE_NUMBERS * PAGE_NUMBERS
            source.readAt(offset + 4 * start, (4 * minOf(PAGE_NUMBERS, count - start)).toInt())
        }
        return page.i32le((index % PAGE_NUMBERS).toInt() * 4)
    }

    private companion object {
        const val PAGE_NUMBERS = 1L shl 15
        const val MOST_PAGES = 4
    }
}
