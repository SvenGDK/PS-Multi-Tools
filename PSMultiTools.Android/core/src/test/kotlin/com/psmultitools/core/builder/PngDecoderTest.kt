package com.psmultitools.core.builder

import com.psmultitools.core.io.FormatException
import org.junit.Assert.assertEquals
import org.junit.Assert.assertThrows
import org.junit.Test
import java.io.IOException
import java.util.Random

/** The packages of the other tests have pictures of all color types and depths. */
class PngDecoderTest {
    @Test
    fun `damaged pictures end with an error that the builder expects`() {
        val random = Random(5)
        for (spec in listOf("33:21:soft:6:8:0", "33:21:soft:3:4:1", "33:21:soft:2:16:1", "33:21:soft:0:1:0")) {
            val file = SamplePng.make(spec, 1)
            assertEquals(33 * 21, PngDecoder.decode(file).argb.size)
            repeat(400) { round ->
                val copy = if (round % 4 == 0) file.copyOf(random.nextInt(file.size)) else file.clone()
                if (round % 4 != 0) repeat(1 + random.nextInt(4)) { copy[random.nextInt(if (round % 2 == 0) copy.size else 60)] = random.nextInt().toByte() }
                try {
                    PngDecoder.decode(copy)
                } catch (_: FormatException) {
                    // The expected answer.
                } catch (_: IOException) {
                    // Also expected: the packed data is damaged.
                }
            }
        }
    }

    @Test
    fun `a picture that needs more memory than the app has is refused`() {
        val file = SamplePng.make("4:4:soft:6:8:0", 1)
        // Width and height are the first values behind the signature and the name of the header.
        for (i in intArrayOf(16, 20)) byteArrayOf(0x00, 0x00, 0x7F, 0x7F).copyInto(file, i)
        assertEquals("The PNG picture is too large.", assertThrows(FormatException::class.java) { PngDecoder.decode(file) }.message)
    }
}
