// Ported from LibProsperoPkg - A library for building and inspecting PS5 packages.
// Copyright (C) 2026 SvenGDK
// License: GNU General Public License, version 3
package com.psmultitools.core.builder

import com.psmultitools.core.extract.Sha3
import com.psmultitools.core.io.Operation
import com.psmultitools.core.io.RandomSource
import com.psmultitools.core.io.RandomTarget
import com.psmultitools.core.io.UserException
import com.psmultitools.core.io.quietly
import com.psmultitools.core.io.readFully
import com.psmultitools.core.text.mark
import com.psmultitools.core.text.t
import java.io.EOFException
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.ConcurrentLinkedQueue
import java.util.concurrent.Future
import java.util.concurrent.Semaphore

/** What the other parts of a package need to know about the finished image. */
internal class ImageResult(
    /** SHA3-256 of every 64 KB of the image. */
    val digests: DigestList,
    /** CRC-32C of every 64 KB of the image. */
    val checksums: IntList,
    /** SHA3-256 of every block of the plain inner image. */
    val blockDigests: DigestList,
    /** Number of 64 KB blocks of the packed inner image. */
    val packedBlocks: Int,
    /** Place of the tables of the file system in the packed inner image. */
    val tablesOffset: Long,
    /** The content of naps_pkg_layout.dat. */
    val blockTable: ByteArray,
    /** Number of the 64 KB block with the superblock. */
    val superblock: Int,
    /** The hash in the superblock. */
    val superblockSeal: ByteArray,
) {
    /** Size of the image. */
    val size get() = checksums.count.toLong() * FileSystem.BLOCK_SIZE

    /**
     * The sizes of the parts of the only PlayGo chunk, which is everything in front of the container. The first part ends with the first 64 KB of the inner
     * tables, even if these tables need more. An image without data has only one part.
     */
    val parts: List<Long>
        get() {
            val first = tablesOffset + FileSystem.BLOCK_SIZE
            val total = FileSystem.BLOCK_SIZE + size
            return if (tablesOffset > 0) listOf(first, total - first) else listOf(total)
        }
}

/**
 * Writes the image of a package. Several blocks are read and packed at the same time and written in their order, so the size of a package does not matter for
 * the memory. Blocks with the same data are in the package only once. The image of a fake-signed package is not encrypted.
 * @param start Place of the image in [target].
 * @param isPacked False to store all files as they are.
 */
