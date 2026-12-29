package com.psmultitools.core.discs

import com.psmultitools.core.discs.Samples.attempt
import com.psmultitools.core.discs.Samples.with
import com.psmultitools.core.io.DiskFile
import com.psmultitools.core.io.DiskFolder
import com.psmultitools.core.io.Operation
import com.psmultitools.core.io.parseHex
import org.junit.Assert.assertEquals
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder

/** The patches for ESR and POPS change the same bytes as the desktop program. */
class PatchTest {
    @get:Rule
    val temporary = TemporaryFolder()

    private val expected = Samples.expected("packed.txt")
    private val folder get() = DiskFolder(temporary.root)

    @Test
    fun `adds and removes the ESR patch`() {
        val changes = mapOf<String, (ByteArray) -> Unit>(
            "normal" to { },
            "used14" to { it[14 * 2048] = 1 },
            "used139" to { it[140 * 2048 - 1] = 1 },
            "free140" to { it[140 * 2048] = 1 },
            "noudf" to { it[20 * 2048 + 2] = 0 },
            "lateudf" to { it[20 * 2048 + 2] = 0; "NSR03".toByteArray().copyInto(it, 79 * 2048 + 1) },
            "toolateudf" to { it[20 * 2048 + 2] = 0; "NSR03".toByteArray().copyInto(it, 80 * 2048 + 1) },
            "other" to { it[50 * 2048] = 6 },
            "other34" to { it[34 * 2048 + 25] = 0 },
            "length" to { it[34 * 2048 + 11] = -1 },
        )
        for ((name, change) in changes) {
            val file = DiskFile(temporary.root.with("$name.iso", Samples.resource("esr.iso.gz").also(change)))
            fun state() = attempt { EsrPatch.check(file).let { "${name(it.isPatched)} ${name(it.isAreaFree)}" } } + " " + Samples.sha1(file.open())
            fun apply() = attempt { EsrPatch.apply(file); "applied" }
            fun remove() = attempt { EsrPatch.remove(file); "removed" }
            assertEquals(name, expected["esr.$name"], listOf(state(), remove(), apply(), state(), apply(), remove(), state()).joinToString("\n"))
        }
        val small = DiskFile(temporary.root.with("esrsmall.iso", Samples.resource("esr.iso.gz").copyOf(140 * 2048 - 1)))
        assertEquals(expected["esr.small"], attempt { EsrPatch.check(small).toString() })
    }

    @Test
    fun `writes a patched copy and keeps the original`() {
        val original = DiskFile(temporary.root.with("Game.iso", Samples.resource("esr.iso.gz")))
        val before = Samples.sha1(original.open())
        val states = expected.getValue("esr.normal").split('\n')
        val patched = EsrJobs.copy(original, true, folder, EsrJobs.copyName(original.name, true), Operation())
        assertEquals("Game (ESR).iso was patched. Burn it to a DVD and start it with ESR.", patched.message)
        val copy = patched.files.single() as DiskFile
        assertEquals("Game (ESR).iso", copy.name)
        assertEquals(states[3], "True True " + Samples.sha1(copy.open()))
        assertEquals(before, Samples.sha1(original.open()))
        assertEquals("! Game (ESR).iso is already patched.", attempt { EsrJobs.copy(copy, true, folder, "x.iso", Operation()).message })
        assertEquals("! The copy needs a different name or folder than the original.", attempt { EsrJobs.copy(copy, false, folder, "game (esr).iso", Operation()).message })
        val restored = EsrJobs.copy(copy, false, folder, EsrJobs.copyName(copy.name, false), Operation()).files.single() as DiskFile
        assertEquals("Game (ESR) (original).iso", restored.name)
        assertEquals(before, Samples.sha1(restored.open()))
    }

