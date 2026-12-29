// Ported from LibProsperoPkg - A library for building and inspecting PS5 packages.
// Copyright (C) 2026 SvenGDK
// License: GNU General Public License, version 3
// The library names LibOrbisPkg as the source of this part, Copyright (c) 2018-2020 Maxton. License: LGPL-3.0
package com.psmultitools.core.builder

import com.psmultitools.core.io.putI32le
import com.psmultitools.core.io.putI64le
import com.psmultitools.core.io.putU16le

/**
 * The structures that both images have in common: superblock, the node of the list of nodes, and the entries of folders. The times of all files are zero.
 */
internal object FileSystem {
    /** Size of the blocks of both file systems. */
    const val BLOCK_SIZE = 0x10000

    const val FILE_ENTRY = 2
    const val FOLDER_ENTRY = 3
    const val DOT_ENTRY = 4
    const val DOTS_ENTRY = 5

    const val READ_ONLY = 0x10
    const val INTERNAL = 0x20000

    /** Place of the node of the list of nodes in a superblock. */
    private const val LIST_NODE = 0x50

    /** Place of the first block of the list. It has a hash (32) and a number (8). */
    const val LIST_BLOCKS = LIST_NODE + 0x68

    /**
     * Writes a superblock without the first blocks of the list of nodes.
     * @param mode 0x18 for the inner image and 0x0D for the outer one.
     * @param blocks Number of the block behind the image.
     * @param nodeBlocks Number of blocks with nodes.
     * @param listFlags Flags of the node of the list.
     */
    fun writeSuperblock(target: ByteArray, mode: Int, nodes: Long, blocks: Long, nodeBlocks: Long, listFlags: Int) {
        target.putI64le(0x00, 2)
        target.putI64le(0x08, 20130315)
        target[0x1A] = 1 // read only
        target.putU16le(0x1C, mode)
        target.putI32le(0x20, BLOCK_SIZE)
        target.putI64le(0x28, 1)
        target.putI64le(0x30, nodes)
        target.putI64le(0x38, blocks)
        target.putI64le(0x40, nodeBlocks)
        writeNode(target, LIST_NODE, 0, 1, listFlags, nodeBlocks * BLOCK_SIZE, nodeBlocks * BLOCK_SIZE)
        target.putI32le(LIST_NODE + 0x60, nodeBlocks.toInt())
    }

    /** Writes the beginning of a node. The numbers of its blocks differ between the images. */
    fun writeNode(target: ByteArray, offset: Int, mode: Int, links: Int, flags: Int, size: Long, plainSize: Long) {
        target.putU16le(offset, mode)
        target.putU16le(offset + 0x02, links)
        target.putI32le(offset + 0x04, flags)
        target.putI64le(offset + 0x08, size)
        target.putI64le(offset + 0x10, plainSize)
    }

    /** Size of the entry of a name in the list of a folder. */
    fun entrySize(name: String) = (name.length + 17 + 7) and 7.inv()

    /** Writes an entry. [size] is larger than needed when the next entry is in the next block. */
    fun writeEntry(target: ByteArray, offset: Int, node: Int, type: Int, name: String, size: Int = entrySize(name)) {
        target.putI32le(offset, node)
        target.putI32le(offset + 0x04, type)
        target.putI32le(offset + 0x08, name.length)
        target.putI32le(offset + 0x0C, size)
        for (i in name.indices) target[offset + 0x10 + i] = name[i].code.toByte()
    }
}