internal class ImageWriter(
    private val layout: ImageLayout,
    private val target: RandomTarget,
    private val start: Long,
    private val isPacked: Boolean,
    private val operation: Operation,
) {
    /** A block on its way through the threads. */
    private class Piece {
        val packed = PackedBlock()
        val digest = ByteArray(Sha3.SIZE)
        var number = 0
        lateinit var block: ImageBlock

        /** The file of the block, and the place of the block in it. Null for the empty area and the tables. */
        var file: OpenFile? = null
        var position = 0L

        /** An earlier block has the same data, so this one was not packed. */
        var isKnown = false
        lateinit var work: Future<Unit>
    }

    private val workers = Workers(countThreads(if (isPacked) MEMORY_TO_PACK else MEMORY_TO_STORE))
    private val output = ImageOutput(target, start, workers)
    private val hashers = ConcurrentLinkedQueue<Sha3>()
    private val packers = ConcurrentLinkedQueue<BlockPacker>()

    /** Packers that may be in use. Without packing only the tables and the empty area need one, so there are fewer than threads. */
    private val freePackers = Semaphore(if (isPacked) workers.threads else minOf(PACKERS_TO_STORE, countThreads(MEMORY_TO_PACK)))
    private val openFiles = ConcurrentHashMap.newKeySet<OpenFile>()
    private val freePieces = ArrayDeque<Piece>()
    private val known = KnownBlocks(layout.blocks.size)
    private val blockDigests = DigestList()

    /** The last block that was added to the image. */
    private var last: ImageBlock? = null

    private fun countThreads(memory: Long) = Workers.countFor(memory, layout.blocks.size * LISTS_FOR_BLOCK)

    /** Writes the complete image and gives the layout its places. */
    fun write(): ImageResult = try {
        writeFiles()
        layout.arrange()
        writeBlocks(layout.firstTable) {}
        layout.complete()
        val packedSize = output.position
        output.finish()
        ImageOutput.checkSize(output.position)

        val packedBlocks = output.checksums.count
        val blockTable = BlockTableWriter.write(layout, packedBlocks)
        output.append(blockTable)
        output.finish()
        val superblock = output.checksums.count
        val seal = OuterTables(output, packedBlocks, packedSize, layout.end, blockTable.size).write()
        ImageResult(output.digests, output.checksums, blockDigests, packedBlocks, layout.blocks[layout.firstTable].offset, blockTable, superblock, seal)
    } finally {
        workers.close()
        for (file in openFiles) file.close()
    }

    /** Packs all files and the empty area. */
    private fun writeFiles() {
        val total = layout.data.sumOf { it.size }
        var done = 0L
        var tenth = 1
        writeBlocks(0) { block ->
            done += block.size
            operation.report(minOf(done, total), maxOf(1, total))
            ImageOutput.checkSize(output.position)
            while (tenth < 10 && done * 10 >= total * tenth) operation.log(t(mark("LibProsperoPkg", "Packed {0} % of the files."), tenth++ * 10))
        }
    }

    /** Packs all blocks from the one with the number [first] on and writes them in their order. */
    private fun writeBlocks(first: Int, onBlock: (ImageBlock) -> Unit) {
        val waiting = ArrayDeque<Piece>()
        var next = first
        var file: OpenFile? = null
        var position = 0L
        while (true) {
            while (next < layout.blocks.size && waiting.size < workers.threads * PIECES_PER_THREAD) {
                operation.throwIfCancelled()
                val block = layout.blocks[next]
                if (block.file == null) {
                    file = null
                } else if (file?.file !== block.file) {
                    file = OpenFile(block.file, openFiles)
                    position = 0
                }
                val piece = freePieces.removeLastOrNull() ?: Piece()
                piece.number = next++
                piece.block = block
                piece.file = file
                piece.position = position
                position += block.size
                piece.work = workers.start { pack(piece) }
                waiting += piece
            }
            val piece = waiting.removeFirstOrNull() ?: return
            piece.work.await()
            operation.throwIfCancelled()
            place(piece)
            onBlock(piece.block)
            freePieces += piece
        }
    }

    /** Reads and packs a block, and notes what the tables need to know about its data. */
    private fun pack(piece: Piece) {
        val block = piece.block
        // Modules stay as they are, because the console maps them into memory. The empty area and the tables are always packed.
        val isStored = block.isModule || !isPacked && block.file != null
        if (isStored) {
            pack(piece, null)
            return
        }
        freePackers.acquire()
        try {
            val packer = packers.poll() ?: BlockPacker()
            pack(piece, packer)
            packers += packer
        } finally {
            freePackers.release()
        }
    }

    private fun pack(piece: Piece, packer: BlockPacker?) {
        val block = piece.block
        val data = packer?.data ?: piece.packed.bytes
        when (block.content) {
            BlockContent.File -> piece.file!!.read(piece.position, data, block.size)
            BlockContent.Empty -> data.fill(0, 0, block.size)
            BlockContent.Tables -> layout.tables.read(block.start - layout.tables.start, data, block.size)
        }
        val hasher = hashers.poll() ?: Sha3()
        hasher.hash(data, 0, block.size, piece.digest)
        hashers += hasher
        piece.isKnown = block.canBeShared && known.contains(piece.digest)
        if (piece.isKnown) return
        setChecksums(block, data)
        if (packer == null) piece.packed.store(block.size) else packer.pack(block.size, piece.packed)
    }

    /** Gives a block its place behind the last one, or the place of an earlier block with the same data. */
    private fun place(piece: Piece) {
        val block = piece.block
        blockDigests.add(piece.digest)
        if (block.canBeShared) {
            val earlier = known.find(piece.digest)
            if (earlier >= 0) {
                block.shareWith(layout.blocks[earlier])
                return
            }
            known.add(piece.digest, piece.number)
        }

        val packed = piece.packed
        if (last?.let { block.isInAreaOf(it) } == false) output.fillBlock()
        last = block
        val free = packed.bytesInFront(output.position)
        block.isMoved = free > 0
        output.append(ByteArray(free))
        block.offset = output.position
        block.packedSize = packed.size
        block.firstPackedSize = packed.firstSize
        block.kinds = packed.kinds
        output.append(packed.bytes, 0, packed.size)
    }

    /**
     * The checksums of a plain block: the one of all its data and the one of its first 64 KB. Data that is shorter than 64 KB counts for the second one
     * as if zeros were behind it.
     */
    private fun setChecksums(block: ImageBlock, data: ByteArray) {
        var sum = 0L
        var sums = 0L
        val length = minOf(block.size, FileSystem.BLOCK_SIZE)
        for (i in 0 until length) {
            sum += data[i].toInt() and 0xFF
            sums += sum
        }
        block.shortChecksum = (sums + sum * (FileSystem.BLOCK_SIZE - length) shl 25) xor sum
        for (i in length until block.size) {
            sum += data[i].toInt() and 0xFF
            sums += sum
        }
        block.checksum = (sums + block.size shl 32) or (sum and 0xFFFFFFFFL)
    }

    /** A file that is opened for its first block and closed after its last one. Several threads read it at the same time. */
    private class OpenFile(val file: ImageFile, private val openFiles: MutableSet<OpenFile>) {
        private var source: RandomSource? = null
        private var blocks = ((file.size + ImageLayout.UNIT_SIZE - 1) / ImageLayout.UNIT_SIZE).toInt()

        init {
            openFiles += this
        }

        fun read(position: Long, target: ByteArray, count: Int) {
            val source = synchronized(this) { source ?: file.source.open().also { source = it } }
            try {
                source.readFully(position, target, 0, count)
            } catch (error: EOFException) {
                throw UserException(t(mark("LibProsperoPkg", "'{0}' got smaller during the build."), file.path), error)
            }
            synchronized(this) { if (--blocks == 0) close() }
        }

        fun close() = synchronized(this) {
            quietly { source?.close() }
            source = null
            openFiles -= this
        }
    }

    private companion object {
        /** Blocks that wait for their turn keep the threads busy when some blocks take longer than others. */
        const val PIECES_PER_THREAD = 3

        // What a thread and its blocks need.
        const val MEMORY_TO_PACK = 30L shl 20
        const val MEMORY_TO_STORE = 6L shl 20
        const val PACKERS_TO_STORE = 2

        /** Bytes that the lists of all blocks need for each one. */
        const val LISTS_FOR_BLOCK = 320L
    }
}
