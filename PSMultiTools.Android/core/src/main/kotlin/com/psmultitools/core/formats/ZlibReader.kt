package com.psmultitools.core.formats

import com.psmultitools.core.io.RandomSource
import java.util.zip.DataFormatException
import java.util.zip.Inflater

/** Reads zlib data of any size block by block. */
internal object ZlibReader {
    /**
     * Passes the decompressed data on and returns its size, or -1 when it is damaged. Data that ends too early counts as complete.
     * @param sink Gets a buffer and the number of bytes in it.
     */
    inline fun read(source: RandomSource, position: Long, size: Long, sink: (ByteArray, Int) -> Unit): Long {
        val inflater = Inflater()
        val input = ByteArray(minOf(size, 1L shl 16).toInt().coerceAtLeast(1))
        val output = ByteArray(1 shl 16)
        var at = 0L
        var total = 0L
        try {
            while (!inflater.finished()) {
                val count = try {
                    inflater.inflate(output)
                } catch (_: DataFormatException) {
                    return -1
                }
                if (count > 0) {
                    sink(output, count)
                    total += count
                    continue
                }
                if (inflater.needsDictionary()) return -1
                if (inflater.finished()) break
                if (at >= size) break
                val read = source.read(position + at, input, 0, minOf(size - at, input.size.toLong()).toInt())
                if (read <= 0) break
                inflater.setInput(input, 0, read)
                at += read
            }
        } finally {
            inflater.end()
        }
        return total
    }
}
