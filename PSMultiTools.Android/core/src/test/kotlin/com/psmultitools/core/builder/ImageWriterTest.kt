package com.psmultitools.core.builder

import com.psmultitools.core.extract.TestPackages
import com.psmultitools.core.io.Operation
import com.psmultitools.core.io.putI32le
import com.psmultitools.core.io.putI64le
import com.psmultitools.core.media.MemoryTarget
import org.junit.Assert.assertEquals
import org.junit.Test

/** Writes images with files of all sizes around those of the blocks, and compares them with the ones of the C# library. */
class ImageWriterTest {
    @Test
    fun `images are the same as those of the desktop program`() {
        val expected = BuildData.lines("images-expected.txt")
        val actual = Samples.read(BuildData.lines("images.txt")).flatMap { case -> listOf(true, false).map { describe(case, it) } }
        assertEquals(expected.size, actual.size)
        for (i in expected.indices) assertEquals(expected[i], actual[i])
    }

    /** The checksum of the image, and everything that the container needs to know about it. */
    private fun describe(case: Samples.Case, isPacked: Boolean): String {
        val (folders, files) = case.files.partition { it.kind == "folder" }
        val layout = ImageLayout(files.map { SourceFile(it.path, it.data, it.kind == "module") }, folders.map { it.path })
        var data = ByteArray(0)
        val image = ImageWriter(layout, MemoryTarget({ data }, { data = it }), 0, isPacked, Operation()).write()
        val checksums = ByteArray(image.checksums.count * 4).also { for (i in 0 until image.checksums.count) it.putI32le(i * 4, image.checksums[i]) }
        val sums = ByteArray(layout.blocks.size * 16)
        for ((i, block) in layout.blocks.withIndex()) {
            sums.putI64le(i * 16, block.checksum)
            sums.putI64le(i * 16 + 8, block.shortChecksum)
        }
        val name = "${case.name} ${if (isPacked) "True" else "False"} ${data.size} ${TestPackages.hash(data)}"
        val hashes = listOf(bytesOf(image.digests), checksums, bytesOf(image.blockDigests), sums).joinToString(" ") { TestPackages.hash(it).take(16) }
        val places = "${image.packedBlocks} ${image.tablesOffset} ${image.superblock} ${image.blockTable.size} ${layout.gaps} ${image.parts.joinToString("+")}"
        return "$name $hashes $places"
    }

    private fun bytesOf(digests: DigestList) = ByteArray(digests.count * 32).also { for (i in 0 until digests.count) digests.copyTo(i, it, i * 32) }
}
