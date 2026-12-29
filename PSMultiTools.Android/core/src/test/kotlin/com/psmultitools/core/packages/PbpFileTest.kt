package com.psmultitools.core.packages

import com.psmultitools.core.io.DiskFolder
import com.psmultitools.core.io.MemorySource
import com.psmultitools.core.io.Operation
import com.psmultitools.core.io.StorageFile
import com.psmultitools.core.io.UserException
import com.psmultitools.core.io.describe
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertThrows
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import java.io.File
import java.util.concurrent.CancellationException

class PbpFileTest {
    @get:Rule
    val temporary = TemporaryFolder()

    private val sample = TestData.read("EBOOT.PBP")

    private fun open(data: ByteArray = sample) = PbpFile.open(MemorySource(data), "EBOOT.PBP")

    private fun problem(block: () -> Unit): String = describe(assertThrows(UserException::class.java) { block() })

    /** The parts of the sample. The empty ones are null. */
    private fun parts(): List<StorageFile?> = open().use { file -> PbpFile.names.map { name -> file.read(name)?.let { MemoryFile(name, it) } } }

    @Test
    fun `builds the same file from its parts`() {
        val operation = Operation()
        val target = DiskFolder(temporary.root)
        val written = PbpFile.pack(parts(), target, "NEW.PBP", operation)
        assertEquals("NEW.PBP", written.name)
        assertArrayEquals(sample, File(target.file, "NEW.PBP").readBytes())
        assertEquals(1.0, operation.progress.value.fraction!!, 0.0)

        // An empty file is the same as a missing part.
        PbpFile.pack(List(8) { MemoryFile("empty", ByteArray(0)) }, target, "EMPTY.PBP", Operation())
        PbpFile.open(target.find("EMPTY.PBP") as StorageFile).use { file ->
            assertEquals(40, file.size)
            assertTrue(file.sections.all { it.isEmpty && it.offset == 40L })
            assertEquals(PbpContent.None, file.content)
            assertEquals("", file.discId)
            assertEquals(emptyList<PbpSection>(), file.extract(target, Operation()))
        }
        assertThrows(IllegalArgumentException::class.java) { PbpFile.pack(listOf(null), target, "x", Operation()) }
    }

    @Test
    fun `extracts the parts that have content`() {
        val target = DiskFolder(temporary.root)
        val written = open().use { it.extract(target, Operation()) }
        assertEquals(listOf("PARAM.SFO", "ICON0.PNG", "PIC1.PNG", "SND0.AT3", "DATA.PSP", "DATA.PSAR"), written.map { it.name })
        assertEquals(written.map { it.name }.sorted(), target.list().map { it.name }.sorted())
        assertArrayEquals(TestData.noise(16, 123), File(target.file, "DATA.PSP").readBytes())
        assertArrayEquals(TestData.noise(15, 50), File(target.file, "SND0.AT3").readBytes())
        for (section in written) assertEquals(section.size, File(target.file, section.name).length())
    }

    @Test
    fun `reads parts and their first bytes`() = open().use { file ->
        assertEquals(0x10000, file.version)
        assertArrayEquals("NPUMDIMG".toByteArray(), file.readStart("data.psar", 8))
        assertEquals(300, file.readStart("DATA.PSAR", 5000).size)
        assertNull(file.read("DATA.PSAR", 299))
        assertNull(file.read("ICON1.PMF"))
        assertEquals(PbpContent.PspDisc, file.content)
        assertEquals("PSP disc image", file.content.label)
    }

    @Test
    fun `knows the content of the last part`() {
        fun content(start: String) = open(sample.copyOf().also { start.toByteArray().copyInto(it, 864) }).use { it.content }
        assertEquals(PbpContent.Ps1Disc, content("PSISOIMG"))
        assertEquals(PbpContent.Ps1Discs, content("PSTITLEIMG"))
        assertEquals(PbpContent.Firmware, content("PSAR0000"))
        assertEquals(PbpContent.Other, content("OTHER000"))
        // Without an image of a disc the ID comes from the parameters.
        open(sample.copyOf().also { "PSISOIMG".toByteArray().copyInto(it, 864) }).use { assertEquals(it.readSfo()!!.text("DISC_ID"), it.discId) }
    }

    @Test
    fun `finds damage and wrong files`() {
        assertEquals("EBOOT.PBP is not a PBP file.", problem { open(ByteArray(100)) })
        assertEquals("EBOOT.PBP is not a PBP file.", problem { open(sample.copyOf(39)) })
        assertEquals("EBOOT.PBP is damaged or incomplete: DATA.PSP lies outside of the file.", problem { open(sample.copyOf(860)) })
        assertEquals("EBOOT.PBP is damaged or incomplete: PARAM.SFO lies outside of the file.", problem { open(TestData.change(sample, "8=27")) })
        val source = CountingSource(MemorySource(ByteArray(0)))
        assertThrows(UserException::class.java) { PbpFile.open(source, "x") }
        assertTrue(source.isClosed)
    }

    @Test
    fun `checks files before packing`() {
        fun check(part: String, content: String) = PbpFile.checkPart(part, MemoryFile("file", content.toByteArray(Charsets.ISO_8859_1)))
        for (part in PbpFile.names) assertEquals("This file is empty.", check(part, ""))
        for ((part, right, text) in listOf(
            Triple("PARAM.SFO", "\u0000PSF", "This is not a PARAM.SFO file."), Triple("ICON0.PNG", "\u0089PNG", "This is not a PNG picture."),
            Triple("PIC1.PNG", "\u0089PNG", "This is not a PNG picture."), Triple("ICON1.PMF", "PSMF", "This is not a PMF video."),
            Triple("SND0.AT3", "RIFF", "This is not an ATRAC3 sound file."), Triple("DATA.PSP", "~PSP", "This is not a PSP program. It has to start with ~PSP or ELF."),
            Triple("DATA.PSP", "\u007FELF", "This is not a PSP program. It has to start with ~PSP or ELF."),
        )) {
            assertNull(part, check(part, right + "more"))
            assertEquals(text, check(part, "other"))
        }
        assertNull(check("DATA.PSAR", "x"))
    }

    @Test
    fun `leaves no partial file behind`() {
        val target = DiskFolder(temporary.root)
        val operation = Operation()
        operation.cancel()
        assertThrows(CancellationException::class.java) { PbpFile.pack(parts(), target, "NEW.PBP", operation) }
        assertThrows(CancellationException::class.java) { open().use { it.extract(target, operation) } }
        assertEquals(emptyList<String>(), target.list().map { it.name })

        // The offsets are 32-bit numbers.
        val large = object : StorageFile by MemoryFile("large", ByteArray(0)) {
            override val size: Long get() = 5L shl 30
        }
        assertTrue(problem { PbpFile.pack(List(8) { if (it == 6) large else null }, target, "NEW.PBP", Operation()) }.startsWith("The files are too large for a PBP file."))
    }
}
