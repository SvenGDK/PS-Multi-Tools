package com.psmultitools.core.files

import com.psmultitools.core.ConsoleId
import com.psmultitools.core.formats.FileKind
import com.psmultitools.core.io.DiskFile
import com.psmultitools.core.io.DiskFolder
import com.psmultitools.core.io.Operation
import com.psmultitools.core.io.StorageEntry
import com.psmultitools.core.io.StorageFile
import com.psmultitools.core.io.UserException
import com.psmultitools.core.library.LibraryEntry
import com.psmultitools.core.library.LibraryScanner
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertThrows
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import java.io.ByteArrayOutputStream
import java.io.File
import java.io.IOException
import java.nio.ByteBuffer
import java.nio.ByteOrder
import java.util.Collections
import java.util.Random
import java.util.zip.DeflaterOutputStream

/** The finder and the library with the real readers for packages and discs. */
class BackupFormatsTest {
    @get:Rule
    val temporary = TemporaryFolder()

    private fun put(path: String, data: ByteArray): DiskFile = DiskFile(File(temporary.root, path).apply { parentFile!!.mkdirs() }.also { it.writeBytes(data) })

    private fun near(path: String): NearbyFiles = DiskFolder(File(temporary.root, path)).let { folder -> NearbyFiles(folder, folder.list().filterIsInstance<StorageFile>()) }

    private fun find(path: String = "", options: FindOptions = FindOptions()): List<FoundBackup> = BackupFinder().find(DiskFolder(File(temporary.root, path)), options, Operation())

    private fun scan(path: String = ""): List<LibraryEntry> {
        val found = Collections.synchronizedList(mutableListOf<LibraryEntry>())
        LibraryScanner().scan(DiskFolder(File(temporary.root, path)), ConsoleId.entries.toSet(), Operation(), found::add, {})
        return found.sortedBy { it.path }
    }

    private fun writeParts(folder: String, name: String) {
        val pack = SampleTree.packageOf("ps5")
        put("$folder/${name}_0.pkg", pack.copyOfRange(0, 0x50000))
        put("$folder/${name}_1.pkg", pack.copyOfRange(0x50000, 0xD0000))
        put("$folder/${name}_sc.pkg", pack.copyOfRange(0xD0000, 0xF0000))
    }

    /** The list app.json for the parts of [writeParts]. */
    private val list = """{"originalFileSize":983040,"numberOfSplitFiles":3,"pieces":[{"url":"app_0.pkg","fileOffset":0,"fileSize":327680},""" +
        """{"url":"app_1.pkg","fileOffset":327680,"fileSize":524288},{"url":"app_sc.pkg","fileOffset":851968,"fileSize":131072}]}"""

    @Test
    fun `reads the copy of a PS5 disc`() {
        val single = BackupFormats.readPackage(put("ps5.pkg", SampleTree.packageOf("ps5")), FileKind.Ps5Package, null)
        assertEquals("PPSA54321" to "Beispiel Spiel", single.id to single.title)
        // Only the folder with the parts, and a complete disc.
        writeParts("Copies/parts", "app")
        put("Copies/parts/app.json", list.toByteArray())
        writeParts("Copies/disc/app/PPSA54321", "app")
        put("Copies/disc/app/PPSA54321/app.json", list.toByteArray())
        put("Copies/disc/bd/param.json", "{}".toByteArray())
        val found = find("Copies")
        assertEquals(listOf("disc", "parts"), found.map { it.path })
        for (backup in found) {
            assertEquals(FileKind.Ps5DiscBackup, backup.kind)
            assertEquals(single, backup.info)
            assertTrue(backup.isFolder)
        }
        val entries = scan("Copies")
        assertEquals(listOf(single.title, single.title), entries.map { it.title })
        val icon = LibraryScanner().readIcon(entries[0])!!
        assertArrayEquals(BackupFormats.readIcon(DiskFile(File(temporary.root, "ps5.pkg")), FileKind.Ps5Package, null), icon)

        assertTrue(File(temporary.root, "Copies/parts/app_1.pkg").delete())
        assertTrue(find("Copies").single { it.name == "parts" }.problem!!.isNotEmpty())
        put("Copies/other/app.txt", byteArrayOf())
        val other = DiskFolder(File(temporary.root, "Copies/other"))
        assertEquals("There is no app.json with the parts of a package in this folder.", assertThrows(UserException::class.java) { BackupFormats.readPackage(other, FileKind.Ps5DiscBackup, null) }.message)
    }

    @Test
    fun `reads a package in parts`() {
        writeParts("PS5", "Game")
        val backup = find("PS5").single()
        assertEquals(listOf("Game_0.pkg", "Game_1.pkg", "Game_sc.pkg"), backup.files.map { it.name }.sorted())
        assertEquals("PPSA54321", backup.info?.id)
        assertEquals(0xF0000L, backup.size)
        assertEquals("Game", backup.stem)
        val entry = scan("PS5").single()
        assertEquals("3 files", entry.details().single { it.label == "Files" }.value)
        assertEquals("PKG", entry.format)
    }

