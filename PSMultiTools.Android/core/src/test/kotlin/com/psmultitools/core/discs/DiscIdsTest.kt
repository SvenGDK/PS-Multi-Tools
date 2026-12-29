package com.psmultitools.core.discs

import com.psmultitools.core.discs.Samples.with
import com.psmultitools.core.io.DiskFile
import org.junit.Assert.assertEquals
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder

class DiscIdsTest {
    @get:Rule
    val temporary = TemporaryFolder()

    private val expected = Samples.expected("images.txt")

    @Test
    fun `finds the ids of discs`() {
        for (name in expected.getValue("ids").split(' ')) {
            val file = DiskFile(temporary.root.with("$name.iso", Samples.resource("ids/$name.iso.gz")))
            val found = DiscImage.open(file).use { "${DiscIds.read(it)} ${DiscIds.bootFile(it)} ${DiscIds.isPs2(it).toString().replaceFirstChar { c -> c.uppercase() }} ${DiscIds.find(file)}" }
            assertEquals(name, expected["ids.$name"], found)
        }
    }

    @Test
    fun `finds ids in texts`() {
        val texts = listOf(
            "cdrom0:\\SLUS_200.62;1", "SLUS20062", "slus-200.62", "XSLUS_200.62", "SLUS_200.623", "SLUS_200.6", "abc SCES 12345 def", "SLUS__200.62", "SLES-1234",
            "BLUS30001", "", "SLUS_200.62 SLES_000.01", "1SLUS_200.62",
        )
        assertEquals(expected["normalize"], texts.joinToString("|") { DiscIds.normalize(it).toString() })
        assertEquals(expected["bootname"], (texts + "SLUS-20062").joinToString("|") { DiscIds.toBootName(it) })
        assertEquals(expected["region"], listOf("SLES-1", "SCUS-1", "slpm-1", "SLKA", "SCAJ", "SCCS", "PAPX", "PUPX", "XXXX", "SL", "").joinToString("|") { DiscIds.regionOf(it) })
    }

    @Test
    fun `searches files without file system`() {
        fun search(before: Int, line: String, wholeFile: Boolean = false): String {
            val data = Samples.noise(9, before) + line.toByteArray() + Samples.noise(10, 1000)
            return DiscIds.find(DiskFile(temporary.root.with("search.bin", data)), wholeFile = wholeFile).toString()
        }
        assertEquals(expected["search"], search((1 shl 20) + 200, " BOOT = cdrom:\\SLES_987.65;1 "))
        // The line stands on the border of two blocks.
        val line = " BOOT2 = cdrom0:\\SLES_555.55;1 "
        assertEquals(expected["search.border"], search((1 shl 20) + 256 - 20, line))
        assertEquals(expected["search.far"], search((7 shl 20) + 256 - 20, line) + " " + search((7 shl 20) + 256 - 20, line, wholeFile = true))
    }
}
