package com.psmultitools.core.packages

import com.psmultitools.core.ConsoleId
import com.psmultitools.core.io.MemorySource
import com.psmultitools.core.io.UserException
import com.psmultitools.core.io.describe
import com.psmultitools.core.io.toHex
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertThrows
import org.junit.Assert.assertTrue
import org.junit.Test
import java.io.IOException

class PackageSummaryTest {
    private fun read(name: String, changes: String = "") = PackageSummary.read(MemorySource(TestData.change(TestData.read(name), changes)), name)

    /** All parts of a split package. */
    private fun split(start: String) = SplitSamples.packages().filterKeys { it.startsWith(start) }.map { (name, data) -> MemoryFile(name, data) }

    @Test
    fun `reads a package of the PS4`() {
        val summary = read("ps4.pkg")
        assertEquals(ConsoleId.PS4, summary.console)
        assertEquals("Sample Game \u2122 2", summary.title)
        assertEquals("CUSA12345", summary.titleId)
        assertEquals("EP0001-CUSA12345_00-SAMPLEGAME000001", summary.contentId)
        assertEquals(PackageKind.Game, summary.kind)
        assertEquals("01.03", summary.version)
        assertEquals("GD", summary.contentTypeName)
        assertEquals(6619136, summary.packageSize)
        assertEquals(6619136, summary.fileSize)
        assertTrue(summary.isComplete)
        assertEquals(TestData.read("ps4.pkg").toHex(0xFE0, 32), summary.digest)
        assertEquals(64, summary.digest.length)
        assertEquals("124 " + Dump.hash(summary.icon).substringAfter(' '), Dump.hash(Ps4Package.open(MemorySource(TestData.read("ps4.pkg")), "ps4.pkg").use { it.readFile("icon0.png") }))
    }

    @Test
    fun `names the content like the installation service`() {
        assertEquals("GD" to PackageKind.Update, read("ps4.pkg", "78=40000000").run { contentTypeName to kind })
        assertEquals("AC" to PackageKind.AddOn, read("ps4.pkg", "74=0000001B").run { contentTypeName to kind })
        assertEquals("AC" to PackageKind.Theme, read("ps4.pkg", "74=0000001B,98=00000001").run { contentTypeName to kind })
        assertEquals("AL" to PackageKind.AddOn, read("ps4.pkg", "74=0000001C").run { contentTypeName to kind })
        assertEquals("DP" to PackageKind.Update, read("ps4.pkg", "74=0000001E").run { contentTypeName to kind })
        assertEquals("" to PackageKind.Other, read("ps4.pkg", "74=00000019").run { contentTypeName to kind })
        assertEquals("GD" to PackageKind.Update, read("ps5.pkg", "D0078=60000000").run { contentTypeName to kind })
        assertEquals("AC" to PackageKind.AddOn, read("ps5.pkg", "D0074=00000021").run { contentTypeName to kind })
        assertEquals("AL" to PackageKind.AddOn, read("ps5.pkg", "D0074=00000022").run { contentTypeName to kind })
    }

    @Test
    fun `reads a package of the PS5`() {
        val summary = read("ps5.pkg")
        assertEquals(ConsoleId.PS5, summary.console)
        assertEquals("Beispiel Spiel", summary.title)
        assertEquals("PPSA54321", summary.titleId)
        assertEquals("UP0002-PPSA54321_00-SAMPLEGAME000005", summary.contentId)
        assertEquals(PackageKind.Game, summary.kind)
        assertEquals("01.002.003", summary.version)
        assertEquals("GD", summary.contentTypeName)
        // The installation data behind the metadata is not part of the size in the header.
        assertEquals(0xF0000, summary.packageSize)
        assertEquals(998387, summary.fileSize)
        assertTrue(summary.isComplete)
        assertEquals("", summary.digest)
        assertEquals(125, summary.icon!!.size)
        assertFalse(summary.hasOnlyDetails)
    }