    @Test
    fun `asks before data is lost`() {
        val file = DiskFile(temporary.root.with("a.iso", Samples.resource("esr.iso.gz")))
        assertEquals(null, EsrJobs.warning(file, isAdding = true))
        assertEquals("! This image is not patched.", attempt { EsrJobs.warning(file, isAdding = false).toString() })
        assertEquals("a.iso was patched. Burn it to a DVD and start it with ESR.", EsrJobs.change(file, isAdding = true, Operation()).message)
        assertEquals("Patched for ESR", EsrJobs.label(EsrPatch.check(file)))
        assertEquals("! This image is already patched.", attempt { EsrJobs.warning(file, isAdding = true).toString() })
        assertEquals("The patch was removed from a.iso.", EsrJobs.change(file, isAdding = false, Operation()).message)
        val used = DiskFile(temporary.root.with("b.iso", Samples.resource("esr.iso.gz").also { it[130 * 2048] = 1 }))
        assertEquals(
            "The patch replaces data in the sectors 14, 15 and 128 to 139 of this image. It can be removed later, but this data stays lost. Keep a copy of the original.",
            EsrJobs.warning(used, isAdding = true),
        )
    }

    @Test
    fun `patches games for POPS like the desktop program`() {
        for ((key, value) in expected.filterKeys { it.startsWith("pops ") }) {
            val (_, _, options, places) = key.split(' ')
            assertEquals(key, value, convert("game", popsImage(places), "00:11:00", options, 0))
        }
    }

    @Test
    fun `inserts the gap that CDRWIN leaves out`() {
        for ((key, value) in expected.filterKeys { it.startsWith("popswin ") }) {
            val data = Samples.noise(78, 900 * 2352)
            val video = parseHex("000024AC0800E003000000000000023C0000428C0800E00300000000")!!
            video.copyInto(data, 1000)
            video.copyInto(data, 1_600_000)
            val start = Msf.format(key.substringAfter(' ').toInt())
            assertEquals(key, value, convert("win", data, start, "v", -2, "    PREGAP 00:02:00\r\n", "  TRACK 03 AUDIO\r\n    INDEX 01 00:10:00\r\n"))
        }
    }

    @Test
    fun `tells what is wrong with damaged VCD files`() {
        val places = expected.keys.single { it.startsWith("pops stack ") }.split(' ')[3]
        convert("game", popsImage(places), "00:11:00", "v", 0)
        val good = java.io.File(temporary.root, "game.VCD").readBytes()
        for ((key, value) in expected.filterKeys { it.startsWith("vcd ") }) {
            val damage = key.substringAfter(' ')
            val bytes = if (damage.startsWith("cut")) good.copyOf(damage.substringAfter(' ').toInt()) else good.copyOf()
            if (!damage.startsWith("cut")) damage.split(',').forEach { change -> change.split(':').let { bytes[it[0].toInt()] = it[1].toInt().toByte() } }
            val file = DiskFile(temporary.root.with("damaged.VCD", bytes))
            assertEquals(key, value, attempt { extract(file) })
        }
    }

    private fun popsImage(places: String): ByteArray {
        val image = Samples.noise(77, 900 * 2352)
        image.fill(0, 700 * 2352, image.size)
        for (place in places.split(',').filter { it.isNotEmpty() }) place.split(':').let { parseHex(it[1])!!.copyInto(image, it[0].toInt()) }
        return image
    }

    /** Converts an image to VCD and back. The result is a text with the files and the log. */
    private fun convert(name: String, data: ByteArray, start: String, options: String, gap: Int, pregap: String = "", more: String = ""): String {
        temporary.root.with("$name.bin", data)
        val cue = "FILE \"$name.bin\" BINARY\r\n  TRACK 01 MODE2/2352\r\n    INDEX 01 00:00:00\r\n  TRACK 02 AUDIO\r\n$pregap    INDEX 01 $start\r\n$more"
        val sheet = CueSheet.load(DiskFile(temporary.root.with("$name.cue", cue.toByteArray())), Neighbours(folder))
        val (operation, log) = Samples.logged()
        val vcd = PopsImage.create(sheet, folder, "$name.VCD", PopsOptions(gap, 'v' in options, 'c' in options), operation)
        return Samples.describe(listOf(vcd)) + "\n" + log.joinToString("\n") + "\n" + attempt { extract(vcd as DiskFile) }
    }

    private fun extract(vcd: DiskFile): String = PopsImage.extract(vcd, folder, "back.cue", Operation()).let { Samples.describe(it.bins) + "\n" + Samples.text(it.cue) }

    private fun name(value: Boolean) = if (value) "True" else "False"
}
