// Ported from LibProsperoPkg - A library for building and inspecting PS5 packages.
// Copyright (C) 2026 SvenGDK
// License: GNU General Public License, version 3
package com.psmultitools.core.packages

import com.psmultitools.core.io.FormatException
import com.psmultitools.core.io.Operation
import com.psmultitools.core.io.RandomSource
import com.psmultitools.core.io.i32le
import com.psmultitools.core.io.readFully
import com.psmultitools.core.text.mark
import com.psmultitools.core.text.t
import java.io.OutputStream
import java.util.stream.IntStream

/** The file with a CRC-32C for every 64 KiB of a package: app.crc of a disc backup and playgo-chunk.crc of a package. */
internal object Ps5ChunkChecksums {
    const val CHUNK_SIZE = 0x10000
    private const val CHUNKS_AT_ONCE = 64

    fun parse(data: ByteArray): IntArray {
        if (data.size % 4 != 0) throw FormatException(t(mark("LibProsperoPkg", "The file with the checksums is damaged. Its size is not a multiple of 4.")))
        return IntArray(data.size / 4) { data.i32le(it * 4) }
    }

    /**
     * Compares a package with its checksums and copies it on the way. Chunks that are missing are damaged.
     * @param output Gets everything in front of the first damaged chunk, or null.
     * @param damaged Gets the numbers of the damaged chunks in their order. It may end the work with an error.
     */
    fun compare(source: RandomSource, checksums: IntArray, output: OutputStream?, operation: Operation, damaged: (Int) -> Unit) {
        val data = ByteArray(CHUNKS_AT_ONCE * CHUNK_SIZE)
        val isRight = BooleanArray(CHUNKS_AT_ONCE)
        var copy = output
        for (first in checksums.indices step CHUNKS_AT_ONCE) {
            val count = minOf(CHUNKS_AT_ONCE, checksums.size - first)
            val start = first.toLong() * CHUNK_SIZE
            val size = (source.size - start).coerceIn(0, count.toLong() * CHUNK_SIZE).toInt()
            source.readFully(start, data, 0, size)
            IntStream.range(0, count).parallel().forEach { i ->
                val part = (size - i * CHUNK_SIZE).coerceIn(0, CHUNK_SIZE)
                isRight[i] = part > 0 && Crc32C.of(data, i * CHUNK_SIZE, part) == checksums[first + i]
            }
            val right = (0 until count).firstOrNull { !isRight[it] } ?: count
            copy?.write(data, 0, minOf(right * CHUNK_SIZE, size))
            if (right < count) copy = null
            for (i in right until count) if (!isRight[i]) damaged(first + i)
            operation.report(start + size, source.size)
        }
    }
}
