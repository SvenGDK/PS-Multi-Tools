// Ported from LibProsperoPkg - A library for building and inspecting PS5 packages.
// Copyright (C) 2026 SvenGDK
// License: GNU General Public License, version 3
package com.psmultitools.core.builder

import com.psmultitools.core.extract.Sha3
import com.psmultitools.core.io.AesEcb
import com.psmultitools.core.io.i64le
import com.psmultitools.core.io.parseHex
import com.psmultitools.core.io.putI32le
import com.psmultitools.core.io.putI64le
import java.io.OutputStream

/**
 * Makes the files naps_meta_*.dat of the installation data. All numbers are little-endian.
 *
 * naps_meta_300.dat, 301, 302 and 308 have the same content: a row of 24 bytes for the files and one for the tables of the inner image. Images without data
 * have only the second one.
 *
 *     0x00  mark: 0 for the files, 1001 for everything that belongs to the tables (8)
 *     0x08  place in the packed image (8)
 *     0x10  size in the packed image, rounded up to 64 KB (8)
 *
 * naps_meta_18.dat describes every file and every block of the inner image. The complete file is one unit of AES-128-XTS with a fixed key. It is a list of
 * records with a header of 16 bytes: name (4 letters, stored backwards), version (1 byte), three zero bytes, size of the content (8 bytes).
 *
 *     phdr 1   1, 0x30, number of packed blocks of 64 KB, 256 KB, 1, 64 KB
 *     file 2   for each file: size (8), number of its first block, count of blocks, mark, 1 for modules
 *     ibcl 1   for each block one byte: 1 for modules, 0xF for everything else. Behind the first 2,048 blocks it also depends on the blocks 2,048 places in
 *              front of it
 *     i2ob 1   for each block: place (8), packed size, size, packed sizes of both halves, number of the packed block of 64 KB, 0, 1, how both halves are stored
 *     i2op 1   for each block: place (8), number of the packed block of 64 KB (8)
 *     ihsh 1   for each block: checksum (8), SHA3-256 of the plain data (32), mark (8)
 *     rhsh 1   for each block: checksum of its first 64 KB (8)
 *     fstr 1   the paths of all files, each with a zero at its end
 *     twek 1   0, number of packed blocks of 64 KB, 0, 0, 0
 *     obdg 1   for each packed block of 64 KB: SHA3-256
 *     pgpl, pgil, pgpi, pgpu 1   the content of naps_meta_300.dat
 *     zero 1   zeros up to a multiple of 16, only when they are needed
 */
internal class NapsData(private val layout: ImageLayout, private val image: ImageResult) {
    private val blocks = layout.blocks

    /** The content of naps_meta_300.dat, 301, 302 and 308. */
    fun createSizes(): ByteArray {
        val tablesSize = (layout.firstTable until blocks.size).sumOf { blocks[it].packedSize.toLong() }
        val sizes = ByteArray(2 * AREA_SIZE)
        sizes.putI64le(0x10, image.tablesOffset)
        sizes.putI64le(AREA_SIZE, TABLES_MARK.toLong())
        sizes.putI64le(AREA_SIZE + 0x08, image.tablesOffset)
        sizes.putI64le(AREA_SIZE + 0x10, (tablesSize + FileSystem.BLOCK_SIZE - 1) / FileSystem.BLOCK_SIZE * FileSystem.BLOCK_SIZE)
        return if (image.tablesOffset > 0) sizes else sizes.copyOfRange(AREA_SIZE, sizes.size)
    }

