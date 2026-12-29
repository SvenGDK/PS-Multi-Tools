// Ported from LibProsperoPkg - A library for building and inspecting PS5 packages.
// Copyright (C) 2026 SvenGDK
// License: GNU General Public License, version 3
package com.psmultitools.core.builder

import com.psmultitools.core.extract.Sha3
import com.psmultitools.core.io.putI32le
import com.psmultitools.core.io.putI64le

/**
 * The tables of the outer file system. It has two files, the packed inner image and the table of its blocks, and keeps a hash of every block of 64 KB.
 *
 * Order of the blocks: both files, superblock, nodes, list of the root, table of paths, lists of further blocks, list of the folder with the files.
 *
 * A node has room for the hashes and numbers of 12 blocks. The next 1,820 are in a list of their own, all others in lists that are found through one more
 * list:
 *
 *     node     12 blocks, list, list of lists
 *     list     1,820 entries of 36 bytes: hash (32) and number (4) of a block
 *
 * @param output Has both files, and gets the tables.
 * @param imageBlocks Number of blocks of the packed inner image.
 * @param imageSize Size of the packed inner image.
 * @param plainSize Size of the plain inner image.
 * @param tableSize Size of the table with the blocks of the image.
 */
internal class OuterTables(private val output: ImageOutput, private val imageBlocks: Int, private val imageSize: Long, private val plainSize: Long, private val tableSize: Int) {
    /** A list with the hashes and numbers of blocks. The list of lists names other lists, which follow it. */
    private inner class BlockList(private val first: Int, private val count: Int, private val namesLists: Boolean) {
        val digest: ByteArray by lazy(LazyThreadSafetyMode.NONE) { Sha3.of(toBytes()) }

        fun toBytes(): ByteArray {
            val block = ByteArray(FileSystem.BLOCK_SIZE)
            for (i in 0 until count) {
                val entry = i * ENTRY_SIZE
                if (namesLists) lists[first + i].digest.copyInto(block, entry) else output.digests.copyTo(first + i, block, entry)
                block.putI32le(entry + Sha3.SIZE, if (namesLists) firstList + first + i else first + i)
            }
            return block
        }
    }

    private val superblock = output.checksums.count
    private val nodes = superblock + 1
    private val root = superblock + 2
    private val pathTable = superblock + 3
    private val firstList = superblock + 4
    private val lists = ArrayList<BlockList>()

    /** Writes all blocks behind both files. The first one is the superblock. Returns its own hash, which is a part of it. */
    fun write(): ByteArray {
        val nodeBlock = ByteArray(FileSystem.BLOCK_SIZE)
        writeFile(nodeBlock, IMAGE_NODE, 0, imageBlocks, imageSize, plainSize)
        writeFile(nodeBlock, TABLE_NODE, imageBlocks, superblock - imageBlocks, tableSize.toLong(), tableSize.toLong())

        val rootBlock = listOf(PATH_TABLE_NODE to PATH_TABLE_NAME, FOLDER_NODE to FOLDER_NAME)
        val rootList = writeList(rootBlock, listOf(FileSystem.FILE_ENTRY, FileSystem.FOLDER_ENTRY))
        val folderList = writeList(
            listOf(FOLDER_NODE to ".", FOLDER_NODE to "..", IMAGE_NODE to IMAGE_NAME, TABLE_NODE to BlockTableWriter.FILE_NAME),
            listOf(FileSystem.DOT_ENTRY, FileSystem.DOTS_ENTRY, FileSystem.FILE_ENTRY, FileSystem.FILE_ENTRY),
        )
        val paths = PathTable().apply {
            addNode(IMAGE_NAME, IMAGE_NODE, isFolder = false, isSystem = false, file = 0)
            addNode(BlockTableWriter.FILE_NAME, TABLE_NODE, isFolder = false, isSystem = false, file = 1)
        }.toBytes()
        val pathBlock = paths.copyOf(FileSystem.BLOCK_SIZE)

        val folder = firstList + lists.size
        val blockSize = FileSystem.BLOCK_SIZE.toLong()
        writeSmall(nodeBlock, ROOT_NODE, FOLDER_MODE, 1, INTERNAL_FLAGS, blockSize, rootList, root)
        writeSmall(nodeBlock, PATH_TABLE_NODE, FILE_MODE, 1, INTERNAL_FLAGS, paths.size.toLong(), pathBlock, pathTable)
        writeSmall(nodeBlock, FOLDER_NODE, FOLDER_MODE, 3, FOLDER_FLAGS, blockSize, folderList, folder)

        val first = createSuperblock(nodeBlock, folder + 1L)
        output.append(first)
        output.append(nodeBlock)
        output.append(rootList)
        output.append(pathBlock)
        for (list in lists) output.append(list.toBytes())
        output.append(folderList)
        output.finish()
        return first.copyOfRange(SEAL, SEAL + Sha3.SIZE)
    }

