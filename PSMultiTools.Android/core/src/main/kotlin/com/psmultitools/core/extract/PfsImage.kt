// The file system of PS4 and PS5 packages.
//
// Ported from LibOrbisPkg, Copyright (c) 2018-2020 Maxton. License: LGPL-3.0
// Ported from LibProsperoPkg - A library for building and inspecting PS5 packages.
// Copyright (C) 2026 SvenGDK. License: GPL-3.0
package com.psmultitools.core.extract

import com.psmultitools.core.io.Operation
import com.psmultitools.core.io.RandomSource
import com.psmultitools.core.io.i32le
import com.psmultitools.core.io.i64le
import com.psmultitools.core.io.u16le
import com.psmultitools.core.io.u32le
import com.psmultitools.core.io.zeroTerminated
import com.psmultitools.core.text.mark
import com.psmultitools.core.text.t

/** The first bytes of an image. They tell where its nodes are and whether it is encrypted. */
internal class PfsSuperblock private constructor(head: ByteArray) {
    private val mode = head.u16le(0x1C)
    val isPs4: Boolean = head.i64le(0) == PS4
    val isSigned: Boolean get() = mode and 1 != 0
    val isEncrypted: Boolean get() = mode and 4 != 0
    val hasLargeNumbers: Boolean get() = mode and 2 != 0
    val blockSize: Long = head.u32le(0x20)
    val nodeCount: Long = head.i64le(0x30)
    val nodeBlocks: Long = head.i64le(0x40)

    /** Blocks between the superblock and the nodes. They have the signatures of the nodes. */
    val listBlocks: Int = (0 until 5).count { head.i32le(0x50 + 0x248 + it * 40 + 32) > 0 }

    /** The bytes that the keys of the image are made of. */
    val seed: ByteArray = head.copyOfRange(SEED, SEED + SEED_SIZE)

    companion object {
        const val PS4 = 1L
        const val PS5 = 2L

        /** Place and size of the seed in the superblock. */
        const val SEED = 0x370
        const val SEED_SIZE = 16
        private const val MAGIC = 20130315L

        /** Fails when there is no superblock of this version at the place. */
        fun read(image: RandomSource, place: Long, version: Long): PfsSuperblock {
            val head = ByteArray(0x400)
            image.readPadded(place, head, 0, head.size)
            if (head.i64le(0) != version || head.i64le(8) != MAGIC) throw DamagedImageException(t(mark("LibProsperoPkg", "This is not a PFS image.")))
            return PfsSuperblock(head)
        }
    }
}

/** What the nodes of an image tell about the place of the files. */
internal enum class PfsLayout {
    /** The numbers of all blocks. */
    Blocks,

    /** The number of the first block. The next ones always follow it, whatever the lists in the image say. */
    FirstBlock,

    /** The place in bytes. */
    Places,
}

/**
 * A file of an image.
 * @property path Path below the root of the application, for example "data/level.bin".
 * @property size Bytes that the image holds for it.
 * @property plainSize Size after decompression, when the file is compressed on its own.
 * @property start Place of its first byte in the image.
 */
internal class PfsFile(val path: String, val size: Long, val plainSize: Long, val isCompressed: Boolean, val start: Long, private val blocks: IntArray?, private val blockSize: Int) {
    val name: String get() = path.substringAfterLast('/')

    /** Size of the file after it was extracted. */
    val contentSize: Long get() = if (isCompressed) plainSize else size

    /** The bytes as they are in the image. */
    fun open(image: RandomSource, size: Long = this.size): RandomSource = if (blocks == null) ImageRange(image, start, size) else ImageBlocks(image, blocks, blockSize, size)
}

/**
 * The files and folders of an image.
 * @property files The files of the application: first the ones of a folder, then the ones of the folders in it.
 * @property folders All folders below the root of the application.
 * @property emptyFolders The folders without files and other folders.
 */
internal class PfsImage private constructor(val files: List<PfsFile>, val folders: List<String>, val emptyFolders: List<String>) {
    /** A file by its path. */
    fun file(path: String): PfsFile? = files.firstOrNull { it.path == path }

    private class Folder(val node: Int, val path: String, val level: Int)

    /** Reads the nodes and folders. The nodes stand in arrays, because games can have some hundred thousand files. */
    private class Reader(private val image: RandomSource, private val superblock: PfsSuperblock, private val layout: PfsLayout) {
        private val blockSize = superblock.blockSize.toInt()
        private val block = ByteArray(blockSize)
        private val count = superblock.nodeCount.toInt()
        private val flags = IntArray(count)
        private val sizes = LongArray(count)
        private val plainSizes = LongArray(count)
        private val blockCounts = LongArray(count)

        /** Places in bytes. */
        private val starts = LongArray(count)
        private val visited = BooleanArray(count)

