// Ported from LibProsperoPkg - A library for building and inspecting PS5 packages.
// Copyright (C) 2026 SvenGDK
// License: GNU General Public License, version 3
package com.psmultitools.core.builder

import com.psmultitools.core.io.putI32le
import com.psmultitools.core.io.putI64le
import com.psmultitools.core.io.putU16le

/**
 * Makes the PlayGo files of a package and has the library right.sprx, which is the same in every package.
 *
 * playgo-chunk.dat of an application has one chunk with two parts: the files, and the tables of the file system. Only the content ID and the two sizes differ
 * between packages. Add-ons have no labels, and a package without data has only one part.
 */
internal object PlayGoFiles {
    /** The library that every application gets. */
    val rightSprx: ByteArray by lazy { (PlayGoFiles::class.java.getResourceAsStream("right.sprx") ?: error("right.sprx is missing.")).use { it.readBytes() } }

    /**
     * Makes playgo-chunk.dat with one chunk and one scenario.
     * @param parts The sizes of the parts of the chunk. Together they are everything in front of the container.
     * @param hasLabels False for add-ons, which have no names for the chunk and the scenario.
     */
    fun createChunks(contentId: String, parts: List<Long>, hasLabels: Boolean): ByteArray {
        val chunkLabel = if (hasLabels) "Chunk #0" else ""
        val scenarioLabel = if (hasLabels) "Scenario #0" else ""
        val chunk = 0x100
        val numbers = 0x120
        val chunkLabels = 0x130
        val sizes = 0x140
        val groups = sizes + parts.size * 16
        val scenario = groups + 0x20
        val scenarioLabels = groups + 0x30

        val data = ByteArray(scenarioLabels + 0x10)
        put(data, 0x00, "plgx")
        data.putU16le(0x04, 0x1000) // version
        data.putU16le(0x08, 1) // number of images
        data.putU16le(0x0A, 1) // number of chunks
        data.putU16le(0x0E, 1) // number of scenarios
        data.putI32le(0x10, data.size)
        data.putU16le(0x16, 1)
        data[0x1E] = 0x85.toByte()
        data[0x20] = parts.size.toByte()
        data[0x24] = 1
        data[0x30] = 0x11
        data.putI64le(0x38, -1)
        put(data, 0x40, contentId)

        // Place and size of every section.
        val sections = listOf(
            chunk to 0x20, numbers to parts.size * 4, chunkLabels to chunkLabel.length + 1, sizes to parts.size * 16, groups to 0x20, scenario to 2,
            scenarioLabels to scenarioLabel.length + 1,
        )
        sections.forEachIndexed { i, (place, size) ->
            data.putI32le(0xC0 + i * 8, place)
            data.putI32le(0xC4 + i * 8, size)
        }

        data[chunk] = 0x80.toByte()
        data[chunk + 0x02] = 3
        data[chunk + 0x04] = parts.size.toByte()
        data[chunk + 0x08] = 0x11
        data.putI64le(chunk + 0x10, -1) // all languages
        put(data, chunkLabels, chunkLabel)
        var place = 0L
        parts.forEachIndexed { i, size ->
            data.putI32le(numbers + i * 4, i)
            data.putI64le(sizes + i * 16, place)
            data.putI64le(sizes + i * 16 + 8, size)
            place += size
        }
        data.putI64le(groups, 0x21)
        data[groups + 0x14] = 1
        data[groups + 0x16] = 1
        put(data, scenarioLabels, scenarioLabel)
        return data
    }

    /** Makes playgo-ficm.dat, the chunk of every file: a header and two bytes for each file. All files are in chunk 0. */
    fun createFileChunks(files: Int): ByteArray {
        val data = ByteArray(16 + files * 2)
        data.putI32le(0x00, 1)
        data.putI32le(0x08, 16)
        data.putI32le(0x0C, files * 2)
        return data
    }

    /** Makes playgo-hash-table.dat, the sorted hashes of the paths of all files. They are the same as in the tables of the image. */
    fun createHashTable(paths: List<String>): ByteArray {
        // The hashes have no sign.
        val hashes = LongArray(paths.size) { PathTable.hash(paths[it]) xor Long.MIN_VALUE }
        hashes.sort()
        val header = 0x38
        val data = ByteArray(header + hashes.size * 8)
        data.putI32le(0x00, 1)
        data.putI32le(0x04, 0x08000000)
        data.putI32le(0x08, header)
        data.putI32le(0x0C, hashes.size * 8)
        data.putI32le(0x18, PathTable.MAGIC)
        data.putI32le(0x24, hashes.size)
        PathTable.writeSeed(data, 0x28)
        hashes.forEachIndexed { i, hash -> data.putI64le(header + i * 8, hash xor Long.MIN_VALUE) }
        return data
    }

    private fun put(data: ByteArray, place: Int, text: String) = text.toByteArray(Charsets.US_ASCII).copyInto(data, place)
}
