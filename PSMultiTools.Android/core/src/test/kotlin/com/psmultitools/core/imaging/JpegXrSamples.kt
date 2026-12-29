package com.psmultitools.core.imaging

import com.psmultitools.core.io.i32le
import com.psmultitools.core.io.putI32be
import com.psmultitools.core.io.putI32le
import com.psmultitools.core.io.putU16be
import com.psmultitools.core.io.putU16le
import com.psmultitools.core.io.u16le
import java.io.ByteArrayOutputStream
import java.util.zip.CRC32
import java.util.zip.ZipInputStream

/** Small files that Windows has written, with the results of the desktop program. Its numbers are the same as those of the decoder of Windows. */
internal object JpegXrSamples {
    /** What a file has to give. The checksum counts the pixels as red, green, blue and alpha. */
    class Result(val name: String, val minSize: Int, val width: Int, val height: Int, val checksum: String)

    private val entries: Map<String, ByteArray> = ZipInputStream(javaClass.getResourceAsStream("/jpegxr/files.zip")!!).use { zip ->
        generateSequence { zip.nextEntry }.associate { it.name to zip.readBytes() }
    }

    val files: Map<String, ByteArray> = entries.filterKeys { it.endsWith(".jxr") }

    val results: List<Result> = lines("expected.txt").map { (name, minSize, width, height, checksum) -> Result(name, minSize.toInt(), width.toInt(), height.toInt(), checksum) }

    /** The light of each square with 16 x 16 pixels in the pictures with this name: red, green and blue of BT.709 in candela per square meter. */
    fun light(name: String): List<DoubleArray> = lines("colors.txt").filter { it[0] == name }.map { line -> DoubleArray(3) { line[it + 1].toDouble() } }

    private fun lines(name: String) = String(entries.getValue(name)).lines().filter { it.isNotEmpty() }.map { it.split(' ') }

    fun file(name: String): ByteArray = files.getValue("$name.jxr").clone()

    fun checksum(picture: Picture): String {
        val bytes = ByteArray(picture.argb.size * 4)
        for ((i, pixel) in picture.argb.withIndex()) bytes.putI32be(i * 4, (pixel shl 8) or (pixel ushr 24))
        return "%08x".format(CRC32().run { update(bytes); value })
    }

    /** Place of the value of a tag in the container. */
    fun tag(file: ByteArray, number: Int): Int {
        val list = file.i32le(4)
        return (0 until file.u16le(list)).map { list + 2 + it * 12 }.first { file.u16le(it) == number } + 8
    }

    /** The file with another value in a tag. */
    fun withTag(file: ByteArray, number: Int, value: Int): ByteArray = file.clone().also {
        val place = tag(it, number)
        it.putU16le(place - 6, 4)
        it.putI32le(place, value)
    }

    /** A color profile with a name, and with a curve or the numbers of the tag cicp. */
    fun profile(name: String, curve: IntArray? = null, codes: ByteArray? = null): ByteArray {
        val text = ByteArray(28 + name.length * 2).also {
            "mluc".toByteArray().copyInto(it)
            it.putI32be(8, 1)
            it.putI32be(12, 12)
            "enUS".toByteArray().copyInto(it, 16)
            it.putI32be(20, name.length * 2)
            it.putI32be(24, 28)
            name.toByteArray(Charsets.UTF_16BE).copyInto(it, 28)
        }
        val tone = ByteArray(12 + (curve?.size ?: 0) * 2).also {
            "curv".toByteArray().copyInto(it)
            it.putI32be(8, curve?.size ?: 0)
            curve?.forEachIndexed { i, value -> it.putU16be(12 + i * 2, value) }
        }
        val tags = listOf("desc" to text, "rTRC" to tone, "gTRC" to tone, "bTRC" to tone) + (if (codes == null) emptyList() else listOf("cicp" to "cicp".toByteArray() + ByteArray(4) + codes))
        val head = ByteArray(128 + 4 + tags.size * 12)
        val data = ByteArrayOutputStream()
        "mntrRGB XYZ ".toByteArray().copyInto(head, 12)
        "acsp".toByteArray().copyInto(head, 36)
        head.putI32be(128, tags.size)
        tags.forEachIndexed { i, (tag, bytes) ->
            val entry = 132 + i * 12
            tag.toByteArray().copyInto(head, entry)
            head.putI32be(entry + 4, head.size + data.size())
            head.putI32be(entry + 8, bytes.size)
            data.write(bytes)
            while (data.size() % 4 != 0) data.write(0)
        }
        head.putI32be(0, head.size + data.size())
        return head + data.toByteArray()
    }
}
