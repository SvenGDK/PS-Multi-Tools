package com.psmultitools.core.imaging

import com.psmultitools.core.io.i32le
import com.psmultitools.core.io.indexOf
import com.psmultitools.core.io.putI32le
import kotlin.math.abs
import kotlin.math.pow
import kotlin.math.roundToInt
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

/** Compares the conversion of HDR colors with values that are calculated from the standards: SMPTE ST 2084 (PQ), BT.2020, BT.2408 and sRGB. */
class JpegXrColorTest {
    @Test
    fun `knows the light of the PQ curve`() {
        val table = JpegXrTone.pqTable()
        // The numbers for 100, 203 and 1000 candela from BT.2408: 51, 58 and 75 percent of the signal.
        for ((number, nits) in mapOf(0 to 0.0, 520 to 100.0, 594 to 203.0, 769 to 1000.0, 1023 to 10000.0)) assertEquals("$number", nits, table[number] * 203.0, nits * 0.01)
        for (number in 0..1023) assertEquals("$number", fromPq(number / 1023.0), table[number] * 203.0, 0.001 + fromPq(number / 1023.0) * 1e-5)
    }

    @Test
    fun `gives back every sRGB color`() {
        val tone = JpegXrTone.forScRgb(1.0)
        assertEquals(1f, tone.scale)
        for (number in 0..255) {
            val light = toLinear(number / 255.0).toFloat()
            assertEquals(colorOf(number, number, number), tone.toPixel(light, light, light))
            assertEquals(colorOf(number, 0, 255 - number), tone.toPixel(light, 0f, toLinear((255 - number) / 255.0).toFloat()))
        }
    }

    @Test
    fun `keeps dark and middle tones and the details of bright parts`() {
        for (peak in listOf(1.1, 1.5, 2.0, 5.0, 20.0, 49.0)) {
            val tone = JpegXrTone.forPq(peak)
            fun gray(light: Double) = light.toFloat().let { tone.toPixel(it, it, it) and 255 }
            var last = 0
            for (i in 0..20_000) {
                val light = i / 20_000.0 * peak
                val number = gray(light)
                val ordinary = (toSrgb(minOf(light, 1.0)) * 255).roundToInt()
                // More light never gets darker, nothing gets brighter than it was, and a tenth of white stays as it is.
                assertTrue("$peak $light", number >= last && number <= ordinary + 1)
                if (light < 0.1) assertEquals("$peak $light", ordinary.toDouble(), number.toDouble(), 1.0)
                last = number
            }
            assertEquals("$peak", 255, last)
            assertTrue("$peak: ${gray(peak / 4)}", gray(peak / 4) in 100..252)
        }
        // Light behind the peak is white, and there is an end at 10000 candela.
        assertEquals(colorOf(255, 255, 255), JpegXrTone.forPq(5.0).toPixel(9f, 9f, 9f))
        assertEquals(JpegXrTone.forPq(10000 / 203.0).toPixel(1f, 0.5f, 0.2f), JpegXrTone.forPq(100_000.0).toPixel(1f, 0.5f, 0.2f))
    }

    @Test
    fun `keeps the hue of bright colors`() {
        val tone = JpegXrTone.forPq(20.0)
        for ((r, g, b) in listOf(Triple(12f, 6f, 3f), Triple(1f, 8f, 4f), Triple(3f, 3.5f, 18f))) {
            val pixel = tone.toPixel(r, g, b)
            val colors = (16 downTo 0 step 8).map { toLinear(((pixel shr it) and 255) / 255.0) }
            assertEquals((g / r).toDouble(), colors[1] / colors[0], g / r * 0.03)
            assertEquals((b / g).toDouble(), colors[2] / colors[1], b / g * 0.03)
        }
    }

