package com.psmultitools.core.packages

import com.psmultitools.core.io.RandomSource
import com.psmultitools.core.io.SourceStream
import com.psmultitools.core.io.i64le
import com.psmultitools.core.io.readAt
import com.psmultitools.core.io.slice
import com.psmultitools.core.io.u16le
import com.psmultitools.core.io.u32le
import java.io.InputStream
import java.util.zip.Inflater
import java.util.zip.InflaterInputStream
import java.util.zip.ZipException

/** A file or folder of a ZIP archive. The name of a folder ends with a slash. */
internal class ZipItem(val name: String, val size: Long, val storedSize: Long, val crc: Long, val method: Int, val headerOffset: Long) {
    val isFolder: Boolean get() = name.isEmpty() || name.last() in "/\\"
}

/** Reads the ZIP archive behind the container of a package. The classes of Java only read archives that are files of their own. */
internal class ZipReader(private val source: RandomSource) {
    val items: List<ZipItem>

    init {
        val end = findEnd()
        var count = end.u16le(10).toLong()
        var length = end.u32le(12)
        var offset = end.u32le(16)
        if (count == 0xFFFFL || length == LARGE || offset == LARGE) {
            readLargeEnd(source.size - end.size)?.let { large ->
                count = large.i64le(32)
                length = large.i64le(40)
                offset = large.i64le(48)
            }
        }
        if (offset < 0 || length !in 0..MAX_DIRECTORY || offset > source.size - length || count !in 0..length / ITEM_SIZE) throw incomplete()
        items = readDirectory(source.readAt(offset, length.toInt()), count.toInt())
    }

    /** The content of a file. It is not compared with its checksum. */
    fun open(item: ZipItem): InputStream {
        if (item.headerOffset < 0 || item.headerOffset > source.size - LOCAL_SIZE) throw incomplete()
        val head = source.readAt(item.headerOffset, LOCAL_SIZE)
        if (head.u32le(0) != LOCAL_MAGIC) throw incomplete()
        val start = item.headerOffset + LOCAL_SIZE + head.u16le(26) + head.u16le(28)
        if (item.storedSize < 0 || start > source.size - item.storedSize) throw incomplete()
        return when (item.method) {
            STORED -> SourceStream(source.slice(start, item.storedSize))
            // The library behind the inflater may want one byte more than the data has.
            DEFLATED -> InflatedStream(SourceStream(source.slice(start, minOf(item.storedSize + 1, source.size - start))))
            else -> throw incomplete()
        }
    }

    /** The content of a small file. */
    fun read(item: ZipItem): ByteArray {
        if (item.size !in 0..MAX_IN_MEMORY) throw incomplete()
        val data = ByteArray(item.size.toInt())
        open(item).use { content ->
            var done = 0
            while (done < data.size) {
                val count = content.read(data, done, data.size - done)
                if (count < 0) throw incomplete()
                done += count
            }
        }
        return data
    }

    /** The record at the end of the archive with everything behind it. */
    private fun findEnd(): ByteArray {
        val count = minOf(source.size, SMALLEST + 0xFFFFL).toInt()
        val tail = source.readAt(source.size - count, count)
        for (i in count - SMALLEST downTo 0) if (tail.u32le(i) == END_MAGIC) return tail.copyOfRange(i, count)
        throw incomplete()
    }

    /** Large archives have a second record with larger numbers. A locator in front of the first one has its place. */
    private fun readLargeEnd(end: Long): ByteArray? {
        if (end < LOCATOR_SIZE) return null
        val locator = source.readAt(end - LOCATOR_SIZE, LOCATOR_SIZE)
        val place = locator.i64le(8)
        if (locator.u32le(0) != LOCATOR_MAGIC || place !in 0..end - LARGE_END_SIZE) return null
        return source.readAt(place, LARGE_END_SIZE).takeIf { it.u32le(0) == LARGE_END_MAGIC }
    }

    private fun readDirectory(data: ByteArray, count: Int): List<ZipItem> {
        val list = ArrayList<ZipItem>(count)
        var at = 0
        repeat(count) {
            if (at > data.size - ITEM_SIZE || data.u32le(at) != ITEM_MAGIC) throw incomplete()
            val nameSize = data.u16le(at + 28)
            val extraSize = data.u16le(at + 30)
            val next = at + ITEM_SIZE + nameSize + extraSize + data.u16le(at + 32)
            if (next > data.size) throw incomplete()
            val numbers = longArrayOf(data.u32le(at + 24), data.u32le(at + 20), data.u32le(at + 42))
            readLargeNumbers(data, at + ITEM_SIZE + nameSize, extraSize, numbers)
            list += ZipItem(String(data, at + ITEM_SIZE, nameSize, Charsets.UTF_8), numbers[0], numbers[1], data.u32le(at + 16), data.u16le(at + 10), numbers[2])
            at = next
        }
        return list
    }

    /** Numbers that need more than four bytes are in an extra block. Only the ones without room are there, in a fixed order. */
    private fun readLargeNumbers(data: ByteArray, start: Int, size: Int, numbers: LongArray) {
        var at = start
        val end = start + size
        while (at + 4 <= end) {
            val next = at + 4 + data.u16le(at + 2)
            if (data.u16le(at) == LARGE_NUMBERS) {
                var place = at + 4
                for (i in numbers.indices) if (numbers[i] == LARGE && place + 8 <= minOf(end, next)) {
                    numbers[i] = data.i64le(place)
                    place += 8
                }
                return
            }
            at = next
        }
    }

    /** Frees the memory of the inflater, which Java leaves to its owner, and has the same error for all kinds of damaged data. */
    private class InflatedStream(input: InputStream, private val inflater: Inflater = Inflater(true)) : InflaterInputStream(input, inflater, 1 shl 16) {
        override fun read(buffer: ByteArray, offset: Int, count: Int): Int = try {
            super.read(buffer, offset, count)
        } catch (_: ZipException) {
            throw incomplete()
        }

        override fun close() {
            super.close()
            inflater.end()
        }
    }

    companion object {
        /** Size of an archive without files. */
        const val SMALLEST = 22

        private const val END_MAGIC = 0x06054B50L
        private const val LOCATOR_MAGIC = 0x07064B50L
        private const val LOCATOR_SIZE = 20
        private const val LARGE_END_MAGIC = 0x06064B50L
        private const val LARGE_END_SIZE = 56
        private const val ITEM_MAGIC = 0x02014B50L
        private const val ITEM_SIZE = 46
        private const val LOCAL_MAGIC = 0x04034B50L
        private const val LOCAL_SIZE = 30
        private const val LARGE = 0xFFFFFFFFL
        private const val LARGE_NUMBERS = 1
        private const val MAX_DIRECTORY = 64L shl 20
        private const val MAX_IN_MEMORY = 128L shl 20
        private const val STORED = 0
        private const val DEFLATED = 8
    }
}
