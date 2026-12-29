// Ported from LibProsperoPkg - A library for building and inspecting PS5 packages.
// Copyright (C) 2026 SvenGDK
// License: GNU General Public License, version 3
package com.psmultitools.core.builder

import com.psmultitools.core.extract.Sha3
import com.psmultitools.core.io.putI32le
import com.psmultitools.core.io.putI64le
import com.psmultitools.core.io.putU16le

/**
 * Builds the first block of a debug package. A package has four parts:
 *
 *     first block     64 KB with the places, sizes and hashes of the other parts (little-endian)
 *     image           the outer file system with the packed inner image
 *     container       param.json, pictures, PlayGo data and all hashes (big-endian)
 *     installation    ZIP archive with a description of the package and the checksums of its blocks
 *
 *     0x10, 0x18   place and size of the image
 *     0x20, 0x28   place and size of the superblock of the outer file system
 *     0x30         SHA3-256 of the superblock, again at 0x70 and 0xD0
 *     0x50, 0x60   place of the superblock in the plain inner image, in blocks of the size at 0x60
 *     0x58         place of the container
 *     0x90         number of blocks of the packed inner image
 *     0x94         number of entries in the block table: files with content, gaps, empty area, tables
 *     0x98         the same with the files without content
 *     0x9C         content version, "01.002.003" is 0x01002003
 *     0xA0         size of the packed inner image in whole blocks
 *     0xA8, 0xB0   size and SHA3-256 of the block table
 *     0xF0         number of files outside of sce_sys
 *     0xF4         number of gaps between small files
 *     0xF8         number of parts of the PlayGo chunk
 *     0xFC         number of files without content
 */
internal object FirstBlock {
    const val SIZE = FileSystem.BLOCK_SIZE

    /** @param contentVersion Content version as four bytes, see above. */
    fun create(layout: ImageLayout, image: ImageResult, contentVersion: Int): ByteArray {
        val block = ByteArray(SIZE)
        block.putI32le(0x00, 0x4849467F) // 0x7F and "FIH"
        block[0x04] = 1
        block.putU16le(0x06, 3) // version of the format
        block.putI32le(0x08, 1)
        block.putI64le(0x10, SIZE.toLong())
        block.putI64le(0x18, image.size)
        block.putI64le(0x20, (image.superblock + 1L) * SIZE)
        block.putI64le(0x28, SIZE.toLong())
        block.putI64le(0x50, layout.tables.start / SIZE)
        block.putI64le(0x58, SIZE + image.size)
        block.putI64le(0x60, SIZE.toLong())
        block.putI64le(0x68, 0x800000000000)
        for (place in intArrayOf(0x30, 0x70, 0xD0)) image.digests.copyTo(image.superblock, block, place)

        val starts = layout.starts.size - 1
        block.putI32le(0x90, image.packedBlocks)
        block.putI32le(0x94, starts)
        block.putI32le(0x98, starts + layout.emptyFiles.size)
        block.putI32le(0x9C, contentVersion)
        block.putI64le(0xA0, image.packedBlocks.toLong() * SIZE)
        block.putI64le(0xA8, image.blockTable.size.toLong())
        Sha3.of(image.blockTable).copyInto(block, 0xB0)

        block.putI32le(0xF0, layout.data.count { !it.isSystem } + layout.emptyFiles.count { !it.isSystem })
        block.putI32le(0xF4, layout.gaps)
        block.putI32le(0xF8, image.parts.size)
        block.putI32le(0xFC, layout.emptyFiles.size)
        return block
    }
}