    @Test
    fun `moves colors that sRGB does not have to the nearest gray`() {
        val tone = JpegXrTone.forPq(1.0)
        // Pure green of BT.2020 with a quarter of the light of white.
        val pixel = tone.toPixel(-0.587641f / 4, 1.1329f / 4, -0.100579f / 4)
        val colors = (16 downTo 0 step 8).map { (pixel shr it) and 255 }
        assertEquals(0, colors.min())
        assertEquals(colors[1], colors.max())
        val before = 0.2126 * -0.587641 / 4 + 0.7152 * 1.1329 / 4 + 0.0722 * -0.100579 / 4
        val after = 0.2126 * toLinear(colors[0] / 255.0) + 0.7152 * toLinear(colors[1] / 255.0) + 0.0722 * toLinear(colors[2] / 255.0)
        assertEquals(before, after, before * 0.02)
        // Light below zero is black.
        assertEquals(colorOf(0, 0, 0), tone.toPixel(-1f, -0.5f, -0.1f))
    }

    @Test
    fun `ignores a few very bright pixels`() {
        val peak = JpegXrPeak()
        repeat(100_000) { peak.add(if (it % 3 == 0) 0.5f else 1f) }
        assertEquals(1.0, peak.find(), 0.02)
        repeat(40) { peak.add(45f) }
        assertEquals(1.0, peak.find(), 0.02)
        repeat(200) { peak.add(20f) }
        assertEquals(20.0, peak.find(), 0.4)
        assertTrue(JpegXrPeak().find() <= 0.001)
    }

    @Test
    fun `shows an ordinary picture in an HDR file without a change`() {
        for (name in listOf("ordinary-48bppRGB", "ordinary-101010")) eachSquare(name) { place, light, colors ->
            // One step of the 10 bits changes the light by about 1 percent of the strongest color.
            val error = light.max() * 0.008 + 0.01
            for (i in 0 until 3) {
                val least = toSrgb(maxOf(0.0, light[i] - error) / 203) * 255 - 1
                val most = toSrgb(minOf(203.0, light[i] + error) / 203) * 255 + 1
                assertTrue("$name $place $i: ${colors.toList()}", colors[i].toDouble() in least..most)
            }
        }
    }

    @Test
    fun `makes only the bright parts of an HDR picture darker`() {
        val ordinary = squares("ordinary-48bppRGB")
        for (name in listOf("bright-48bppRGB", "bright-101010", "bright-half")) {
            val bright = squares(name)
            val light = JpegXrSamples.light("bright")
            for (i in light.indices) {
                // The brightest light is 4000 candela: up to 40 nothing changes.
                if (light[i].max() <= 40) assertArrayEquals("$name $i", ordinary[i], bright[i], 2)
                assertTrue("$name $i", bright[i].max() <= 255)
            }
            val gray = (24..28).map { bright[it] }
            assertTrue(name, gray.all { it[0] == it[1] && it[1] == it[2] })
            assertTrue(name, (listOf(bright[7]) + gray).zipWithNext().all { (a, b) -> a[0] < b[0] })
            assertTrue(name, bright[7][0] in 190..225)
            assertEquals(name, 255, gray.last()[0])
        }
    }

    @Test
    fun `reads scRGB with ordinary light as sRGB`() {
        // The number 1 is white with 80 candela. The brightest square has 203, so this is an HDR picture that ends at white.
        eachSquare("ordinary-half") { place, light, colors ->
            for (i in 0 until 3) assertTrue("$place $i: ${colors.toList()}", abs(colors[i] - (toSrgb(light[i] / 203) * 255).roundToInt()) <= 1)
        }
        // The same picture with a white of 80 candela.
        val tone = JpegXrTone.forScRgb(1.04)
        assertEquals(1f, tone.scale)
        assertEquals(colorOf(255, 188, 0), tone.toPixel(1f, 0.5f, 0f))
    }