    /**
     * Writes naps_meta_18.dat. For a large package it has many megabytes, so it is never in memory.
     * @param sizes Result of [createSizes].
     */
    fun writeRecords(target: OutputStream, sizes: ByteArray) {
        val output = EncryptedOutput(target)
        output.record("phdr", 1, numbers(1, 0x30, image.packedBlocks, ImageLayout.UNIT_SIZE, 1, FileSystem.BLOCK_SIZE))
        writeFiles(output)
        writeBlocks(output)
        output.record("fstr", 1, layout.data.sumOf { it.path.length + 1L } + TABLES_NAME.length + 1)
        for (file in layout.data) output.write(zeroTerminated(file.path))
        output.write(zeroTerminated(TABLES_NAME))
        output.record("twek", 1, numbers(0, image.packedBlocks, 0, 0, 0))
        output.record("obdg", 1, image.packedBlocks.toLong() * Sha3.SIZE)
        rows(output, Sha3.SIZE, image.packedBlocks) { i, data, at -> image.digests.copyTo(i, data, at) }
        for (name in listOf("pgpl", "pgil", "pgpi", "pgpu")) output.record(name, 1, sizes)
        val rest = (output.size % 16).toInt()
        if (rest > 0) output.record("zero", 1, ByteArray(16 - rest))
        output.finish()
    }

    private fun writeFiles(output: EncryptedOutput) {
        output.record("file", 2, (layout.data.size + 1L) * FILE_SIZE)
        var first = 0
        rows(output, FILE_SIZE, layout.data.size + 1) { i, data, at ->
            val file = layout.data.getOrNull(i)
            val count = if (file == null) blocks.size - layout.firstTable else ((file.size + ImageLayout.UNIT_SIZE - 1) / ImageLayout.UNIT_SIZE).toInt()
            data.putI64le(at, file?.size ?: layout.tables.size)
            data.putI32le(at + 0x08, if (file == null) layout.firstTable else first)
            data.putI32le(at + 0x0C, count)
            data.putI32le(at + 0x10, if (file == null) TABLES_MARK else 0)
            data.putI32le(at + 0x14, if (file != null && file.isModule) 1 else 0)
            first += count
        }
    }

    private fun writeBlocks(output: EncryptedOutput) {
        // Behind the first 2,048 blocks a module only counts as one when all blocks at the same place in front of it were modules.
        val classes = ByteArray(blocks.size)
        for (i in classes.indices) classes[i] = if (blocks[i].isModule && (i < CLASS_PLACES || classes[i - CLASS_PLACES] == MODULE_CLASS)) MODULE_CLASS else OTHER_CLASS
        output.record("ibcl", 1, classes)

        output.record("i2ob", 1, blocks.size.toLong() * PLACE_SIZE)
        rows(output, PLACE_SIZE, blocks.size) { i, data, at ->
            val block = blocks[i]
            data.putI64le(at, block.offset)
            data.putI32le(at + 0x08, block.packedSize)
            data.putI32le(at + 0x0C, block.size)
            data.putI32le(at + 0x10, block.firstPackedSize)
            data.putI32le(at + 0x14, block.packedSize - block.firstPackedSize)
            data.putI32le(at + 0x18, (block.offset / FileSystem.BLOCK_SIZE).toInt())
            data.putI32le(at + 0x20, 1)
            data.putI32le(at + 0x24, (if (block.isMoved) Int.MIN_VALUE else 0x40000000) or (block.kinds and 15 shl 16) or (block.kinds shr 4 shl 20))
        }
        output.record("i2op", 1, blocks.size.toLong() * POSITION_SIZE)
        rows(output, POSITION_SIZE, blocks.size) { i, data, at ->
            data.putI64le(at, blocks[i].offset)
            data.putI64le(at + 0x08, blocks[i].offset / FileSystem.BLOCK_SIZE)
        }
        output.record("ihsh", 1, blocks.size.toLong() * DIGEST_SIZE)
        rows(output, DIGEST_SIZE, blocks.size) { i, data, at ->
            data.putI64le(at, blocks[i].checksum)
            image.blockDigests.copyTo(i, data, at + 0x08)
            data.putI64le(at + 0x28, if (i >= layout.firstTable) TABLES_MARK.toLong() else 0)
        }
        output.record("rhsh", 1, blocks.size.toLong() * CHECKSUM_SIZE)
        rows(output, CHECKSUM_SIZE, blocks.size) { i, data, at -> data.putI64le(at, blocks[i].shortChecksum) }
    }

