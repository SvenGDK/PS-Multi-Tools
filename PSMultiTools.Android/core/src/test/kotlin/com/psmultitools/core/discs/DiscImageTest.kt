package com.psmultitools.core.discs

import com.psmultitools.core.discs.Samples.attempt
import com.psmultitools.core.discs.Samples.with
import com.psmultitools.core.io.DiskFile
import com.psmultitools.core.io.DiskFolder
import com.psmultitools.core.io.MemorySource
import com.psmultitools.core.io.Operation
import com.psmultitools.core.io.readAll
import java.io.File
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder

/** Reads images with ISO 9660 and UDF in all containers and compares the files with the results of the desktop program. */
class DiscImageTest {
    @get:Rule
    val temporary = TemporaryFolder()

    private val expected = Samples.expected("images.txt")

    @Test
    fun `lists the files of ISO 9660 images`() {
        for (name in listOf("ps1", "many", "extents")) {
            assertEquals(name, expected[name], dump(DiscImage.open(MemorySource(Samples.resource("$name.iso.gz")))))
        }
    }

    @Test
    fun `lists the files of UDF images`() {
        for (name in listOf("udf", "udf2", "udf250")) {
            val image = MemorySource(Samples.resource("$name.iso.gz"))
            // The list of parts of this file continues in another block. The library of the desktop program does not read that correctly.
            assertArrayEquals(name, Samples.numbers(2000, 5000), DiscImage.open(image).readFile("more.bin"))
            assertEquals(name, expected.getValue(name).without("more.bin"), dump(DiscImage.open(image)).without("more.bin"))
        }
    }

    @Test
    fun `chooses between two file systems`() {
        val folder = temporary.newFolder()
        for (name in listOf("both", "bridge", "ps1")) {
            val file = DiskFile(folder.with("$name.iso", Samples.resource("$name.iso.gz")))
            assertEquals(name, expected[name], dump(DiscImage.open(file)))
            expected["$name.udf"]?.let { assertEquals(name, it, dump(DiscImage.open(file, preferUdf = true))) }
        }
    }

    @Test
    fun `opens all kinds of images`() {
        val folder = temporary.newFolder()
        val near = Neighbours(DiskFolder(folder))
        val iso = Samples.resource("ps1.iso.gz")
        val raw = Samples.raw(iso, 2)
        val files = mapOf(
            "mode2.bin" to raw,
            "mode1.img" to Samples.raw(iso, 1),
            "sub.img" to Samples.raw(iso, 2, 2448),
            "sub1.img" to Samples.raw(iso, 1, 2448),
            "early.bin" to Samples.raw(ByteArray(150 * 2048) + iso, 2, firstSector = 0),
            "part.bin" to ByteArray(iso.size / 2048 * 2336) { raw[it / 2336 * 2352 + 16 + it % 2336] },
            "short.bin" to raw.copyOf(raw.size - 3000),
            "cut.bin" to raw.copyOf(20 * 2352),
            "cut.iso" to iso.copyOf(20 * 2048),
            "noise.iso" to Samples.noise(4, 100000),
            "tiny.iso" to Samples.noise(4, 10),
            "none.iso" to ByteArray(0),
        )
        for ((name, data) in files) {
            val file = DiskFile(folder.with(name, data))
            assertEquals(name, expected["container.$name"], attempt { short(dump(DiscImage.open(file))) })
            assertEquals(name, expected["container.$name.id"], DiscIds.find(file).toString())
        }
        for ((name, track) in mapOf("mode2.cue" to "MODE1/2352", "sound.cue" to "AUDIO", "gone.cue" to "MODE1/2352")) {
            val bin = if (name == "gone.cue") "nothing.bin" else "mode2.bin"
            val cue = DiskFile(folder.with(name, "FILE \"$bin\" BINARY\r\n  TRACK 01 $track\r\n    INDEX 01 00:00:00\r\n".toByteArray()))
            assertEquals(name, expected["container.$name"], attempt { short(dump(DiscImage.open(cue, near))) })
        }

        val target = DiskFolder(folder)
        val source = DiskFile(folder.with("ps1.iso", iso))
        val vcd = PopsImage.create(CueSheet.fromImage(DiskFile(File(folder, "mode2.bin"))), target, "game.VCD", PopsOptions(), Operation())
        assertEquals(expected["container.game.VCD"], short(dump(DiscImage.open(vcd))))
        assertEquals(expected["container.game.VCD.sha1"], Samples.sha1(vcd.open()))
        for ((name, format) in mapOf("ps1.cso" to CompressedIsoFormat.Cso, "ps1.zso" to CompressedIsoFormat.Zso, "ps1v2.cso" to CompressedIsoFormat.Cso2)) {
            assertEquals(name, expected["container.$name"], short(dump(DiscImage.open(CompressedIso.compress(source, target, name, Operation(), format)))))
        }
    }

    @Test
    fun `finds and reads files by path`() = DiscImage.open(MemorySource(Samples.resource("ps1.iso.gz"))).use { disc ->
        assertEquals("DATA/SUB/DEEP.TXT", disc.find("\\data\\sub/deep.txt;1")?.path)
        assertEquals("deep", disc.readFile("DATA/SUB/DEEP.TXT")?.let { String(it) })
        assertEquals("de", disc.readFile("DATA/SUB/DEEP.TXT", maxSize = 2)?.let { String(it) })
        assertEquals("deep", disc.openFile("data/sub/deep.txt")?.use { String(it.readAll()) })
        assertTrue(disc.fileExists("SYSTEM.CNF") && disc.folderExists("DATA/SUB") && disc.folderExists("") && !disc.fileExists("DATA"))
        assertFalse(disc.folderExists("SYSTEM.CNF") || disc.fileExists("NOTHING/HERE.BIN") || disc.folderExists("NOTHING"))
        assertNull(disc.readFile("DATA"))
        assertEquals(listOf("DATA/EMPTY.BIN", "DATA/MOVIE.STR", "DATA/SUB"), disc.files("/DATA/").map { it.path }.toList())
    }

    @Test
    fun `reads Joliet names when they are wanted`() {
        val files = Iso9660Files.read(MemorySource(Samples.resource("ps1.iso.gz")), preferJoliet = true)!!
        assertEquals(listOf("A long file name.text", "DATA", "SLES_012.34", "SYSTEM.CNF"), files.list("")?.map { it.path })
        assertEquals(40L, files.sectorCount)
    }

    private fun String.without(file: String) = lines().filterNot { it.startsWith("$file|") }

    private fun dump(disc: DiscImage): String = disc.use {
        buildString {
            append("${disc.format} ${disc.volumeLabel} ${disc.data.size}\n")
            for (entry in disc.files(recursive = true)) {
                append("${entry.path}|${if (entry.isFolder) "folder" else "file"}|${entry.size}|${entry.firstSector}|")
                if (!entry.isFolder) append(attempt { Samples.sha1(disc.openFile(entry)).take(12) })
                append('\n')
            }
        }
    }

    /** The first line and a checksum for the others. */
    private fun short(dump: String): String = dump.indexOf('\n').let { dump.substring(0, it) + " " + Samples.sha1(dump.substring(it).toByteArray()) }
}
