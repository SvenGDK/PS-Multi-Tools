// Ported from LibProsperoPkg - A library for building and inspecting PS5 packages.
// Copyright (C) 2026 SvenGDK. License: GPL-3.0
package com.psmultitools.core.extract

import com.psmultitools.core.io.Operation
import com.psmultitools.core.io.RandomSource
import com.psmultitools.core.text.Texts
import com.psmultitools.core.text.mark
import com.psmultitools.core.text.t
import java.io.EOFException

/**
 * The inner image of a PS5 package that has a block table. It begins with the packed files, and the tables of its file system are packed at its end.
 * Several threads can read at the same time.
 * @param image The packed image.
 */
internal class InnerImage(private val image: RandomSource, private val table: BlockTable, works: Pool<KrakenWork>, operation: Operation) {
    /** A block cannot be read. The message says why, null for a wrong place in the table. */
    private class BlockException(message: String?, cause: Throwable? = null) : Exception(message, cause)

    /** The bytes of the image without compression. The gaps between the files cannot be read. */
    private val plain = object : RandomSource {
        override val size: Long get() = table.imageSize

        override fun read(position: Long, buffer: ByteArray, offset: Int, count: Int): Int {
            if (position >= size) return -1
            val wanted = minOf(count.toLong(), size - position).toInt()
            var number = table.find(position)
            var done = 0
            while (done < wanted) {
                val inside = if (number < table.count) position + done - table.start(number) else -1
                if (inside < 0) throw EOFException()
                val blockSize = table.size(number)
                val part = minOf(blockSize - inside.toInt(), wanted - done)
                if (part == blockSize) readBlock(number, buffer, offset + done) else cache.copy(number.toLong(), inside.toInt(), buffer, offset + done, part)
                done += part
                number++
            }
            return wanted
        }
    }

    private val blocks = KrakenBlocks(image, works)
    private val cache = BlockCache(CACHED_BLOCKS, KrakenDecoder.BLOCK_SIZE) { number, target -> readBlock(number.toInt(), target, 0) }

    /** All files and folders. The sizes and places are the ones of the image without compression. */
    val tree: PfsImage = try {
        PfsImage.read(plain, PfsSuperblock.read(plain, table.tablesStart, PfsSuperblock.PS5), operation, table.tablesStart, PfsLayout.Places)
    } catch (error: BlockException) {
        val reason = error.message ?: t(mark("LibProsperoPkg", "The package is damaged or not complete."))
        throw DamagedImageException(Texts.sentences(t(mark("LibProsperoPkg", "The file system of the package is damaged.")), reason), error)
    } catch (error: UnreadableFileException) {
        throw DamagedImageException(t(mark("LibProsperoPkg", "The package was built with an old version of LibProsperoPkg that did not store how its data is packed.")), error)
    }

    /** Opens a file. Every block belongs to one file only. When the blocks do not fit to the file, it cannot be read. */
    fun open(file: PfsFile): RandomSource {
        if (!table.hasPart(file.start, file.size)) throw UnreadableFileException()
        val part = ImageRange(plain, file.start, file.size)
        return object : RandomSource {
            override val size: Long get() = part.size

            override fun read(position: Long, buffer: ByteArray, offset: Int, count: Int): Int = try {
                part.read(position, buffer, offset, count)
            } catch (error: BlockException) {
                val name = "'${file.path}'"
                throw DamagedImageException(
                    error.message?.let { t(mark("LibProsperoPkg", "{0} is damaged. {1}"), name, it) }
                        ?: t(mark("LibProsperoPkg", "{0} is damaged. The block table points outside of the image."), name),
                    error,
                )
            }
        }
    }

    private fun readBlock(number: Int, target: ByteArray, offset: Int) {
        val place = table.place(number)
        val packedSize = table.packedSize(number)
        val size = table.size(number)
        if (place + packedSize > image.size) throw BlockException(null)
        val result = try {
            // The file system has no difference literals. A wrong guess would be noticed when it is read.
            if (table.isOld) blocks.readOld(place, packedSize, table.firstPackedSize(number), table.start(number) >= table.tablesStart, target, offset, size, table.pattern(number))
            else blocks.read(place, packedSize, table.firstPackedSize(number), table.flags(number), target, offset, size, table.pattern(number))
        } catch (error: DamagedImageException) {
            throw BlockException(error.message, error)
        } ?: throw UnreadableFileException()
        if (result != KrakenResult.Success) throw BlockException(t(mark("LibProsperoPkg", "A packed block is damaged.")))
    }

    private companion object {
        /** Extraction reads whole blocks. The cache is for the tables of the file system and for the start of a file. */
        const val CACHED_BLOCKS = 4
    }
}
