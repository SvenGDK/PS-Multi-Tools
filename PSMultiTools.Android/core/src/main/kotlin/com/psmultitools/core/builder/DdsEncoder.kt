// Ported from LibProsperoPkg - A library for building and inspecting PS5 packages.
// Copyright (C) 2026 SvenGDK
// License: GNU General Public License, version 3
package com.psmultitools.core.builder

import com.psmultitools.core.imaging.Picture
import com.psmultitools.core.io.Operation
import com.psmultitools.core.io.putI32le

/**
 * Creates the DDS files of the pictures in sce_sys: icon0.dds, pic0.dds, pic1.dds and pic2.dds have the same content as the PNG files with these names. The console
 * shows the DDS files. They have one picture in the texture format BC7 without smaller copies: 148 bytes for the header, then 16 bytes for every 4 x 4 pixels.
 */
internal object DdsEncoder {
    private const val HEADER_SIZE = 148

    /** Every part of the work has so many lines of blocks. */
    private const val LINES_AT_ONCE = 4

    /** Size of the file for a picture. */
    fun sizeOf(width: Int, height: Int): Long = HEADER_SIZE + ((width + 3L) / 4) * ((height + 3L) / 4) * Bc7Encoder.BLOCK_SIZE

    /**
     * The size of the picture does not have to be a multiple of 4. The pixels at the end are repeated then.
     * @param onProgress Gets the finished part of the work, from 0 to 1.
     */
    fun encode(picture: Picture, workers: Workers, operation: Operation, onProgress: (Double) -> Unit = {}): ByteArray {
        val blocksX = (picture.width + 3) / 4
        val blocksY = (picture.height + 3) / 4
        val file = ByteArray(sizeOf(picture.width, picture.height).toInt())
        writeHeader(file, picture)
        (0 until blocksY step LINES_AT_ONCE).map { first ->
            workers.start {
                val encoder = Bc7Encoder()
                val block = IntArray(16)
                for (y in first until minOf(first + LINES_AT_ONCE, blocksY)) {
                    operation.throwIfCancelled()
                    for (x in 0 until blocksX) {
                        copyBlock(picture, x * 4, y * 4, block)
                        encoder.encode(block, file, HEADER_SIZE + (y * blocksX + x) * Bc7Encoder.BLOCK_SIZE)
                    }
                }
            }
        }.apply {
            forEachIndexed { i, part ->
                part.await()
                onProgress((i + 1.0) / size)
            }
        }
        return file
    }

    private fun writeHeader(file: ByteArray, picture: Picture) {
        file.putI32le(0x00, 0x20534444) // "DDS "
        file.putI32le(0x04, 124) // size of the header
        file.putI32le(0x08, 0x000A1007) // used fields: size, pixel format, number of copies, size of the data
        file.putI32le(0x0C, picture.height)
        file.putI32le(0x10, picture.width)
        file.putI32le(0x14, file.size - HEADER_SIZE)
        file.putI32le(0x1C, 1) // number of copies
        file.putI32le(0x4C, 32) // size of the pixel format
        file.putI32le(0x50, 4) // it is a name
        file.putI32le(0x54, 0x30315844) // "DX10"
        file.putI32le(0x6C, 0x1000) // texture
        file.putI32le(0x80, 98) // BC7
        file.putI32le(0x84, 3) // two dimensions
        file.putI32le(0x8C, 1) // number of pictures
    }

    private fun copyBlock(picture: Picture, left: Int, top: Int, block: IntArray) {
        for (y in 0 until 4) {
            val row = minOf(top + y, picture.height - 1) * picture.width
            for (x in 0 until 4) block[y * 4 + x] = picture.argb[row + minOf(left + x, picture.width - 1)]
        }
    }
}