    @Test
    fun `finds HDR profiles by name, numbers or curve`() {
        fun curve(count: Int, light: (Double) -> Double) = IntArray(count) { (light(it / (count - 1.0)).coerceIn(0.0, 1.0) * 65535).roundToInt() }
        val names = mapOf("ScreenCapturePQ" to true, "Rec. 2100 PQ" to true, "sRGB IEC61966-2.1" to false, "Rec. 2100 HLG" to false)
        for ((name, isPq) in names) assertEquals(name, isPq, JpegXrProfile.isPq(JpegXrSamples.profile(name)))
        for (count in listOf(1024, 4096)) assertTrue(JpegXrProfile.isPq(JpegXrSamples.profile("HDR10", curve(count) { fromPq(it) / 10000 })))
        for (power in listOf(1.0, 1.8, 2.2, 2.4, 2.6)) assertFalse("$power", JpegXrProfile.isPq(JpegXrSamples.profile("Screen", curve(1024) { it.pow(power) })))
        assertFalse(JpegXrProfile.isPq(JpegXrSamples.profile("Screen", curve(1024, ::toLinear))))
        // The numbers of the tag cicp count more than the name.
        assertTrue(JpegXrProfile.isPq(JpegXrSamples.profile("Display", codes = byteArrayOf(9, 16, 0, 1))))
        assertFalse(JpegXrProfile.isPq(JpegXrSamples.profile("Display PQ", codes = byteArrayOf(1, 13, 0, 1))))
        // Damaged profiles are no HDR profiles, and they are no reason to stop.
        val profile = JpegXrSamples.profile("Rec. 2100 PQ", curve(64) { fromPq(it) / 10000 })
        for (length in 0 until profile.size step 3) JpegXrProfile.isPq(profile.copyOf(length))
        for (place in 128 until profile.size) for (value in listOf(0, 0x7F, 0xFF)) JpegXrProfile.isPq(profile.clone().also { it[place] = value.toByte() })
    }

    @Test
    fun `needs the profile for colors with 16 bits`() {
        val file = JpegXrSamples.file("ordinary-48bppRGB")
        val hdr = JpegXrImage.decode(file)
        // The same file with another name of the profile, and without one.
        val renamed = file.clone().also { "ScreenCaptureXY".toByteArray(Charsets.UTF_16BE).copyInto(it, it.indexOf("ScreenCapturePQ".toByteArray(Charsets.UTF_16BE))) }
        val without = file.clone().also { it.putI32le(JpegXrSamples.tag(it, 0x8773) - 4, 0) }
        val plain = JpegXrImage.decode(renamed)
        assertFalse(hdr.argb.contentEquals(plain.argb))
        assertArrayEquals(plain.argb, JpegXrImage.decode(without).argb)
        // Without the curve the number for white, 58 percent of the signal, is a gray.
        assertEquals(148, plain.argb[8 * 128 + 7 * 16 + 8] and 255, 1)
        assertTrue(file.i32le(JpegXrSamples.tag(file, 0x8773) - 4) > 300)
    }

    private fun assertEquals(expected: Int, actual: Int, tolerance: Int) = assertTrue("$expected expected, $actual found", abs(expected - actual) <= tolerance)

    private fun assertArrayEquals(message: String, expected: IntArray, actual: IntArray, tolerance: Int) =
        assertTrue("$message: ${expected.toList()} expected, ${actual.toList()} found", expected.indices.all { abs(expected[it] - actual[it]) <= tolerance })

    /** The colors in the middle of each square with 16 x 16 pixels. */
    private fun squares(name: String): List<IntArray> {
        val picture = JpegXrImage.decode(JpegXrSamples.file(name))
        return (0 until picture.width * picture.height / 256).map { i ->
            val pixel = picture.argb[(i / 8 * 16 + 8) * picture.width + i % 8 * 16 + 8]
            intArrayOf((pixel shr 16) and 255, (pixel shr 8) and 255, pixel and 255)
        }
    }

    private fun eachSquare(name: String, check: (Int, DoubleArray, IntArray) -> Unit) =
        JpegXrSamples.light(name.substringBefore('-')).zip(squares(name)).forEachIndexed { i, (light, colors) -> check(i, light, colors) }

    private fun colorOf(r: Int, g: Int, b: Int): Int = (255 shl 24) or (r shl 16) or (g shl 8) or b

    private fun toLinear(number: Double): Double = if (number <= 0.04045) number / 12.92 else ((number + 0.055) / 1.055).pow(2.4)

    private fun toSrgb(light: Double): Double = if (light <= 0.0031308) light * 12.92 else 1.055 * light.pow(1 / 2.4) - 0.055

    private fun fromPq(number: Double): Double {
        val power = number.pow(1 / 78.84375)
        return 10000 * (maxOf(power - 0.8359375, 0.0) / (18.8515625 - 18.6875 * power)).pow(1 / 0.1593017578125)
    }
}