    /** The first file of a package with only two has no number in its name. Without the same new name nobody would find the other one. */
    @Test
    fun `reads and renames a package with two files`() {
        val pack = SampleTree.packageOf("ps5")
        fun write(folder: String) {
            put("$folder/Tube.pkg", pack.copyOf(0xD0000))
            put("$folder/Tube_sc.pkg", pack.copyOfRange(0xD0000, 0xF0000))
        }
        write("PS5")
        val backup = find("PS5").single()
        assertEquals(listOf("Tube.pkg", "Tube_sc.pkg"), backup.files.map { it.name })
        assertEquals(listOf("Tube", "PPSA54321", 0xF0000L), listOf(backup.stem, backup.info?.id, backup.size))
        assertEquals("2 files", scan("PS5").single().details().single { it.label == "Files" }.value)
        val run = RenameRun(listOf(backup), null)
        run.prepare("{Id}")
        assertEquals(1, run.run(RenameHistory(DiskFolder(temporary.newFolder("app"))), "PS5", Operation()).renamed)
        assertEquals(setOf("PPSA54321.pkg", "PPSA54321_sc.pkg"), File(temporary.root, "PS5").list()!!.toSet())

        // A complete package has nothing to do with the last part next to it, and with numbered parts it is another package.
        write("other")
        put("other/Tube.pkg", pack)
        assertEquals(listOf("Tube.pkg", "Tube_sc.pkg"), find("other").map { it.path }.sorted())
        write("usual")
        put("usual/Tube_0.pkg", pack.copyOf(0xD0000))
        assertEquals(listOf("Tube.pkg", "Tube_sc.pkg"), find("usual").map { it.path }.sorted())
    }

    @Test
    fun `reads the files and tracks of a sheet`() {
        for (name in listOf("a.bin", "b.bin")) put("CD/$name", ByteArray(2352 * 200))
        val lines = listOf(
            "FILE a.bin BINARY", "TRACK 01 MODE1/2352", "INDEX 01 00:00:00", "TRACK 02 AUDIO", "INDEX 01 00:01:00",
            "FILE b.bin BINARY", "TRACK 03 AUDIO", "INDEX 01 00:00:00",
        )
        val sheet = put("CD/a.cue", lines.joinToString("\r\n").toByteArray())
        val content = BackupFormats.readSheet(sheet, near("CD"))
        assertEquals(listOf("a.bin" to 1, "b.bin" to 3), content.files.map { it.file.name to it.track })
        assertEquals(3, content.trackCount)
        assertTrue(content.hasData)
        val audio = put("CD/audio.cue", "FILE b.bin BINARY\r\nTRACK 01 AUDIO\r\nINDEX 01 00:00:00\r\n".toByteArray())
        assertFalse(BackupFormats.readSheet(audio, near("CD")).hasData)
        // Without the folder nobody can say where the tracks are.
        assertTrue(assertThrows(UserException::class.java) { BackupFormats.openDisc(sheet, null) }.message!!.isNotEmpty())
    }

    @Test
    fun `finds the files of discs and split images`() {
        SampleTree.extract("library/tree.zip", temporary.root)
        BackupFormats.openDisc(DiskFile(File(temporary.root, "PS3/split.iso.0")), near("PS3")).use { disc ->
            assertTrue(disc.hasFile("PS3_GAME/PARAM.SFO"))
            assertFalse(disc.hasFile("PS3_GAME/NOTHING"))
            assertEquals("icon of the disc", String(disc.readFile("PS3_GAME/ICON0.PNG", 100)!!))
            assertNull(disc.readFile("PS3_GAME/ICON0.PNG", 5))
            assertNull(disc.readFile("PS3_GAME", 100))
            assertEquals(0L, disc.missingBytes)
            assertNull(disc.titleId)
        }
        assertEquals(3L * 2048, BackupFormats.openDisc(DiskFile(File(temporary.root, "PS3/cut.iso")), null).use { it.missingBytes })
        assertEquals(FileKind.Ps3Iso, BackupFormats.kindOf(DiskFile(File(temporary.root, "PS3/split.iso.0")), near("PS3")))
        // The first part alone does not have the folders of the disc.
        assertEquals(FileKind.OtherIso, BackupFormats.kindOf(DiskFile(File(temporary.root, "PS3/split.iso.0")), null))
        assertEquals(FileKind.Unknown, BackupFormats.kindOf(DiskFile(File(temporary.root, "PS3/gone.iso.1")), near("PS3")))
        assertEquals(FileKind.Unknown, BackupFormats.kindOf(DiskFile(File(temporary.root, "PS3/gone.iso")), near("PS3")))
        BackupFormats.openDisc(DiskFile(File(temporary.root, "PS2/packed.cso")), null).use { assertEquals("SLES-50003" to true, it.titleId to it.isPs2) }
        assertEquals("SLES-99997", BackupFormats.findDiscId(DiskFile(File(temporary.root, "PS1/boot line.bin")), null, wholeFile = false, null))
    }

