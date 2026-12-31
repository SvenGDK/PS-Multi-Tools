package com.psmultitools.core.formats

import com.psmultitools.core.io.RandomSource
import java.util.zip.DataFormatException
import java.util.zip.Inflater

/** Reads zlib data of any size block by block. */
internal object ZlibReader {
    /** The data or its checksum is wrong. */
    const val DAMAGED = -1L

    /** The data ends too early. Everything in front of its end was passed on. */
    const val INCOMPLETE = -2L

    /**
     * Passes the decompressed data on and returns its size, or [DAMAGED] or [INCOMPLETE].
     * @param smallStart Number of bytes at the start that come in small pieces. A piece with a damage is lost completely.
     * @param sink Gets a buffer and the number of bytes in it.
     */
    inline fun read(source: RandomSource, position: Long, size: Long, smallStart: Int = 0, sink: (ByteArray, Int) -> Unit): Long {
        val inflater = Inflater()
        val input = ByteArray(minOf(size, 1L shl 16).toInt().coerceAtLeast(1))
        val output = ByteArray(1 shl 16)
        var at = 0L
        var total = 0L
        try {
            while (!inflater.finished()) {
                val count = try {
                    inflater.inflate(output, 0, if (total < smallStart) 64 else output.size)
                } catch (_: DataFormatException) {
                    return DAMAGED
                }
                if (count > 0) {
                    sink(output, count)
                    total += count
                    continue
                }
                if (inflater.needsDictionary()) return DAMAGED
                if (inflater.finished()) break
                if (at >= size) return INCOMPLETE
                val read = source.read(position + at, input, 0, minOf(size - at, input.size.toLong()).toInt())
                if (read <= 0) return INCOMPLETE
                inflater.setInput(input, 0, read)
                at += read
            }
        } finally {
            inflater.end()
        }
        return total
    }
}