    /** Writes rows of the same size, many of them at once. */
    private inline fun rows(output: EncryptedOutput, size: Int, count: Int, write: (index: Int, data: ByteArray, at: Int) -> Unit) {
        val data = ByteArray(size * ROWS_AT_ONCE)
        for (first in 0 until count step ROWS_AT_ONCE) {
            data.fill(0)
            val part = minOf(ROWS_AT_ONCE, count - first)
            for (i in 0 until part) write(first + i, data, i * size)
            output.write(data, 0, part * size)
        }
    }

    private fun numbers(vararg values: Int) = ByteArray(values.size * 4).also { data -> values.forEachIndexed { i, value -> data.putI32le(i * 4, value) } }

    private fun zeroTerminated(text: String) = text.toByteArray(Charsets.US_ASCII).let { it.copyOf(it.size + 1) }

    /** Encrypts everything as one unit of AES-XTS, however large it is. */
    private class EncryptedOutput(private val target: OutputStream) : OutputStream() {
        private val cipher = AesEcb(DATA_KEY, decrypt = false)
        private val data = ByteArray(1 shl 16)
        private val mask = ByteArray(data.size)
        private var used = 0
        private var low: Long
        private var high: Long

        /** Number of bytes until now. */
        var size = 0L
            private set

        init {
            val first = AesEcb(TWEAK_KEY, decrypt = false).process(START_VALUE.copyOf(16))
            low = first.i64le(0)
            high = first.i64le(8)
        }

        /** Writes the header of a record. */
        fun record(name: String, version: Int, size: Long) {
            val header = ByteArray(16)
            for (i in 0 until 4) header[i] = name[3 - i].code.toByte()
            header[4] = version.toByte()
            header.putI64le(8, size)
            write(header)
        }

        fun record(name: String, version: Int, content: ByteArray) {
            record(name, version, content.size.toLong())
            write(content)
        }

        override fun write(value: Int) = write(byteArrayOf(value.toByte()))

        override fun write(source: ByteArray, offset: Int, count: Int) {
            var done = 0
            while (done < count) {
                val part = minOf(count - done, data.size - used)
                System.arraycopy(source, offset + done, data, used, part)
                used += part
                done += part
                if (used == data.size) send()
            }
            size += count
        }

        /** Encrypts the rest, which is a multiple of 16 bytes. */
        fun finish() = send()

        private fun send() {
            for (i in 0 until used step 16) {
                mask.putI64le(i, low)
                mask.putI64le(i + 8, high)
                val carry = (high shr 63) and 0x87
                high = (high shl 1) or (low ushr 63)
                low = (low shl 1) xor carry
            }
            mix()
            cipher.process(data, 0, used, data, 0)
            mix()
            target.write(data, 0, used)
            used = 0
        }

        private fun mix() {
            for (i in 0 until used) data[i] = (data[i].toInt() xor mask[i].toInt()).toByte()
        }
    }

    companion object {
        /** Marks everything that belongs to the tables of the inner image. */
        private const val TABLES_MARK = 1001

        /** The name of these tables in the list of files. */
        private const val TABLES_NAME = "*PFSmetadata"

        // The classes of blocks: modules and everything else.
        private const val MODULE_CLASS: Byte = 0x01
        private const val OTHER_CLASS: Byte = 0x0F

        /** The publishing tools keep the classes of so many blocks and do not clear them for the next ones. */
        private const val CLASS_PLACES = 2048

        // Sizes of the rows.
        private const val AREA_SIZE = 24
        private const val FILE_SIZE = 24
        private const val PLACE_SIZE = 40
        private const val POSITION_SIZE = 16
        private const val DIGEST_SIZE = 48
        private const val CHECKSUM_SIZE = 8

        private const val ROWS_AT_ONCE = 1024

        private val DATA_KEY = parseHex("022DCAF6D111E58F25936EF5469345AB")!!
        private val TWEAK_KEY = parseHex("ADAC163760DA514698C245AB4C9C426C")!!
        private val START_VALUE = parseHex("3CBA107D")!!
    }
}
