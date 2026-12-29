package com.psmultitools.core.imaging

import com.psmultitools.core.io.FormatException
import com.psmultitools.core.io.Operation
import com.psmultitools.core.io.i32le
import com.psmultitools.core.io.indexOf
import java.util.concurrent.CancellationException
import kotlin.math.abs
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertThrows
import org.junit.Assert.assertTrue
import org.junit.Test

/** Reads files with all pixel formats and settings that Windows can write, and some of the time before the standard. */
class JpegXrImageTest {
    @Test
    fun `reads all formats and settings like Windows`() {
        assertTrue(JpegXrSamples.results.size > 200)
        val wrong = JpegXrSamples.results.filter {
            val picture = JpegXrImage.decode(JpegXrSamples.files.getValue(it.name), it.minSize)
            picture.width != it.width || picture.height != it.height || JpegXrSamples.checksum(picture) != it.checksum
        }
        assertEquals("", wrong.joinToString { "${it.name} (${it.minSize})" })
    }

    @Test
    fun `gives exactly the colors of a lossless file`() {
        val picture = JpegXrImage.decode(JpegXrSamples.file("gradient"))
        assertEquals(PictureSize(50, 35), PictureSize(picture.width, picture.height))
        assertPixels(picture) { x, y -> colorOf(x, y) }
        assertTrue(picture.isOpaque)
    }

    @Test
    fun `reads transparency in both kinds of storage`() {
        for (name in listOf("gradient-alpha", "gradient-alpha-interleaved")) assertPixels(JpegXrImage.decode(JpegXrSamples.file(name))) { x, y -> colorOf(x, y, 255 - x * 3) }
    }

    @Test
    fun `takes the transparency out of premultiplied colors`() {
        val picture = JpegXrImage.decode(JpegXrSamples.file("gradient-premultiplied"))
        for (y in 0 until 35) for (x in 0 until 50) {
            val pixel = picture.argb[y * 50 + x]
            assertEquals(255 - x * 3, pixel ushr 24)
            for ((shift, value) in mapOf(16 to x * 5, 8 to y * 7, 0 to (x + y) * 3)) assertTrue("$x $y", abs(((pixel shr shift) and 255) - value) <= 2)
        }
    }

    @Test
    fun `turns the picture as the container says`() {
        // Where the pixel of the file at x and y gets to in the upright picture. The size is 50 x 35.
        val places = listOf<(Int, Int) -> Pair<Int, Int>>(
            { x, y -> x to y }, { x, y -> x to 34 - y }, { x, y -> 49 - x to y }, { x, y -> 49 - x to 34 - y },
            { x, y -> 34 - y to x }, { x, y -> 34 - y to 49 - x }, { x, y -> y to x }, { x, y -> y to 49 - x },
        )
        for ((orientation, place) in places.withIndex()) {
            val file = JpegXrSamples.withTag(JpegXrSamples.file("gradient"), 0xBC02, orientation)
            val picture = JpegXrImage.decode(file)
            val size = if (orientation > 3) PictureSize(35, 50) else PictureSize(50, 35)
            assertEquals(size, PictureSize(picture.width, picture.height))
            assertEquals(size, JpegXrImage.sizeOf(file))
            for (y in 0 until 35) for (x in 0 until 50) {
                val (toX, toY) = place(x, y)
                assertEquals("$orientation: $x $y", colorOf(x, y), picture.argb[toY * picture.width + toX])
            }
        }
    }

    @Test
    fun `gives smaller pictures for previews`() {
        for (name in listOf("scene-48bppRGB", "scene-half", "gradient-alpha", "420-overlap2-spatial", "422-overlap1-spatial")) {
            val file = JpegXrSamples.file(name)
            val full = JpegXrImage.decode(file)
            val longer = maxOf(full.width, full.height)
            for (minSize in 1..longer + 1) {
                val small = JpegXrImage.decode(file, minSize)
                val size = maxOf(small.width, small.height)
                assertTrue("$name $minSize: $size", size == longer || size >= minSize)
                assertTrue("$name $minSize: $size", size < minSize * 2 + 2 || size <= longer / 16 + 1)
                // The colors stay the same on average. In tiny pictures the parts at the border count too much for this test.
                if (size * 4 >= longer) for (shift in 0..16 step 8) assertEquals("$name $minSize", average(full, shift), average(small, shift), 8.0)
            }
        }
    }

