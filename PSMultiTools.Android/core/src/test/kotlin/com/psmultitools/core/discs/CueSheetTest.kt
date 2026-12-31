package com.psmultitools.core.discs

import com.psmultitools.core.discs.Samples.attempt
import com.psmultitools.core.discs.Samples.with
import com.psmultitools.core.io.DiskFile
import com.psmultitools.core.io.DiskFolder
import com.psmultitools.core.io.Operation
import com.psmultitools.core.io.putI32le
import com.psmultitools.core.io.toHex
import java.io.File
import org.junit.Assert.assertEquals
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder

/** Reads sheets of all kinds and compares them, and all files that are made of them, with the results of the desktop program. */
class CueSheetTest {
    @get:Rule
    val temporary = TemporaryFolder()

    private val expected = Samples.expected("cue.txt.gz")

    @Test
    fun `reads sheets like the desktop program`() = eachSheet { name, _, load ->
        assertEquals(name, expected["$name.sheet"], attempt { dump(load()) })
    }

    @Test
    fun `merges the files of a sheet`() = eachSheet { name, folder, load ->
        val wanted = expected["$name.merge"] ?: return@eachSheet
        val result = attempt { BinMerger.merge(load(), DiskFolder(File(folder, "merge")), "${name}_merged.cue", Operation()).let { Samples.describe(it.bins) + "\n" + Samples.text(it.cue) } }
        assertEquals(name, wanted, result)
    }

    @Test
    fun `splits a file into its tracks`() = eachSheet { name, folder, load ->
        val wanted = expected["$name.split"] ?: return@eachSheet
        val result = attempt { BinMerger.split(load(), DiskFolder(File(folder, "split")), "$name.cue", Operation()).let { Samples.describe(it.bins) + "\n" + Samples.text(it.cue) } }
        assertEquals(name, wanted, result)
    }

    @Test
    fun `writes tracks as ISO, WAV and CDR`() = eachSheet { name, folder, load ->
        for (data in DataTrackOutput.entries) for (audio in AudioTrackOutput.entries) {
            val wanted = expected["$name.export.$data.$audio"] ?: continue
            val (operation, log) = Samples.logged()
            val target = DiskFolder(File(folder, "$data$audio"))
            val result = attempt { TrackExporter.export(load(), target, name, data, audio, operation).let { Samples.describe(it) + "\n" + log.joinToString("\n") } }
            assertEquals("$name $data $audio", wanted, result)
            if (!result.startsWith("!")) assertEquals(TrackExporter.targets(load(), name, data, audio).sorted(), target.list().map { it.name }.sorted())
        }
    }

    @Test
    fun `creates TOC files`() = eachSheet { name, _, load ->
        val wanted = expected["$name.toc"] ?: return@eachSheet
        assertEquals(name, wanted, attempt { CueToc.create(load()).toHex() })
    }

    @Test
    fun `converts sheets to VCD files and back`() = eachSheet { name, folder, load ->
        for (gap in PopsGap.entries) {
            val wanted = expected["$name.vcd.${gap.seconds}"] ?: continue
            val (operation, log) = Samples.logged()
            val target = DiskFolder(File(folder, "vcd$gap"))
            val result = attempt {
                val vcd = PopsImage.create(load(), target, "$name.VCD", PopsOptions(gap.seconds), operation)
                Samples.describe(listOf(vcd)) + "\n" + log.joinToString("\n") + "\n" + attempt {
                    PopsImage.extract(vcd, target, "$name.cue", Operation()).let { Samples.describe(it.bins) + "\n" + Samples.text(it.cue) }
                }
            }
            assertEquals("$name $gap", wanted, result)
        }
    }

    /** A damaged sheet can have a NUL character in a name. No file is called like that, and the message must not have this character. */
    @Test
    fun `misses files whose names have NUL characters`() {
        for ((name, missing) in listOf("a\u0000b.bin" to "ab.bin", "discs/a\u0000b.bin" to "ab.bin", "di\u0000scs/x.bin" to "x.bin")) {
            val root = temporary.newFolder()
            val sheet = DiskFile(root.with("game.cue", "FILE \"$name\" BINARY\nTRACK 01 MODE2/2352\nINDEX 01 00:00:00\n".toByteArray()))
            fun load() = attempt { CueSheet.load(sheet, Neighbours(DiskFolder(root))).files.joinToString { it.name } }
            assertEquals("! Could not read game.cue: the file \"$missing\" is missing. It has to be in the folder of the CUE sheet.", load())
            // A file with the name of the sheet takes its place, as for every other wrong name.
            root.with("game.bin", ByteArray(2352 * 200))
            assertEquals("game.bin", load())
        }
    }

    @Test
    fun `formats and reads positions`() {
        assertEquals(expected["msf"], listOf(0, 1, 74, 75, 4499, 4500, 333000, 450000, 460000).joinToString(" ") { Msf.format(it) })
        val texts = listOf("00:00:00", "1:2:3", "99:59:74", "100:00:00", "00:60:75", "9999:0:0", "10000:0:0", "0:0", "a:b:c", "-1:0:0", " 1:0:0", "1:0:0:0", "", "0:0:99999999999")
        assertEquals(expected["msf.parse"], texts.joinToString(" ") { Msf.parse(it).toString() })
    }

    /** Creates the files of every sheet and calls the action with the name, the folder and a function that reads the sheet. */
    private fun eachSheet(action: (String, File, () -> CueSheet) -> Unit) {
        for (line in Samples.lines("cue/files.txt")) {
            val (name, files) = line.split('\t')
            val folder = temporary.newFolder(name)
            val cue = folder.with("$name.cue", Samples.resource("cue/$name.cue"))
            files.split('|').filter { it.isNotEmpty() }.forEachIndexed { i, file ->
                val parts = file.split('*', '#')
                folder.with(parts[0], when (parts[1]) {
                    "wave" -> wave(i + 1)
                    "odd" -> Samples.noise(i + 1, 20 * 2352 + 100)
                    else -> Samples.noise(i + 1, parts[1].toInt() * parts[2].toInt())
                })
            }
            action(name, folder) { CueSheet.load(DiskFile(cue), Neighbours(DiskFolder(folder))) }
        }
    }

    /** A WAV file with another block in front of the sound and one behind it. */
    private fun wave(seed: Int): ByteArray {
        val size = ByteArray(4).also { it.putI32le(0, 80 * 2352) }
        val head = "RIFF\u0000\u0000\u0000\u0000WAVEfmt \u0010\u0000\u0000\u0000".toByteArray() + ByteArray(16) + "LIST\u0003\u0000\u0000\u0000abc\u0000data".toByteArray()
        return head + size + Samples.noise(seed, 80 * 2352) + "tail".toByteArray()
    }

    private fun dump(sheet: CueSheet): String = buildString {
        fun texts(texts: Map<String, String>) = texts.toSortedMap().entries.joinToString(",") { "${it.key}=${it.value}" }
        append("${sheet.name} ${sheet.sectorCount} [${sheet.files.joinToString("|") { it.name }}] ${texts(sheet.texts)} data ${sheet.dataTrack?.number ?: ""}\n")
        for (it in sheet.tracks) {
            append("${it.number} ${it.mode} ${it.modeText} ${it.sectorSize} ${it.file.name} ${it.fileType} ")
            append("${it.pregap}/${it.postgap} ${it.startSector}+${it.sectorCount} @${it.offset} data ${it.dataOffset}")
            for (index in it.indexes) append(" (${index.number} ${index.file.name} ${index.sector} ${index.discSector})")
            append(" ${texts(it.texts)}\n")
        }
    }
}
