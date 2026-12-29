// Images in a PFSC container with zlib blocks.
//
// Ported from LibOrbisPkg, Copyright (c) 2018-2020 Maxton. License: LGPL-3.0
// Ported from LibProsperoPkg - A library for building and inspecting PS5 packages.
// Copyright (C) 2026 SvenGDK. License: GPL-3.0
package com.psmultitools.core.extract

import com.psmultitools.core.io.RandomSource
import com.psmultitools.core.io.UserException
import com.psmultitools.core.io.i32le
import com.psmultitools.core.io.i64le
import com.psmultitools.core.io.readFully
import com.psmultitools.core.io.readUpTo
import com.psmultitools.core.text.mark
import com.psmultitools.core.text.t
import java.io.EOFException
import java.util.zip.DataFormatException
import java.util.zip.Inflater

/**
 * An image that is stored in blocks, each of them as it is, as zlib data, or left out because it is empty. Several threads can read at the same time.
 * @property places The place of each block in the container, and the end of the last one.
 */
internal class ZlibImage private constructor(
    private val container: RandomSource, private val blockSize: Int, private val places: LongArray, override val size: Long, private val isPs4: Boolean,
) : RandomSource {
    private class Work(blockSize: Int, containerSize: Long) {
        val inflater = Inflater(true)
        val packed = ByteArray(minOf(containerSize, maxOf(AT_ONCE, blockSize).toLong()).toInt() + 1)
        val block by lazy(LazyThreadSafetyMode.NONE) { ByteArray(blockSize) }

        /** The part of the container that is in [packed]. */
        var from = 0L
        var to = 0L
    }

    private val works = Pool { Work(blockSize, container.size) }

    override fun read(position: Long, buffer: ByteArray, offset: Int, count: Int): Int {
        if (position < 0) throw EOFException()
        if (position >= size) return -1
        val wanted = minOf(count.toLong(), size - position).toInt()
        works.use { work ->
            var done = 0
            while (done < wanted) {
                val index = ((position + done) / blockSize).toInt()
                val inside = ((position + done) % blockSize).toInt()
                val part = if (storedSize(index) == blockSize.toLong()) {
                    readStored(work, index, inside, buffer, offset + done, wanted - done)
                } else {
                    val last = ((position + wanted - 1) / blockSize).toInt()
                    minOf(blockSize - inside, wanted - done).also { readBlock(work, index, last, inside, buffer, offset + done, it) }
                }
                done += part
            }
        }
        return wanted
    }

    private fun storedSize(index: Int): Long = places[index + 1] - places[index]

    /** True when the packed block is in memory. */
    private fun Work.has(index: Int): Boolean = places[index] >= from && places[index + 1] <= to

    /** Blocks that do not get smaller are stored as they are, often many of them in a row. */
    private fun readStored(work: Work, index: Int, inside: Int, buffer: ByteArray, offset: Int, wanted: Int): Int {
        if (work.has(index)) {
            val part = minOf(blockSize - inside, wanted)
            System.arraycopy(work.packed, (places[index] - work.from).toInt() + inside, buffer, offset, part)
            return part
        }
        var available = blockSize - inside
        var next = index + 1
        while (available < wanted && storedSize(next) == blockSize.toLong()) {
            available += blockSize
            next++
        }
        val part = minOf(available, wanted)
        try {
            container.readFully(places[index] + inside, buffer, offset, part)
        } catch (error: EOFException) {
            throw damaged(index, error)
        }
        return part
    }

    private fun readBlock(work: Work, index: Int, last: Int, inside: Int, buffer: ByteArray, offset: Int, count: Int) {
        // Blocks with more bytes than the block size are marked as empty this way.
        if (storedSize(index) > blockSize) {
            buffer.fill(0, offset, offset + count)
            return
        }
        if (storedSize(index) < ZLIB_HEADER && !(isPs4 && index == places.size - 2)) throw damaged(index, null)
        try {
            load(work, index, last)
            if (count == blockSize) {
                inflate(work, index, buffer, offset)
            } else {
                inflate(work, index, work.block, 0)
                System.arraycopy(work.block, inside, buffer, offset, count)
            }
        } catch (error: EOFException) {
            throw damaged(index, error)
        } catch (error: DataFormatException) {
            throw damaged(index, error)
        }
    }

    /** Reads the packed data of a block. The blocks up to [last] are needed next, so they are read, too. */
    private fun load(work: Work, index: Int, last: Int) {
        if (work.has(index)) return
        val start = places[index]
        var next = index + 1
        while (next <= last && storedSize(next) in 0..blockSize && places[next + 1] - start <= AT_ONCE) next++
        work.to = work.from
        container.readFully(start, work.packed, 0, (places[next] - start).toInt())
        work.from = start
        work.to = places[next]
    }

    private fun inflate(work: Work, index: Int, target: ByteArray, offset: Int) {
        // The checksum behind the data is not written by all package tools, so it is not used. The inflater wants one byte behind the data.
        work.inflater.reset()
        val header = minOf(ZLIB_HEADER.toLong(), storedSize(index)).toInt()
        work.inflater.setInput(work.packed, (places[index] - work.from).toInt() + header, storedSize(index).toInt() - header + 1)
        var done = 0
        while (done < blockSize) {
            val count = work.inflater.inflate(target, offset + done, blockSize - done)
            if (count <= 0) break
            done += count
        }
        if (done == blockSize) return
        // The last block of a PS4 image can end with the image.
        if (!isPs4 || index < places.size - 2) throw DataFormatException()
        target.fill(0, offset + done, offset + blockSize)
    }

    private fun damaged(index: Int, cause: Exception?): UserException =
        if (isPs4) UserException(t("The package is damaged: a block of the image cannot be unpacked."), cause)
        else DamagedImageException(t(mark("LibProsperoPkg", "The block {0} of the PFSC container is damaged."), index), cause)

    override fun close() = works.drain { it.inflater.end() }

    companion object {
        /** The first four bytes, "PFSC". */
        const val MAGIC = 0x43534650
        private const val HEADER_SIZE = 0x30
        private const val ZLIB_HEADER = 2
        private const val AT_ONCE = 1 shl 19

        /** More blocks than the largest package has, so a damaged number does not take all the memory. */
        private const val MOST_BLOCKS = 1L shl 24

        /** Opens the image with the files of a PS4 package. */
        fun openPs4(container: RandomSource): ZlibImage {
            fun damaged() = UserException(t("The package is damaged: the image with the files has an unknown format."))
            val head = container.readUpTo(0, HEADER_SIZE)
            if (head.size < HEADER_SIZE || head.i32le(0) != MAGIC) throw damaged()
            val blockSize = head.i32le(0x0C)
            val size = head.i64le(0x28)
            val table = head.i64le(0x18)
            if (blockSize !in 0x1000..(1 shl 24) || size <= 0 || table < HEADER_SIZE || table > container.size) throw damaged()
            val places = readPlaces(container, table, blockSize, size, container.size) ?: throw damaged()
            if (places[0] < 0 || (1 until places.size).any { places[it] < places[it - 1] }) throw damaged()
            return ZlibImage(container, blockSize, places, size, isPs4 = true)
        }

        /** Opens a container of a PS5 package. */
        fun openPs5(container: RandomSource): ZlibImage {
            fun damaged() = DamagedImageException(t(mark("LibProsperoPkg", "The header of the compression container is damaged.")))
            val head = container.readUpTo(0, HEADER_SIZE)
            if (head.size < HEADER_SIZE || head.i32le(0) != MAGIC || head.i32le(4) != 0) throw damaged()
            val blockSize = head.i32le(0x0C)
            val size = head.i64le(0x28)
            val table = head.i64le(0x18)
            val data = head.i64le(0x20)
            if (blockSize !in 0x1000..(1 shl 24) || blockSize.toLong() != head.i64le(0x10) || size < 0 || table < 0 || data > container.size) throw damaged()
            // The list of the places is between the header and the first block.
            val places = readPlaces(container, table, blockSize, size, data) ?: throw damaged()
            return ZlibImage(container, blockSize, places, size, isPs4 = false)
        }

        private fun readPlaces(container: RandomSource, table: Long, blockSize: Int, size: Long, end: Long): LongArray? {
            if (size > MOST_BLOCKS * blockSize) return null
            val count = (size + blockSize - 1) / blockSize
            if (count + 1 > (end - table) / 8) return null
            return container.readNumbers(table, count.toInt() + 1)
        }
    }
}
