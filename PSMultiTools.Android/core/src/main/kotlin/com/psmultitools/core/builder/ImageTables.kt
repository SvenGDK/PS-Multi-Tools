// Ported from LibProsperoPkg - A library for building and inspecting PS5 packages.
// Copyright (C) 2026 SvenGDK
// License: GNU General Public License, version 3
package com.psmultitools.core.builder

import com.psmultitools.core.io.putI32le
import com.psmultitools.core.io.putI64le

/**
 * The tables of the file system behind the files, whole blocks of 64 KB. Every folder has a block of its own, so all of them together can be larger than
 * the memory. A block is made when it is needed.
 * @param start Place of the tables in the plain image.
 * @param owners The number of the node of every file by its number in the order of the data, -1 for gaps.
 */
internal class ImageTables(private val layout: ImageLayout, val start: Long, owners: List<Int>) {
    /** The parts behind the superblock and the nodes: the list of the root, both tables of paths, the table of the files, and one list for every folder. */
    private val rootList = listOf(layout.nodes[1], layout.nodes[2], layout.nodes[3], layout.root)
    private val pathTable: ByteArray
    private val sizeTable: ByteArray
    private val ownerTable: ByteArray

    /** Size of each part. The part with a number belongs to the node with the same number. */
    private val sizes: IntArray

    /** Number of the first block of each part, and the number of blocks as the last one. */
    private val firstBlocks: IntArray

    /** Number of blocks with nodes. */
    val nodeBlocks = (layout.nodes.size + NODES_PER_BLOCK - 1) / NODES_PER_BLOCK

    init {
        val paths = PathTable()
        for (i in ImageLayout.FIXED_NODES + 1 until layout.nodes.size) {
            val node = layout.nodes[i]
            paths.addNode(node.path, node.number, node is ImageFolder, node.isSystem, (node as? ImageFile)?.id ?: 0, node is ImageFile && node.size == 0L)
        }
        pathTable = paths.toBytes()

        // Files in sce_sys have no size here.
        val fileSizes = PathTable()
        for (i in ImageLayout.FIXED_NODES + layout.folders.size until layout.nodes.size) {
            val file = layout.nodes[i] as ImageFile
            if (!file.isSystem) fileSizes.addSize(file.path, file.size, file.id)
        }
        sizeTable = fileSizes.toBytes()

        ownerTable = ByteArray((owners.size + 1) * 4)
        ownerTable.putI32le(0, owners.size)
        owners.forEachIndexed { i, owner -> ownerTable.putI32le((i + 1) * 4, owner) }

        sizes = IntArray(ImageLayout.FIXED_NODES + layout.folders.size)
        sizes[0] = placeEntries(rootList, 0)
        sizes[1] = pathTable.size
        sizes[2] = sizeTable.size
        sizes[3] = ownerTable.size
        layout.folders.forEachIndexed { i, folder -> sizes[ImageLayout.FIXED_NODES + i] = placeEntries(entriesOf(folder), FIRST_ENTRY) }

        // Each part has blocks of its own.
        firstBlocks = IntArray(sizes.size + 1)
        firstBlocks[0] = 1 + nodeBlocks
        for (i in sizes.indices) {
            layout.nodes[i].start = start + firstBlocks[i].toLong() * FileSystem.BLOCK_SIZE
            firstBlocks[i + 1] = firstBlocks[i] + maxOf(1, (sizes[i] + FileSystem.BLOCK_SIZE - 1) / FileSystem.BLOCK_SIZE)
        }
    }

    /** Size of all tables. The number of blocks is even. */
    val size: Long = (firstBlocks.last() + 1) / 2 * 2L * FileSystem.BLOCK_SIZE

    /** Size of the list of a folder or of one of the tables. */
    fun sizeOf(node: ImageNode): Int = sizes[node.number]

    /** Fills [target] with [count] bytes from a place on that is a multiple of 64 KB. Several threads can do it at the same time. */
    fun read(position: Long, target: ByteArray, count: Int) {
        target.fill(0, 0, count)
        for (done in 0 until count step FileSystem.BLOCK_SIZE) writeBlock(((position + done) / FileSystem.BLOCK_SIZE).toInt(), target, done)
    }

    private fun writeBlock(block: Int, target: ByteArray, offset: Int) {
        if (block == 0) {
            writeSuperblock(target, offset)
        } else if (block <= nodeBlocks) {
            val first = (block - 1) * NODES_PER_BLOCK
            for (i in first until minOf(first + NODES_PER_BLOCK, layout.nodes.size)) writeNode(layout.nodes[i], target, offset + (i - first) * NODE_SIZE)
        } else if (block < firstBlocks.last()) {
            var part = firstBlocks.binarySearch(block)
            if (part < 0) part = -part - 2
            val from = (block - firstBlocks[part]) * FileSystem.BLOCK_SIZE
            when (part) {
                0 -> writeEntries(rootList, from, target, offset)
                1 -> copy(pathTable, from, target, offset)
                2 -> copy(sizeTable, from, target, offset)
                3 -> copy(ownerTable, from, target, offset)
                else -> writeFolder(layout.folders[part - ImageLayout.FIXED_NODES], from, target, offset)
            }
        }
    }

