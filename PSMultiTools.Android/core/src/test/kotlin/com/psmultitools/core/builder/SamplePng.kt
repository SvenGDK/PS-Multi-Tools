package com.psmultitools.core.builder

import com.psmultitools.core.io.putI32be
import com.psmultitools.core.io.putU16le
import java.io.ByteArrayOutputStream
import java.util.zip.Adler32
import java.util.zip.CRC32
import kotlin.math.abs

/**
 * PNG files with generated pictures. The packed data is only stored, so every program writes the same bytes. The C# program that made the expected values has the
 * same function.
 */
internal object SamplePng {
    private val left = intArrayOf(0, 4, 0, 2, 0, 1, 0)
    private val top = intArrayOf(0, 0, 4, 0, 2, 0, 1)
    private val stepX = intArrayOf(8, 8, 4, 4, 2, 2, 1)
    private val stepY = intArrayOf(8, 8, 8, 4, 4, 2, 2)

    /** @param spec Width, height, kind of the picture, color type, bits, 1 for interlaced, and what is wrong or special. */
    fun make(spec: String, seed: Int): ByteArray {
        val parts = spec.split(':')
        val width = parts[0].toInt()
        val height = parts[1].toInt()
        val type = parts[3].toInt()
        val depth = parts[4].toInt()
        val interlace = parts[5].toInt()
        val special = parts.getOrElse(6) { "" }
        val rgba = SamplePictures.bytesOf(SamplePictures.make(parts[2], width, height, seed))

        val rows = ByteArrayOutputStream()
        fun addPass(left: Int, top: Int, stepX: Int, stepY: Int) {
            val channels = when (type) {
                2 -> 3
                4 -> 2
                6 -> 4
                else -> 1
            }
            val bits = depth * channels
            val bytes = maxOf(1, bits / 8)
            val columns = (width - left + stepX - 1) / stepX
            val count = (height - top + stepY - 1) / stepY
            if (columns <= 0 || count <= 0) return
            var above = ByteArray((columns * bits + 7) / 8)
            for (y in 0 until count) {
                val row = ByteArray(above.size)
                for (x in 0 until columns) {
                    val at = ((top + y * stepY) * width + left + x * stepX) * 4
                    val color = List(4) { rgba[at + it].toInt() and 255 }
                    val samples = when (type) {
                        0, 3 -> color.take(1)
                        2 -> color.take(3)
                        4 -> listOf(color[0], color[3])
                        else -> color
                    }
                    samples.forEachIndexed { c, value ->
                        when (depth) {
                            8 -> row[x * channels + c] = value.toByte()
                            16 -> {
                                row[(x * channels + c) * 2] = value.toByte()
                                row[(x * channels + c) * 2 + 1] = (value * 7).toByte()
                            }
                            else -> row[x * depth / 8] = (row[x * depth / 8].toInt() or (value shr (8 - depth) shl (8 - depth - (x * depth and 7)))).toByte()
                        }
                    }
                }
                val filter = if (special == "filter" && y == count / 2) 7 else (y + seed) % 5
                rows.write(filter)
                for (i in row.indices) {
                    val before = if (i >= bytes) row[i - bytes].toInt() and 255 else 0
                    val up = above[i].toInt() and 255
                    val corner = if (i >= bytes) above[i - bytes].toInt() and 255 else 0
                    val p = before + up - corner
                    val guess = when (filter) {
                        1 -> before
                        2 -> up
                        3 -> (before + up) / 2
                        4 -> if (abs(p - before) <= abs(p - up) && abs(p - before) <= abs(p - corner)) before else if (abs(p - up) <= abs(p - corner)) up else corner
                        else -> 0
                    }
                    rows.write(row[i] - guess)
                }
                above = row
            }
        }
        if (interlace == 0) addPass(0, 0, 1, 1) else for (i in 0 until 7) addPass(left[i], top[i], stepX[i], stepY[i])
        var raw = rows.toByteArray()
        if (special == "rows") raw = raw.copyOf(raw.size * 2 / 3)
        if (special == "more") raw += ByteArray(100)

        val file = ByteArrayOutputStream()
        file.write(byteArrayOf(0x89.toByte(), 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A))
        val header = ByteArray(13)
        header.putI32be(0, width)
        header.putI32be(4, height)
        header[8] = depth.toByte()
        header[9] = type.toByte()
        header[12] = interlace.toByte()
        file.chunk("IHDR", header)
        val colors = 1 shl minOf(depth, 8)
        if (type == 3) {
            val count = if (special == "palette") colors / 2 else colors
            file.chunk("PLTE", ByteArray(count * 3) { (it / 3 * intArrayOf(37, 91, 153)[it % 3]).toByte() })
            file.chunk("tRNS", ByteArray(colors / 2) { (it * 50).toByte() })
        }
        if (special == "clear") file.chunk("tRNS", if (type == 0) byteArrayOf(0, if (depth == 16) 0 else 1) else byteArrayOf(0, 16, 0, 16, 0, 16))
        var packed = pack(raw)
        when (special) {
            "sum" -> packed[packed.size - 1] = (packed.last().toInt() xor 1).toByte()
            "end" -> packed = packed.copyOf(packed.size - 4)
            "half" -> packed = packed.copyOf(packed.size / 2)
            "zlib" -> packed[0] = 0x79
            "block" -> packed[2] = 7
        }
        file.chunk("IDAT", packed.copyOf(packed.size / 3))
        file.chunk("IDAT", packed.copyOfRange(packed.size / 3, packed.size))
        file.chunk("IEND", ByteArray(0))
        return file.toByteArray().let { if (special == "cut") it.copyOf(it.size * 3 / 4) else it }
    }

    private fun ByteArrayOutputStream.chunk(name: String, data: ByteArray) {
        val content = name.toByteArray(Charsets.US_ASCII) + data
        val number = ByteArray(4)
        number.putI32be(0, data.size)
        write(number)
        write(content)
        number.putI32be(0, CRC32().apply { update(content) }.value.toInt())
        write(number)
    }

    private fun pack(raw: ByteArray): ByteArray {
        val data = ByteArrayOutputStream()
        data.write(byteArrayOf(0x78, 0x01))
        var from = 0
        do {
            val count = minOf(raw.size - from, 60_000)
            val head = ByteArray(5)
            head[0] = if (from + count == raw.size) 1 else 0
            head.putU16le(1, count)
            head.putU16le(3, count.inv())
            data.write(head)
            data.write(raw, from, count)
            from += count
        } while (from < raw.size)
        val end = ByteArray(4)
        end.putI32be(0, Adler32().apply { update(raw) }.value.toInt())
        data.write(end)
        return data.toByteArray()
    }
}
