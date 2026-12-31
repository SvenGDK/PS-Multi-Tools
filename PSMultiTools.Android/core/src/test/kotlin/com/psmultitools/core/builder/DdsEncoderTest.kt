package com.psmultitools.core.builder

import com.psmultitools.core.extract.TestPackages
import com.psmultitools.core.imaging.DdsImage
import com.psmultitools.core.io.Operation
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test
import kotlin.concurrent.thread
import kotlin.math.abs

/** Encodes generated pictures (BC7) and compares them with the ones of the C# library. */
class DdsEncoderTest {
    @Test
    fun `pictures are the same as those of the desktop program`() {
        Workers(4).use { workers ->
            for (line in BuildData.lines("pictures.txt")) {
                val (kind, width, height, seed, source) = line.split(' ')
                val picture = SamplePictures.make(kind, width.toInt(), height.toInt(), seed.toInt())
                assertEquals(line, source, TestPackages.hash(SamplePictures.bytesOf(picture)).take(16))
                assertEquals(line, line.substringAfterLast(' '), TestPackages.hash(DdsEncoder.encode(picture, workers, Operation())))
            }
        }
    }

    /** The progress counts the pixels of all pictures. It never goes back, also when several threads write pictures. */
    @Test
    fun `the progress of several pictures only goes forward`() {
        val progress = Operation()
        val pictures = DdsPictures(Operation()).also { it.progress = progress }
        val files = List(4) { i -> pictures.create(SourceFile("a.png", SamplePng.make("256:${128 + i * 64}:soft:6:8:0", i)), "a.dds")!! }
        val writers = files.map { file -> thread { file.open().close() } }
        var last = 0L
        while (writers.any { it.isAlive }) {
            val done = progress.progress.value.done
            assertTrue("$done after $last", done >= last)
            last = done
        }
        assertEquals(pictures.pixels, progress.progress.value.done)
    }

    @Test
    fun `a soft picture looks the same after reading it again`() {
        for (kind in listOf("soft", "smooth+")) {
            val picture = SamplePictures.make(kind, 64, 48, 3)
            val again = DdsImage.decode(Workers(1).use { DdsEncoder.encode(picture, it, Operation()) })
            assertEquals(64, again.width)
            assertEquals(48, again.height)
            val differences = picture.argb.indices.flatMap { i -> (0..24 step 8).map { shift -> abs((picture.argb[i] ushr shift and 255) - (again.argb[i] ushr shift and 255)) } }
            assertTrue("$kind differs by ${differences.max()}", differences.max() <= 24)
            assertTrue("$kind differs by ${differences.average()} on average", differences.average() < 3)
        }
    }
}