    @Test
    fun `reads discs in the old DAX format`() {
        SampleTree.extract("library/tree.zip", temporary.root)
        val disc = File(temporary.root, "PSP/umd.iso").readBytes()
        val blocks = disc.asList().chunked(0x2000).map { block -> ByteArrayOutputStream().also { out -> DeflaterOutputStream(out).use { it.write(block.toByteArray()) } }.toByteArray() }
        val head = ByteBuffer.allocate(0x20 + blocks.size * 6).order(ByteOrder.LITTLE_ENDIAN).put("DAX\u0000".toByteArray()).putInt(disc.size).position(0x20) as ByteBuffer
        var place = head.capacity()
        for (block in blocks) head.putInt(place).also { place += block.size }
        for (block in blocks) head.putShort(block.size.toShort())
        put("DAX/umd.dax", blocks.fold(head.array()) { all, block -> all + block })
        put("DAX/damaged.dax", "nothing".toByteArray())
        val found = find("DAX")
        assertEquals("ULES00123" to "GAME: One Two", found.single { it.name == "umd.dax" }.info?.let { it.id to it.title })
        assertTrue(found.single { it.name == "damaged.dax" }.problem!!.startsWith("damaged.dax is not a readable disc image."))
        val entry = scan("DAX").single()
        assertEquals(listOf("GAME: One Two", "DAX", "Games"), listOf(entry.title, entry.format, entry.group))
        assertEquals("icon of the UMD", String(LibraryScanner().readIcon(entry)!!))
    }

    @Test
    fun `damaged files never end in a wrong kind of error`() {
        SampleTree.extract("library/tree.zip", temporary.root)
        val samples = listOf("ps3", "ps4", "ps5", "psp", "vita", "debug").associate { "$it.pkg" to SampleTree.packageOf(it) } +
            listOf("PSP/GAME/My Tool/EBOOT.PBP", "PSP/umd.iso", "PSP/umd.cso", "Vita/tool.vpk", "PS3/install.iso").associate { it.substringAfterLast('/') to File(temporary.root, it).readBytes() }
        val random = Random(17)
        val results = mutableListOf<Boolean>()
        for ((name, data) in samples) {
            val kind = BackupFormats.kindOf(put("Damaged/$name", data), null).let { if (name.endsWith(".vpk")) FileKind.Archive else it }
            // Most numbers stand at the start of the files.
            val head = minOf(data.size, 0x3000)
            repeat(60) { round ->
                val changed = when {
                    round < 6 -> data.copyOf(round * 41 + 3)
                    round < 12 -> data.copyOf(data.size / 13 * (round - 5))
                    else -> data.copyOf().also { copy -> repeat(1 + round % 5) { copy[random.nextInt(if (round % 3 == 0) copy.size else head)] = random.nextInt().toByte() } }
                }
                val file = put("Damaged/$name", changed)
                BackupFormats.kindOf(file, near("Damaged"))
                results += isReadable(name, round) { BackupFormats.readPackage(file, kind, near("Damaged")) }
                results += isReadable(name, round) { BackupFormats.readIcon(file, kind, null) }
                results += isReadable(name, round) { BackupFormats.openDisc(file, null).use { disc -> disc.missingBytes to BackupInfo.ofDisc(disc) { _, _ -> null } } }
            }
            File(temporary.root, "Damaged/$name").writeBytes(data.copyOf(data.size / 2))
        }
        // Some changes hit places that nobody reads.
        assertTrue(results.count { it } > 100 && results.count { !it } > 100)
        assertTrue(find("Damaged").isNotEmpty() && scan("Damaged").size < samples.size)
    }

    /** True when the file can still be read. Damaged files only have two kinds of errors. */
    private fun isReadable(name: String, round: Int, read: () -> Any?): Boolean = try {
        read().let { true }
    } catch (_: UserException) {
        false
    } catch (_: IOException) {
        false
    } catch (error: Throwable) {
        throw AssertionError("$name in round $round", error)
    }

    @Test
    fun `gives folders of games to nobody else`() {
        val folder: StorageEntry = DiskFolder(File(temporary.root, "empty").apply { mkdirs() })
        assertThrows(UserException::class.java) { BackupFormats.readPackage(folder, FileKind.OtherFolder, null) }
        assertNull(BackupFormats.readIcon(folder, FileKind.OtherFolder, null))
        assertEquals(FileKind.OtherFolder, BackupFormats.kindOf(folder, null))
        assertEquals(emptyList<FoundBackup>(), find("empty"))
    }
}
