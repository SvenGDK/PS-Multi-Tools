package com.psmultitools.core.ps2

import com.psmultitools.core.discs.Neighbours
import com.psmultitools.core.discs.Samples
import com.psmultitools.core.discs.Samples.attempt
import com.psmultitools.core.discs.Samples.with
import com.psmultitools.core.io.DiskFile
import com.psmultitools.core.io.MemorySource
import com.psmultitools.core.io.parseHex
import org.junit.Assert.assertEquals
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder

class CheatCodesTest {
    @get:Rule
    val temporary = TemporaryFolder()

    private val expected = Samples.expected("ps2.txt.gz")

    @Test
    fun `converts cheats like the desktop program`() {
        for (i in generateSequence(0) { it + 1 }.takeWhile { "cheats.$it.text" in expected }) {
            val text = expected.getValue("cheats.$i.text")
            assertEquals(expected["cheats.$i.kind"], "${name(CheatCodes.isPnach(text))} ${CheatCodes.count(text)}")
            for (letters in CodeLetters.entries) for (flag in listOf(false, true)) {
                val key = "$letters.${name(flag)}"
                assertEquals("raw $i $key", expected["cheats.$i.raw.$key"], CheatCodes.toRaw(text, skipTitle = flag, skipBlankLines = flag, letters = letters))
                assertEquals("pnach $i $key", expected["cheats.$i.pnach.$key"], CheatCodes.toPnach(text, if (flag) " My title " else "", namesAsGroups = !flag, skipBlankLines = flag, letters = letters))
            }
        }
    }

    @Test
    fun `reads files with cheats`() {
        for ((key, value) in expected.filterKeys { it.startsWith("cheatfile ") }) {
            assertEquals(key, value, CheatCodes.read(DiskFile(temporary.root.with("x.pnach", parseHex(key.split(' ')[2])!!))))
        }
        assertEquals("! x.bin is not a text file.", attempt { CheatCodes.read(DiskFile(temporary.root.with("x.bin", Samples.mixed(4, 5000)))) })
        assertEquals("! big.txt is too large for a file with cheats.", attempt { CheatCodes.read(DiskFile(temporary.root.with("big.txt", ByteArray((4 shl 20) + 1)))) })
    }

    @Test
    fun `tells pasted text from typed text`() {
        val pnach = "patch=1,EE,2012ABCD,extended,00000001\n"
        val raw = "2012ABCD 00000001\n"
        for ((before, after) in listOf("" to pnach, pnach to raw, raw to pnach, raw to raw + raw, raw to "2012ABCE 00000001\n".replace("ABCE", "FFFF"), "\n" to raw)) {
            assertEquals("$before -> $after", true, CheatCodes.isPasted(before, after))
        }
        // One letter more, one less, another one, or a deleted line
        for ((before, after) in listOf("" to "p", raw to raw + "2", raw to raw.dropLast(1), raw to raw.replace('D', 'E'), raw + raw to raw, raw to "", raw to raw, "11" to "111")) {
            assertEquals("$before -> $after", false, CheatCodes.isPasted(before, after))
        }
    }

    @Test
    fun `suggests names for files`() {
        assertEquals(expected["pnachname"], CheatCodes.pnachName("SLUS-20062", 0x1A2B3C) + "|" + CheatCodes.pnachName("", 0xFFFFFFFF))
        val game = Ps2Program("SLUS-20062", 0x1A2B3C4D)
        assertEquals("SLUS-20062_1A2B3C4D.pnach", CheatCodes.fileName(isPnach = true, "SLUS_200.62.cht", game))
        assertEquals("SLUS_200.62.cht", CheatCodes.fileName(isPnach = false, "my cheats.txt", game))
        assertEquals("SLES_123.45.cht", CheatCodes.fileName(isPnach = false, "SLES-12345_ABCDEF01.pnach"))
        assertEquals("my cheats.cht", CheatCodes.fileName(isPnach = false, "my cheats.txt"))
        assertEquals("cheats.pnach", CheatCodes.fileName(isPnach = true))
        assertEquals("No codes found", CheatCodes.countText("text"))
        assertEquals("1 code", CheatCodes.countText("2012ABCD 00000001"))
        assertEquals("2 codes", CheatCodes.countText("2012ABCD 00000001\n2012ABCD 00000002"))
    }

    @Test
    fun `calculates the CRC of programs`() {
        for ((key, value) in expected.filterKeys { it.startsWith("crc ") }) {
            assertEquals(key, value, Ps2Elf.crc(MemorySource(Samples.noise(60, key.substringAfter(' ').toInt()))).toString(16).uppercase().padStart(8, '0'))
        }
        for ((key, value) in expected.filterKeys { it.startsWith("program ") }) {
            val name = key.substringAfter(' ')
            val file = DiskFile(temporary.root.with(name, Samples.resource("ids/$name.gz")))
            assertEquals(key, value, attempt { Ps2Elf.ofDisc(file, Neighbours.None).let { "${it.id} ${it.crc.toString(16).uppercase().padStart(8, '0')}" } })
        }
    }

    private fun name(value: Boolean) = if (value) "True" else "False"
}