    @Test
    fun `keeps the colors in previews`() {
        val full = JpegXrImage.decode(JpegXrSamples.file("ordinary-48bppRGB"))
        // Every square of 16 x 16 pixels has one color, in the smallest picture it is one pixel.
        for (minSize in listOf(64, 32, 16, 8)) {
            val small = JpegXrImage.decode(JpegXrSamples.file("ordinary-48bppRGB"), minSize)
            val size = minSize / 8
            assertEquals(PictureSize(minSize, minSize / 2), PictureSize(small.width, small.height))
            for (y in 0 until 4) for (x in 0 until 8) {
                val expected = full.argb[(y * 16 + 8) * full.width + x * 16 + 8]
                val actual = small.argb[(y * size + size / 2) * small.width + x * size + size / 2]
                for (shift in 0..16 step 8) assertTrue("$minSize: $x $y", abs(((expected shr shift) and 255) - ((actual shr shift) and 255)) <= 3)
            }
        }
    }

    @Test
    fun `tells the size without the whole file`() {
        for (result in JpegXrSamples.results) {
            if (result.minSize == 0) assertEquals(result.name, PictureSize(result.width, result.height), JpegXrImage.sizeOf(JpegXrSamples.files.getValue(result.name)))
        }
        val file = JpegXrSamples.file("gradient")
        val start = file.indexOf("WMPHOTO".toByteArray())
        for (length in start until file.size step 7) assertEquals("$length", PictureSize(50, 35), JpegXrImage.sizeOf(file.copyOf(length)))
        assertThrows(FormatException::class.java) { JpegXrImage.sizeOf(file.copyOf(40)) }
    }

    @Test
    fun `reads a picture without container`() {
        val file = JpegXrSamples.file("gradient")
        val stream = file.copyOfRange(file.indexOf("WMPHOTO".toByteArray()), file.size)
        assertTrue(JpegXrImage.isJpegXr(stream))
        assertPixels(JpegXrImage.decode(stream)) { x, y -> colorOf(x, y) }
    }

    @Test
    fun `recognizes JPEG XR files`() {
        assertTrue(JpegXrSamples.files.values.all { JpegXrImage.isJpegXr(it) })
        for (other in listOf("", "II", "II*\u0000\u0008\u0000\u0000\u0000", "MM\u0000*", "\u0089PNG\r\n", "WMPHOT")) {
            val bytes = other.toByteArray(Charsets.ISO_8859_1)
            assertFalse(JpegXrImage.isJpegXr(bytes))
            assertThrows(FormatException::class.java) { JpegXrImage.decode(bytes) }
            assertThrows(FormatException::class.java) { JpegXrImage.sizeOf(bytes) }
        }
    }

    @Test
    fun `stops when the job is cancelled`() {
        val operation = Operation()
        for (name in listOf("tiles-48bppRGB", "gradient-alpha")) JpegXrImage.decode(JpegXrSamples.file(name), 0, operation)
        operation.cancel()
        for (name in listOf("tiles-48bppRGB", "gradient-alpha")) assertThrows(CancellationException::class.java) { JpegXrImage.decode(JpegXrSamples.file(name), 0, operation) }
    }

    @Test
    fun `names formats that nobody uses`() {
        val file = JpegXrSamples.file("gradient")
        // The last byte of the number of the pixel format: 0x54 is CMYK with 32 bits that is stored without a change of the colors.
        val format = file.clone().also { it[it.i32le(JpegXrSamples.tag(it, 0xBC01)) + 15] = 0x54 }
        val version = file.clone().also { it[it.indexOf("WMPHOTO".toByteArray()) + 8] = 0x21 }
        assertEquals("PS Multi Tools cannot read the JPEG XR format 54.", assertThrows(FormatException::class.java) { JpegXrImage.decode(format) }.message)
        assertEquals("PS Multi Tools cannot read the JPEG XR format 2.1.", assertThrows(FormatException::class.java) { JpegXrImage.decode(version) }.message)
    }

    private fun colorOf(x: Int, y: Int, alpha: Int = 255): Int = (alpha shl 24) or (x * 5 shl 16) or (y * 7 shl 8) or (x + y) * 3

    private fun assertPixels(picture: Picture, color: (Int, Int) -> Int) {
        for (y in 0 until picture.height) for (x in 0 until picture.width) {
            val (expected, actual) = color(x, y) to picture.argb[y * picture.width + x]
            if (expected != actual) assertEquals("$x $y", Integer.toHexString(expected), Integer.toHexString(actual))
        }
    }

    private fun average(picture: Picture, shift: Int): Double = picture.argb.sumOf { (it shr shift) and 255 } / picture.argb.size.toDouble()
}