    private fun writeList(entries: List<Pair<Int, String>>, types: List<Int>): ByteArray {
        val block = ByteArray(FileSystem.BLOCK_SIZE)
        var at = 0
        entries.forEachIndexed { i, (node, name) ->
            FileSystem.writeEntry(block, at, node, types[i], name)
            at += FileSystem.entrySize(name)
        }
        return block
    }

    private fun writeNode(target: ByteArray, node: Int, mode: Int, links: Int, flags: Int, size: Long, plainSize: Long, blocks: Int) {
        FileSystem.writeNode(target, node * NODE_SIZE, mode, links, flags, size, plainSize)
        target.putI32le(node * NODE_SIZE + 0x60, blocks)
    }

    /** Names a block in a node. The places behind the direct ones are for the lists. */
    private fun nameBlock(target: ByteArray, node: Int, place: Int, digest: ByteArray, block: Int) {
        val entry = node * NODE_SIZE + FIRST_BLOCK + place * ENTRY_SIZE
        digest.copyInto(target, entry)
        target.putI32le(entry + Sha3.SIZE, block)
    }

    /** Writes the node of something that has only one block. */
    private fun writeSmall(target: ByteArray, node: Int, mode: Int, links: Int, flags: Int, size: Long, block: ByteArray, number: Int) {
        writeNode(target, node, mode, links, flags, size, size, 1)
        nameBlock(target, node, 0, Sha3.of(block), number)
    }

    /** Names all blocks of a file in its node and in as many lists as needed. */
    private fun writeFile(target: ByteArray, node: Int, first: Int, count: Int, size: Long, plainSize: Long) {
        writeNode(target, node, FILE_MODE, 1, FILE_FLAGS, size, plainSize, count)
        for (i in 0 until minOf(count, DIRECT_BLOCKS)) nameBlock(target, node, i, output.digests[first + i], first + i)

        var next = first + DIRECT_BLOCKS
        val end = first + count
        if (next >= end) return
        lists += BlockList(next, minOf(ENTRIES_PER_LIST, end - next), false)
        nameBlock(target, node, DIRECT_BLOCKS, lists.last().digest, firstList + lists.size - 1)
        next += ENTRIES_PER_LIST
        if (next >= end) return

        // The list of lists is in front of the lists it names.
        val number = lists.size
        lists += BlockList(number + 1, (end - next + ENTRIES_PER_LIST - 1) / ENTRIES_PER_LIST, true)
        while (next < end) {
            lists += BlockList(next, minOf(ENTRIES_PER_LIST, end - next), false)
            next += ENTRIES_PER_LIST
        }
        nameBlock(target, node, DIRECT_BLOCKS + 1, lists[number].digest, firstList + number)
    }

    /** The hash of the superblock covers its first 0x5A0 bytes. The place of the hash itself counts as zeros. */
    private fun createSuperblock(nodeBlock: ByteArray, blocks: Long): ByteArray {
        val block = ByteArray(FileSystem.BLOCK_SIZE)
        FileSystem.writeSuperblock(block, 0x0D, NODE_COUNT, blocks, 1, 0)
        Sha3.of(nodeBlock).copyInto(block, FileSystem.LIST_BLOCKS)
        block.putI64le(FileSystem.LIST_BLOCKS + Sha3.SIZE, nodes.toLong())
        block.putI32le(0x36C, 1)
        PLAIN_IMAGE_SEED.toByteArray(Charsets.US_ASCII).copyInto(block, 0x370)
        Sha3().hash(block, 0, 0x5A0).copyInto(block, SEAL)
        return block
    }

    companion object {
        /** kstuff only accepts an image with this seed, and it is never encrypted. */
        const val PLAIN_IMAGE_SEED = "PPRPLAIN-NOAUTH!"

        const val IMAGE_NAME = "pfs_image.dat"
        private const val PATH_TABLE_NAME = "inode_flat_path_table"
        private const val FOLDER_NAME = "uroot"

        private const val ENTRY_SIZE = Sha3.SIZE + 4
        private const val ENTRIES_PER_LIST = FileSystem.BLOCK_SIZE / ENTRY_SIZE
        private const val DIRECT_BLOCKS = 12

        /** The largest file a node can describe. */
        const val MOST_BLOCKS = DIRECT_BLOCKS + ENTRIES_PER_LIST + ENTRIES_PER_LIST.toLong() * ENTRIES_PER_LIST

        private const val ROOT_NODE = 0
        private const val PATH_TABLE_NODE = 1
        private const val FOLDER_NODE = 2
        private const val IMAGE_NODE = 3
        private const val TABLE_NODE = 4
        private const val NODE_COUNT = 5L
        private const val NODE_SIZE = 0x2C8

        /** Place of the first block in a node. */
        private const val FIRST_BLOCK = 0x64

        /** Place of the hash in the superblock. */
        private const val SEAL = 0x380

        private const val FOLDER_MODE = 0x416D
        private const val FILE_MODE = 0x816D
        private const val INTERNAL_FLAGS = 0x2000C
        private const val FOLDER_FLAGS = 0x000C
        private const val FILE_FLAGS = 0x000D
    }
}