    private fun copy(table: ByteArray, from: Int, target: ByteArray, offset: Int) {
        System.arraycopy(table, from, target, offset, minOf(FileSystem.BLOCK_SIZE, table.size - from))
    }

    // ---- Lists of folders ----

    /** All folders and files of a folder in the order of its list. */
    private fun entriesOf(folder: ImageFolder): List<ImageNode> = folder.folders + folder.files

    /**
     * Gives the entries their places in the list of a folder. An entry never reaches the border of a block. When it would, it moves to the next block,
     * and the entry in front of it takes the rest of the old one. Returns the size of the list, which is a multiple of 64 KB.
     */
    private fun placeEntries(entries: List<ImageNode>, start: Int): Int {
        var end = start
        for (entry in entries) {
            val size = FileSystem.entrySize(entry.name)
            val free = FileSystem.BLOCK_SIZE - end % FileSystem.BLOCK_SIZE
            if (size >= free) end += free
            entry.entryOffset = end
            end += size
        }
        return (end + FileSystem.BLOCK_SIZE - 1) / FileSystem.BLOCK_SIZE * FileSystem.BLOCK_SIZE
    }

    private fun writeFolder(folder: ImageFolder, from: Int, target: ByteArray, offset: Int) {
        val entries = entriesOf(folder)
        if (from == 0) {
            FileSystem.writeEntry(target, offset, folder.number, FileSystem.DOT_ENTRY, ".")
            FileSystem.writeEntry(target, offset + FIRST_ENTRY / 2, (folder.parent ?: folder).number, FileSystem.DOTS_ENTRY, "..")
        }
        writeEntries(entries, from, target, offset)
    }

    /** Writes the entries of one block of a list. */
    private fun writeEntries(entries: List<ImageNode>, from: Int, target: ByteArray, offset: Int) {
        var i = entries.binarySearch { it.entryOffset.compareTo(from) }
        if (i < 0) i = -i - 1
        while (i < entries.size && entries[i].entryOffset < from + FileSystem.BLOCK_SIZE) {
            val entry = entries[i]
            val size = if (i + 1 < entries.size) entries[i + 1].entryOffset - entry.entryOffset else FileSystem.entrySize(entry.name)
            val type = if (entry is ImageFolder) FileSystem.FOLDER_ENTRY else FileSystem.FILE_ENTRY
            FileSystem.writeEntry(target, offset + entry.entryOffset - from, entry.number, type, entry.name, size)
            i++
        }
    }

    // ---- Nodes ----

    private fun writeNode(node: ImageNode, target: ByteArray, offset: Int) {
        val isFixed = node.number < ImageLayout.FIXED_NODES
        val isRoot = node === layout.root
        val file = if (isFixed) null else node as? ImageFile
        val size = file?.size ?: sizes[node.number].toLong()
        val isInternal = isFixed || node.isSystem
        val flags = FileSystem.READ_ONLY or (if (isInternal) FileSystem.INTERNAL else 0) or (if (file == null) 0 else if (file.isModule) 0x40 else 0x20)

        // Everything below sce_sys cannot be read by others.
        val mode = (if (node is ImageFolder) 0x4000 else 0x8000) or (if (!isFixed && node.isSystem) 0x168 else 0x16D)

        val links = if (isFixed || node !is ImageFolder) 1 else node.links
        FileSystem.writeNode(target, offset, mode, links, flags, size, size)
        target.putI64le(offset + 0x60, node.start)
        target.putI32le(offset + 0x68, file?.id ?: -1)
        target.putI32le(offset + 0x6C, if (isFixed) -1 else node.parent?.number ?: -1)
        target.putI32le(offset + 0x70, if (isFixed || isRoot) -1 else node.entryOffset)
    }

    private fun writeSuperblock(target: ByteArray, offset: Int) {
        val block = ByteArray(FileSystem.BLOCK_SIZE)
        FileSystem.writeSuperblock(block, 0x18, layout.nodes.size.toLong(), (start + size) / FileSystem.BLOCK_SIZE, nodeBlocks.toLong(), FileSystem.READ_ONLY)
        // Only the first block of the list of nodes is given, the others follow it.
        block.putI64le(FileSystem.LIST_BLOCKS + 32, start / FileSystem.BLOCK_SIZE + 1)
        for (i in 1 until minOf(nodeBlocks, 12)) block.putI64le(FileSystem.LIST_BLOCKS + i * 40 + 32, -1)
        block.putI32le(0x368, 1)
        block.copyInto(target, offset)
    }

    private companion object {
        const val NODE_SIZE = 0xA8
        const val NODES_PER_BLOCK = FileSystem.BLOCK_SIZE / NODE_SIZE

        /** Place of the first entry behind "." and "..". */
        const val FIRST_ENTRY = 48
    }
}
