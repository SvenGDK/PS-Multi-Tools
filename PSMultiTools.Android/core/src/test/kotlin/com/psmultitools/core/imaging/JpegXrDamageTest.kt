package com.psmultitools.core.imaging

import com.psmultitools.core.io.FormatException
import com.psmultitools.core.io.indexOf
import com.psmultitools.core.io.putU16be
import java.util.concurrent.TimeUnit
import kotlin.random.Random
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.Timeout

/** Every damaged file has to end quickly with a picture or a [FormatException]. */
class JpegXrDamageTest {
    @get:Rule
    val timeout: Timeout = Timeout(60, TimeUnit.SECONDS)

    /** The smallest files with all kinds of storage, and one that is decoded by several threads. */
    private val files = JpegXrSamples.files.filter { it.value.size < 3000 || it.key == "tiles-48bppRGB.jxr" }

    @Test
    fun `refuses files that are cut off`() {
        for ((name, file) in files) {
            for (length in 0 until file.size step 1 + file.size / 40) attempt("$name $length", file.copyOf(length))
            // Without the second half there is no picture.
            assertEquals(name, false, attempt(name, file.copyOf(file.size / 2)))
        }
    }

    @Test
    fun `survives changed bytes`() {
        val random = Random(4711)
        var pictures = 0
        var cases = 0
        for ((name, file) in files) {
            val start = file.indexOf("WMPHOTO".toByteArray())
            repeat(60) { round ->
                val bad = file.clone()
                repeat(1 + random.nextInt(3)) {
                    // Changes in the header do the most harm.
                    val place = when (random.nextInt(3)) {
                        0 -> random.nextInt(start)
                        1 -> minOf(file.size - 1, start + 8 + random.nextInt(60))
                        else -> random.nextInt(file.size)
                    }
                    bad[place] = when (random.nextInt(3)) {
                        0 -> bad[place].toInt() xor (1 shl random.nextInt(8))
                        1 -> random.nextInt(256)
                        else -> random.nextInt(2) * 255
                    }.toByte()
                }
                cases++
                if (attempt("$name $round", bad, if (round % 4 == 0) 1 + random.nextInt(30) else 0)) pictures++
            }
        }
        assertTrue("$cases", cases > 4000)
        assertTrue("$pictures of $cases", pictures in cases / 10..cases * 9 / 10)
    }

    @Test
    fun `refuses absurd sizes at once`() {
        val file = JpegXrSamples.file("gradient")
        val size = file.indexOf("WMPHOTO".toByteArray()) + 12
        for (width in listOf(0, 15, 16, 255, 4095, 32767, 65535)) for (height in listOf(0, 16, 4095, 65535)) {
            // The size follows the signature, the version and three bytes with settings. Small pictures have 16 bits for each number.
            val bad = file.clone()
            bad.putU16be(size, width)
            bad.putU16be(size + 2, height)
            val isPicture = attempt("$width $height", bad)
            if (width > 255 && height > 4000) assertEquals("$width $height", false, isPicture)
        }
    }

    /** True when the result is a picture. An index outside of an array would be a mistake in the program, even when it ends as an error in the file. */
    private fun attempt(name: String, file: ByteArray, minSize: Int = 0): Boolean {
        val size = check(name) { JpegXrImage.sizeOf(file) }
        val picture = check(name) { JpegXrImage.decode(file, minSize) } ?: return false
        if (minSize == 0) assertEquals(name, size, PictureSize(picture.width, picture.height))
        return true
    }

    private fun <T> check(name: String, action: () -> T): T? = try {
        action()
    } catch (error: FormatException) {
        assertTrue(name, error.message!!.isNotEmpty() && error.cause == null)
        null
    }
}
