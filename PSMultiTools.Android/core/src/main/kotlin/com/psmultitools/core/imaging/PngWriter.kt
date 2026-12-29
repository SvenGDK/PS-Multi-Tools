package com.psmultitools.core.imaging

import com.psmultitools.core.io.crc32
import com.psmultitools.core.io.putI32be
import java.io.ByteArrayOutputStream
import java.util.zip.Deflater
import java.util.zip.DeflaterOutputStream
import kotlin.math.abs

/** Writes PNG files with 24 bits per pixel, or 32 when the picture has transparent parts. */
internal object PngWriter {
    private val SIGNATURE = byteArrayOf(0x89.toByte(), 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A)

    // How a row is stored. The number in front of each row names it.
    private const val PLAIN = 0
    private const val LEFT = 1
    private const val ABOVE = 2
    private const val PAETH = 4

    fun write(picture: Picture): ByteArray {
        val hasAlpha = !picture.isOpaque
        val header = ByteArray(13)
        header.putI32be(0, picture.width)
        header.putI32be(4, picture.height)
        header[8] = 8
        header[9] = if (hasAlpha) 6 else 2

        val output = ByteArrayOutputStream(maxOf(1 shl 12, picture.argb.size))
        output.write(SIGNATURE, 0, SIGNATURE.size)
        output.writeChunk("IHDR", header)
        output.writeChunk("IDAT", compress(picture, if (hasAlpha) 4 else 3))
        output.writeChunk("IEND", ByteArray(0))
        return output.toByteArray()
    }

    private fun ByteArrayOutputStream.writeChunk(name: String, data: ByteArray) {
        val chunk = ByteArray(data.size + 12)
        chunk.putI32be(0, data.size)
        name.toByteArray(Charsets.US_ASCII).copyInto(chunk, 4)
        data.copyInto(chunk, 8)
        chunk.putI32be(data.size + 8, crc32(chunk, 4, data.size + 4).toInt())
        write(chunk, 0, chunk.size)
    }

    private fun compress(picture: Picture, bytes: Int): ByteArray {
        val line = picture.width * bytes
        // Zeros in front of a row stand for the missing pixel on its left side.
        var row = ByteArray(line + bytes)
        var before = ByteArray(line + bytes)
        val kinds = intArrayOf(PLAIN, LEFT, ABOVE, PAETH)
        val candidates = Array(kinds.size) { ByteArray(line + 1).also { data -> data[0] = kinds[it].toByte() } }
        val result = ByteArrayOutputStream(maxOf(1 shl 12, line * picture.height / 4))
        val deflater = Deflater(4)
        try {
            DeflaterOutputStream(result, deflater, 1 shl 16).use { output ->
                for (y in 0 until picture.height) {
                    readRow(picture, y, bytes, row)
                    output.write(candidates[smallest(row, before, bytes, candidates)])
                    val free = before
                    before = row
                    row = free
                }
            }
        } finally {
            deflater.end()
        }
        return result.toByteArray()
    }

    private fun readRow(picture: Picture, y: Int, bytes: Int, row: ByteArray) {
        val pixels = picture.argb
        var at = bytes
        for (i in y * picture.width until (y + 1) * picture.width) {
            val pixel = pixels[i]
            row[at] = (pixel ushr 16).toByte()
            row[at + 1] = (pixel ushr 8).toByte()
            row[at + 2] = pixel.toByte()
            if (bytes == 4) row[at + 3] = (pixel ushr 24).toByte()
            at += bytes
        }
    }

    /** Fills all candidates and returns the number of the one with the smallest differences, which can be compressed best. */
    private fun smallest(row: ByteArray, before: ByteArray, bytes: Int, candidates: Array<ByteArray>): Int {
        val (plain, left, above, paeth) = candidates
        var plainSum = 0L
        var leftSum = 0L
        var aboveSum = 0L
        var paethSum = 0L
        for (i in bytes until row.size) {
            val value = row[i].toInt()
            val a = row[i - bytes].toInt() and 0xFF
            val b = before[i].toInt() and 0xFF
            val c = before[i - bytes].toInt() and 0xFF
            // The neighbor that is nearest to left + above - corner.
            val pa = abs(b - c)
            val pb = abs(a - c)
            val pc = abs(a + b - 2 * c)
            val nearest = if (pa <= pb && pa <= pc) a else if (pb <= pc) b else c

            val at = i - bytes + 1
            val toLeft = (value - a).toByte()
            val toAbove = (value - b).toByte()
            val toNearest = (value - nearest).toByte()
            plain[at] = value.toByte()
            left[at] = toLeft
            above[at] = toAbove
            paeth[at] = toNearest
            plainSum += abs(value)
            leftSum += abs(toLeft.toInt())
            aboveSum += abs(toAbove.toInt())
            paethSum += abs(toNearest.toInt())
        }
        val least = minOf(plainSum, leftSum, minOf(aboveSum, paethSum))
        return if (least == plainSum) 0 else if (least == aboveSum) 2 else if (least == leftSum) 1 else 3
    }
}