        /** The numbers of the first 12 blocks and of two lists, for files whose blocks may not follow each other. */
        private val lists = arrayOfNulls<IntArray>(count)

        val files = ArrayList<PfsFile>()
        val emptyFolders = ArrayList<String>()

        /** Reads all nodes. They are behind the superblock. */
        fun readNodes(place: Long) {
            val nodeSize = nodeSizeOf(superblock, layout)
            val perBlock = blockSize / nodeSize
            var position = place + blockSize * (1L + if (layout == PfsLayout.Places) 0 else superblock.listBlocks)
            var number = 0
            while (number < count) {
                image.readPadded(position, block, 0, blockSize)
                val end = minOf(count, number + perBlock)
                var at = 0
                while (number < end) {
                    readNode(number++, at, nodeSize)
                    at += nodeSize
                }
                position += blockSize
            }
        }

        private fun readNode(number: Int, at: Int, nodeSize: Int) {
            flags[number] = block.i32le(at + 4)
            sizes[number] = block.i64le(at + 8)
            plainSizes[number] = block.i64le(at + 0x10)
            if (layout == PfsLayout.Places) {
                blockCounts[number] = (sizes[number] + blockSize - 1) / blockSize
                starts[number] = block.i64le(at + 0x60)
                return
            }
            blockCounts[number] = block.u32le(at + 0x60)
            // Signed nodes have a signature with 32 bytes in front of every number. The large ones use 64 bits for a number.
            val first: Int
            val step: Int
            when (nodeSize) {
                NODE_SIZE -> { first = at + 0x64; step = 4 }
                SIGNED_NODE_SIZE -> { first = at + 0x64 + SIGNATURE; step = SIGNATURE + 4 }
                else -> { first = at + 0x68 + SIGNATURE; step = SIGNATURE + 8 }
            }
            starts[number] = block.i32le(first) * superblock.blockSize
            if (layout == PfsLayout.Blocks && blockCounts[number] > 1 && block.i32le(first + step) != -1 && (superblock.isSigned || superblock.isPs4)) {
                lists[number] = IntArray(DIRECT + 2) { block.i32le(first + it * step) }
            }
        }

        /** Adds the files of a folder to [files] and returns the folders in it. */
        fun readFolder(folder: Folder, isTable: Boolean): List<Folder> {
            val node = folder.node
            checkNode(node)
            // Folders with places can have no content at all. The first block of all images is the superblock.
            val isInside = if (layout == PfsLayout.Places) starts[node] >= 0 && blockCounts[node] >= 0 && blockCounts[node] <= image.size / blockSize
            else starts[node] >= blockSize && blockCounts[node] in 1..image.size / blockSize + 1 - starts[node] / blockSize
            if (!isInside || folder.level > MOST_LEVELS || visited[node]) {
                throw DamagedImageException(t(mark("LibProsperoPkg", "The image is damaged. The folder with the node {0} cannot be read."), Integer.toUnsignedString(node)))
            }
            visited[node] = true
            val inside = ArrayList<Folder>()
            val filesBefore = files.size
            for (i in 0 until blockCounts[node]) {
                image.readPadded(starts[node] + i * blockSize, block, 0, blockSize)
                var at = 0
                while (blockSize - at > ENTRY_SIZE) {
                    val entrySize = block.i32le(at + 12)
                    if (entrySize <= ENTRY_SIZE) break
                    val type = block.i32le(at + 4)
                    if (type == FOLDER || type == FILE && !isTable) {
                        val child = block.i32le(at)
                        val nameLength = block.i32le(at + 8).coerceIn(0, blockSize - at - ENTRY_SIZE)
                        val name = block.zeroTerminated(at + ENTRY_SIZE, nameLength)
                        if (name.all { it == '/' || it == '\\' }) throw damaged()
                        val path = folder.path + name
                        if (type == FOLDER) inside.add(Folder(child, "$path/", folder.level + 1)) else files.add(fileOf(child, path))
                    }
                    at += minOf(entrySize, blockSize - at)
                }
            }
            if (inside.isEmpty() && files.size == filesBefore && folder.path.isNotEmpty()) emptyFolders.add(folder.path.dropLast(1))
            return inside
        }

        private fun checkNode(node: Int) {
            if (node !in 0 until count) throw DamagedImageException(t(mark("LibProsperoPkg", "The image is damaged. It has no node {0}."), Integer.toUnsignedString(node)))
        }

        private fun fileOf(node: Int, path: String): PfsFile {
            checkNode(node)
            val isCompressed = layout != PfsLayout.Places && flags[node] and 1 != 0
            if (sizes[node] < 0 || isCompressed && plainSizes[node] < 0) throw damaged()
            return PfsFile(path, sizes[node], plainSizes[node], isCompressed, starts[node], lists[node]?.let { readBlocks(it, blockCounts[node]) }, blockSize)
        }

