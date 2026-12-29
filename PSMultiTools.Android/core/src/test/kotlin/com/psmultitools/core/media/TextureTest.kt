package com.psmultitools.core.media

import com.psmultitools.core.imaging.DdsImage
import com.psmultitools.core.imaging.Pictures
import com.psmultitools.core.io.i32be
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test
import java.util.zip.Inflater

/** The pictures have random blocks of every kind. Their pixels were decoded by the desktop version. */
class TextureTest {
    /** The pixels as the desktop version has them: red, green, blue and alpha. */
    private fun bytes(pixels: IntArray): ByteArray {
        val bytes = ByteArray(pixels.size * 4)
        for ((i, pixel) in pixels.withIndex()) for (channel in 0..3) bytes[i * 4 + channel] = (pixel ushr (if (channel == 3) 24 else 16 - channel * 8)).toByte()
        return bytes
    }

    @Test
    fun `decodes every texture format like the desktop version`() {
        val rows = table("textures.txt")
        assertEquals(22, rows.size)
        for ((name, hash) in rows) assertEquals(name, hash, shortHash(bytes(DdsImage.decode(resource("$name.dds")).argb)))
    }

    @Test
    fun `saves textures as PNG without loss`() {
        for (name in listOf("bc7", "bc4", "rgb24", "argb1555")) {
            val picture = DdsImage.decode(resource("$name.dds"))
            val png = picture.toPng()
            assertEquals(picture.width, Pictures.sizeOf(png).width)
            assertArrayEquals(name, picture.argb, readPng(png))
        }
    }

    /** A small PNG reader for pictures with 8 bits per channel. */
    private fun readPng(png: ByteArray): IntArray {
        val width = png.i32be(16)
        val height = png.i32be(20)
        val size = if (png[25].toInt() == 6) 4 else 3
        val inflater = Inflater()
        val rows = ByteArray((width * size + 1) * height)
        var filled = 0
        var at = 8
        while (at < png.size) {
            val count = png.i32be(at)
            if (String(png, at + 4, 4, Charsets.US_ASCII) == "IDAT") {
                inflater.setInput(png, at + 8, count)
                filled += inflater.inflate(rows, filled, rows.size - filled)
            }
            at += count + 12
        }
        assertEquals(rows.size, filled)
        val line = width * size
        val pixels = ByteArray(line * height)
        for (y in 0 until height) for (x in 0 until line) {
            fun value(column: Int, row: Int) = if (column < 0 || row < 0) 0 else pixels[row * line + column].toInt() and 255
            val left = value(x - size, y)
            val above = value(x, y - 1)
            val corner = value(x - size, y - 1)
            val estimate = left + above - corner
            val near = listOf(left, above, corner).minBy { Math.abs(estimate - it) }
            val filter = rows[y * (line + 1)].toInt()
            pixels[y * line + x] = (rows[y * (line + 1) + 1 + x] + intArrayOf(0, left, above, (left + above) / 2, near)[filter]).toByte()
        }
        return IntArray(width * height) { i ->
            fun channel(c: Int) = pixels[i * size + c].toInt() and 255
            ((if (size == 4) channel(3) else 255) shl 24) or (channel(0) shl 16) or (channel(1) shl 8) or channel(2)
        }
    }

    @Test
    fun `answers damaged textures with an error`() {
        for (name in listOf("bc1", "bc6", "bc7", "rgb24", "rgb10a2")) checkDamaged(resource("$name.dds"), 300) { DdsImage.decode(it) }
        assertEquals("The DDS picture is incomplete.", errorOf { DdsImage.decode(resource("bc7.dds").copyOf(400)) })
        assertTrue(errorOf { DdsImage.decode(ByteArray(200)) }.isNotEmpty())
    }
}
