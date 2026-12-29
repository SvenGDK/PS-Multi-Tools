package com.psmultitools.core.formats

import com.psmultitools.core.discs.FakeFile
import com.psmultitools.core.discs.FakeFolder
import com.psmultitools.core.discs.Samples
import com.psmultitools.core.io.RandomSource
import com.psmultitools.core.io.parseHex
import java.io.IOException
import org.junit.Assert.assertEquals
import org.junit.Test

/** Files and folders with the marks of all formats. The list with the results comes from the desktop program. */
class FileInspectorTest {
    private val expected = Samples.expected("inspect.txt")

    @Test
    fun `recognizes files`() {
        for ((key, value) in expected.filterKeys { it.startsWith("file ") }) {
            val (name, size, places) = key.substring(5).split('|')
            val data = ByteArray(size.toInt())
            for (place in places.split(',').filter { it.isNotEmpty() }) place.split(':').let { (offset, hex) -> parseHex(hex)!!.copyInto(data, offset.toInt()) }
            assertEquals(key, value, FileInspector.identify(FakeFile(name, data)).name)
        }
    }

    @Test
    fun `recognizes folders`() {
        for ((key, value) in expected.filterKeys { it.startsWith("folder ") }) {
            val root = FakeFolder("root")
            for (line in key.substring(7).split('|').filter { it.isNotEmpty() }) {
                val (path, text) = (line.split('>', limit = 2) + "").take(2)
                val parent = path.split('/').dropLast(1).fold(root) { folder, part -> folder.folder(part) }
                val name = path.substringAfterLast('/')
                parent.entries[name] = FakeFile(name, text.toByteArray())
            }
            assertEquals(key, value, FileInspector.identify(root).name)
        }
    }

    @Test
    fun `recognizes disc images by their content`() {
        for ((key, value) in expected.filterKeys { it.startsWith("disc ") }) {
            assertEquals(key, value, FileInspector.identify(FakeFile("x.dat", Samples.resource("inspect/${key.substring(5)}.gz"))).name)
        }
    }

    @Test
    fun `never fails`() {
        val unreadable = object : RandomSource {
            override val size = 100000L

            override fun read(position: Long, buffer: ByteArray, offset: Int, count: Int): Int = throw IOException("The drive is gone.")
        }
        assertEquals(FileKind.Unknown, FileInspector.identify(FakeFile("x.iso") { unreadable }))
        // Thousands of lists inside of each other
        assertEquals(FileKind.Unknown, FileInspector.identify(FakeFile("app.json", ("{\"pieces\":" + "[".repeat(200_000)).toByteArray())))
        // Images with damage at every place of their tables
        val iso = Samples.resource("inspect/ps3b.gz")
        for (position in 16 * 2048 until iso.size step 7) {
            val damaged = iso.copyOf().also { it[position] = (it[position].toInt() xor 0xFF).toByte() }
            FileInspector.identify(FakeFile("x.iso", damaged))
        }
    }
}