        /**
         * The numbers of the blocks of a file, or null when they follow each other. The first 12 numbers are in the node, the next ones in a list,
         * and the rest in a list of lists. Each number is behind a signature with 32 bytes.
         */
        private fun readBlocks(list: IntArray, count: Long): IntArray? {
            val perList = blockSize / LIST_ENTRY
            // Lists without signatures are not known. An image with them is damaged, like a file with more blocks than there are.
            if (!superblock.isSigned || count > image.size / blockSize + 1 || count > DIRECT + perList + perList.toLong() * perList) throw damaged()
            val numbers = IntArray(count.toInt()) { if (it < DIRECT) list[it] else 0 }
            val entries = ByteArray(blockSize)
            var filled = DIRECT
            if (filled < numbers.size) filled = readList(list[DIRECT], entries, numbers, filled)
            if (filled < numbers.size) {
                val outer = ByteArray(blockSize)
                image.readPadded(list[DIRECT + 1] * superblock.blockSize, outer, 0, blockSize)
                var at = SIGNATURE
                while (filled < numbers.size) {
                    filled = readList(outer.i32le(at), entries, numbers, filled)
                    at += LIST_ENTRY
                }
            }
            return if ((1 until numbers.size).all { numbers[it] == numbers[it - 1] + 1 }) null else numbers
        }

        private fun readList(place: Int, entries: ByteArray, numbers: IntArray, from: Int): Int {
            image.readPadded(place * superblock.blockSize, entries, 0, blockSize)
            val count = minOf(blockSize / LIST_ENTRY, numbers.size - from)
            for (i in 0 until count) numbers[from + i] = entries.i32le(i * LIST_ENTRY + SIGNATURE)
            return from + count
        }

        private fun damaged() = DamagedImageException(t(mark("LibProsperoPkg", "The file system of the package is damaged.")))
    }

    companion object {
        private const val FILE = 2
        private const val FOLDER = 3

        // Sizes of a node. Signed images have larger ones.
        private const val NODE_SIZE = 0xA8
        private const val SIGNED_NODE_SIZE = 0x2C8
        private const val LARGE_NODE_SIZE = 0x310

        /** An entry of a folder has 16 bytes and its name. */
        private const val ENTRY_SIZE = 16
        private const val DIRECT = 12
        private const val SIGNATURE = 32
        private const val LIST_ENTRY = SIGNATURE + 4

        /** Folders of a damaged image can be endless. */
        private const val MOST_LEVELS = 250

        /** More nodes than any game has, so a damaged number does not take all the memory. */
        private const val MOST_NODES = 1L shl 22

        private fun nodeSizeOf(superblock: PfsSuperblock, layout: PfsLayout): Int =
            if (layout == PfsLayout.Places || !superblock.isSigned) NODE_SIZE else if (superblock.hasLargeNumbers) LARGE_NODE_SIZE else SIGNED_NODE_SIZE

        /**
         * Reads the nodes and folders of an image that is not encrypted, or not any more.
         * @param place Place of the superblock. It is 0 for most images, but it can also be behind the files.
         */
        fun read(image: RandomSource, superblock: PfsSuperblock, operation: Operation, place: Long = 0, layout: PfsLayout = PfsLayout.Blocks): PfsImage {
            val size = superblock.blockSize
            val isFine = size in 0x1000..0x1000000 && size and (size - 1) == 0L && superblock.nodeCount in 1..MOST_NODES
            if (!isFine || layout != PfsLayout.Places && (superblock.nodeCount - 1) / (size / nodeSizeOf(superblock, layout)) >= superblock.nodeBlocks) {
                throw DamagedImageException(t(mark("LibProsperoPkg", "The superblock of the image is damaged.")))
            }
            val reader = Reader(image, superblock, layout)
            reader.readNodes(place)

            // The root of the image has the tables of the file system and the root of the application.
            val root = reader.readFolder(Folder(0, "", 0), isTable = true).firstOrNull { it.path == "uroot/" }
                ?: throw DamagedImageException(t(mark("LibProsperoPkg", "The image has no root folder.")))
            val folders = ArrayList<String>()
            val waiting = ArrayList<Folder>()
            waiting.add(Folder(root.node, "", 1))
            while (waiting.isNotEmpty()) {
                operation.throwIfCancelled()
                val folder = waiting.removeAt(waiting.size - 1)
                if (folder.path.isNotEmpty()) folders.add(folder.path.dropLast(1))
                waiting.addAll(reader.readFolder(folder, isTable = false).asReversed())
            }
            return PfsImage(reader.files, folders, reader.emptyFolders)
        }
    }
}