    @Test
    fun `reads the metadata of a package of the PS5`() {
        val summary = read("ps5.pkg", "part:D0000+20000")
        assertEquals(ConsoleId.PS5, summary.console)
        assertEquals("Beispiel Spiel", summary.title)
        assertEquals("GD", summary.contentTypeName)
        assertEquals(0x20000, summary.fileSize)
        assertTrue(summary.hasOnlyDetails)
        assertFalse(summary.isComplete)
        assertEquals(125, summary.icon!!.size)
    }

    @Test
    fun `reads split packages without joining them`() {
        val ps5 = PackageMerger.find(split("x")).sets.single()
        ps5.open().use { source ->
            val whole = read("ps5.pkg")
            val summary = PackageSummary.read(source, ps5.outputName)
            assertEquals(whole.contentId, summary.contentId)
            assertEquals(whole.packageSize, summary.packageSize)
            assertEquals(0xF0000, summary.fileSize)
            assertArrayEquals(whole.icon, summary.icon)
        }
        // The parts of the PS4 package are only the start of it.
        val ps4 = PackageMerger.find(split("y")).sets.single()
        assertEquals("The parts are smaller than the package: 8.00 KB of 6.31 MB. A part is missing or incomplete.", ps4.problem)
        assertThrows(UserException::class.java) { ps4.open() }
    }

    @Test
    fun `leaves the source open and reads little`() {
        for ((name, most) in listOf("ps4.pkg" to 3, "ps5.pkg" to 3)) {
            val source = CountingSource(MemorySource(TestData.read(name)))
            PackageSummary.read(source, name)
            assertFalse(source.isClosed)
            assertTrue("$name: ${source.reads} reads", source.reads <= most)
            assertTrue("$name: ${source.bytes} bytes", source.bytes <= most * 0x10000)
            source.close()
        }
    }

    @Test
    fun `reads what there is of an incomplete package`() {
        val ps4 = read("ps4.pkg", "cut:3000")
        assertEquals("CUSA12345", ps4.title)
        assertEquals("EP0001-CUSA12345_00-SAMPLEGAME000001", ps4.contentId)
        assertEquals("", ps4.version)
        assertNull(ps4.icon)
        assertFalse(ps4.isComplete)
        val ps5 = read("ps5.pkg", "cut:D4000")
        assertEquals("Beispiel Spiel", ps5.title)
        assertNull(ps5.icon)
        assertFalse(ps5.isComplete)
    }

    @Test
    fun `says clearly when a file is something else`() {
        fun problem(name: String, data: ByteArray, fileName: String = name): String = try {
            PackageSummary.read(MemorySource(data), fileName).toString()
        } catch (error: UserException) {
            describe(error)
        } catch (error: IOException) {
            describe(error)
        }
        assertEquals("ps3.pkg is not a package of the PS4 or PS5.", problem("ps3.pkg", TestData.read("ps3.pkg")))
        assertEquals("game.zip is not a package of the PS4 or PS5.", problem("game.zip", ByteArray(0)))
        assertEquals("game.pkg is not a package of the PS4 or PS5.", problem("game.pkg", ByteArray(5000)))
        assertEquals("x_1.pkg is a middle part of a split package. Open x_sc.pkg.", problem("x_1.pkg", ByteArray(5000)))
        assertEquals("ps4.pkg is not a PS4 package.", problem("ps4.pkg", TestData.change(TestData.read("ps4.pkg"), "cut:800")))
        assertEquals("x_0.pkg is incomplete. Its details are in x_sc.pkg. Open that file.", problem("ps5.pkg", TestData.change(TestData.read("ps5.pkg"), "cut:A0000"), "x_0.pkg"))
        assertEquals("ps5.pkg is incomplete. Its details are in the missing end of the file.", problem("ps5.pkg", TestData.change(TestData.read("ps5.pkg"), "cut:90000")))
    }
}
