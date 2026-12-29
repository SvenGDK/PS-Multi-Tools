package com.psmultitools.core.packages

import com.psmultitools.core.io.MemorySource
import com.psmultitools.core.io.Operation
import com.psmultitools.core.io.RandomSource
import com.psmultitools.core.io.RandomTarget
import com.psmultitools.core.io.StorageEntry
import com.psmultitools.core.io.StorageFile
import com.psmultitools.core.io.i64le
import com.psmultitools.core.io.putI64be
import com.psmultitools.core.io.putI64le
import com.psmultitools.core.io.slice
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import kotlin.random.Random

/** Packages of the PS4 and PS5 can have more than 100 GB. These have the content of the small ones and zeros in between. */
class LargePackagesTest {
    /** Zeros with some pieces of content. */
    private class SparseSource(override val size: Long, private val pieces: Map<Long, ByteArray>) : RandomSource {
        override fun read(position: Long, buffer: ByteArray, offset: Int, count: Int): Int {
            if (position >= size) return -1
            val part = minOf(count.toLong(), size - position).toInt()
            buffer.fill(0, offset, offset + part)
            for ((start, data) in pieces) {
                val from = maxOf(start, position)
                val to = minOf(start + data.size, position + part)
                if (from < to) data.copyInto(buffer, offset + (from - position).toInt(), (from - start).toInt(), (to - start).toInt())
            }
            return part
        }
    }

    private class SourceFile(override val name: String, private val source: RandomSource) : StorageFile {
        override val size: Long get() = source.size
        override val modified: Long get() = 0
        override val location: String get() = name

        override fun open(): RandomSource = source

        override fun edit(): RandomTarget = throw UnsupportedOperationException()

        override fun replace(data: ByteArray) = throw UnsupportedOperationException()

        override fun rename(name: String): StorageEntry = SourceFile(name, source)

        override fun delete() {}
    }

    private val small = TestData.read("ps5.pkg")

    /** Place of the container in the large package. */
    private val container = CONTAINER + MORE

    private fun ps5(): RandomSource {
        val start = small.copyOf(CONTAINER)
        start.putI64le(0x18, start.i64le(0x18) + MORE)
        start.putI64le(0x58, container)
        return SparseSource(small.size + MORE, mapOf(0L to start, container to small.copyOfRange(CONTAINER, small.size)))
    }

    private fun ps4(fileSize: Long = LARGE): RandomSource {
        val start = TestData.read("ps4.pkg").copyOf()
        start.putI64be(0x430, LARGE)
        return SparseSource(fileSize, mapOf(0L to start))
    }

    /** The package in parts of 4 GB, and the container as the last one when it has its own part. */
    private fun split(source: RandomSource, end: Long, last: Long?): List<StorageFile> {
        val parts = (0 until end step PART).mapIndexed { i, start -> SourceFile("big_$i.pkg", source.slice(start, minOf(PART, end - start))) }
        return if (last == null) parts else parts + SourceFile("big_sc.pkg", source.slice(end, last - end))
    }

    @Test
    fun `reads a package of the PS5`() {
        val expected = Ps5Package.open(MemorySource(small), "small.pkg")
        val source = CountingSource(ps5())
        Ps5Package.open(source, "big.pkg").use { pack ->
            assertEquals(container, pack.containerOffset)
            assertEquals(expected.imageSize + MORE, pack.imageSize)
            assertTrue(pack.isComplete)
            assertEquals(expected.contentId, pack.contentId)
            assertEquals(expected.isFakeSigned, pack.isFakeSigned)
            assertEquals(expected.paramJson, pack.paramJson)
            assertEquals(expected.entries.map { it.name to it.size }, pack.entries.map { it.name to it.size })
            assertArrayEquals(expected.readIcon(), pack.readIcon())
            for (entry in pack.entries) assertArrayEquals(entry.name, expected.readFile(entry.name), pack.readFile(entry.name))
            assertArrayEquals(expected.readSupplement(Ps5PackageTables.CONFIGURATION_PATH), pack.readSupplement(Ps5PackageTables.CONFIGURATION_PATH))
            val lines = Ps5PackageCheck.run(pack, "", withContent = false, Operation()).lines
            assertEquals(Ps5PackageCheck.run(expected, "", withContent = false, Operation()).lines.drop(1), lines.drop(1))
        }
        assertTrue("${source.bytes} bytes", source.bytes < 2 shl 20)
    }

    @Test
    fun `reads a package of the PS4`() {
        val summary = PackageSummary.read(ps4(), "big.pkg")
        assertEquals(LARGE, summary.packageSize)
        assertEquals(LARGE, summary.fileSize)
        assertTrue(summary.isComplete)
        assertEquals("CUSA12345", summary.titleId)
        assertEquals(124, summary.icon!!.size)
        assertNull(PackageInfo.open(ps4(), "big.pkg").use { it.warning })
        assertFalse(PackageSummary.read(ps4(LARGE - 1), "big.pkg").isComplete)
        assertEquals("The file is incomplete: 60.0 GB is missing at the end. Download or copy it again.", PackageInfo.open(ps4(40L shl 30), "big.pkg").use { it.warning })
    }

    @Test
    fun `joins parts of 4 GB`() {
        val ps5 = PackageMerger.find(split(ps5(), container, small.size + MORE).reversed()).sets.single()
        assertNull(ps5.problem)
        assertEquals(small.size + MORE, ps5.size)
        assertEquals("UP0002-PPSA54321_00-SAMPLEGAME000005", PackageSummary.read(ps5.open(), ps5.outputName).contentId)

        // Part 10 comes behind part 9, not behind part 1.
        val files = split(ps4(), LARGE, null)
        assertEquals(26, files.size)
        val ps4 = PackageMerger.find(files.shuffled(Random(5))).sets.single()
        assertNull(ps4.problem)
        assertEquals(files.map { it.name }, ps4.parts.map { it.name })
        assertEquals(LARGE, PackageSummary.read(ps4.open(), ps4.outputName).fileSize)
        assertEquals("Part big_13.pkg is missing.", PackageMerger.find(files - files[13]).sets.single().problem)
        assertEquals("The parts are smaller than the package: 96.0 GB of 100 GB. A part is missing or incomplete.", PackageMerger.find(files.dropLast(2)).sets.single().problem)
    }

    private companion object {
        const val CONTAINER = 0xD0000
        const val PART = 4L shl 30
        const val MORE = (9L shl 30) + 0x30000

        /** 25 parts of 4 GB and a small one. */
        const val LARGE = (100L shl 30) + 0x10000
    }
}
