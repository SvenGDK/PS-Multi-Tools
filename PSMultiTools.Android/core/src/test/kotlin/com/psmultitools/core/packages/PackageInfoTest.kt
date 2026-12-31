package com.psmultitools.core.packages

import com.psmultitools.core.ConsoleId
import com.psmultitools.core.formats.FileKind
import com.psmultitools.core.imaging.Pictures
import com.psmultitools.core.io.DiskFile
import com.psmultitools.core.io.DiskFolder
import com.psmultitools.core.io.MemorySource
import com.psmultitools.core.io.Operation
import com.psmultitools.core.io.UserException
import com.psmultitools.core.io.describe
import com.psmultitools.core.io.walk
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertThrows
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import java.io.File
import java.util.concurrent.CancellationException

/** What the comparison with the desktop version in [PackageScenariosTest] and [PackageFoldersTest] does not show. */
class PackageInfoTest {
    @get:Rule
    val temporary = TemporaryFolder()

    private val samples = listOf("ps3.pkg", "debug.pkg", "psp.pkg", "vita.pkg", "ps4.pkg", "ps5.pkg", "EBOOT.PBP")

    private fun open(name: String, changes: String = "") = PackageInfo.open(MemorySource(TestData.change(TestData.read(name), changes)), name)

    private fun problem(block: () -> Unit): String = describe(assertThrows(UserException::class.java) { block() })

    @Test
    fun `saves the files of packages`() {
        for (name in samples - "vita.pkg") open(name).use { info ->
            assertTrue(info.canSaveFiles)
            val target = DiskFolder(temporary.newFolder(name))
            val operation = Operation()
            info.saveFiles(info.files, target, operation)
            assertEquals(1.0, operation.progress.value.fraction!!, 0.0)
            val saved = target.walk().filter { it.second is DiskFile }.associate { (path, file) -> path to (file as DiskFile).file }
            for (file in info.files.filter { !it.isFolder }) {
                assertEquals("$name ${file.name}", file.size, saved.getValue(file.name).length())
                info.readFile(file.name)?.let { assertArrayEquals("$name ${file.name}", it, saved.getValue(file.name).readBytes()) }
            }
            operation.cancel()
            assertThrows(CancellationException::class.java) { info.saveFiles(info.files, target, operation) }
        }
    }

    @Test
    fun `reads files from several threads`() {
        for (name in samples - "vita.pkg") open(name).use { info ->
            val names = info.files.filter { !it.isFolder && it.size in 1..(1 shl 20) }.map { it.name }
            val expected = names.associateWith { Dump.hash(info.readFile(it)) }
            (0 until 200).toList().parallelStream().forEach { i -> names[i % names.size].let { assertEquals("$name $it", expected[it], Dump.hash(info.readFile(it))) } }
        }
    }

    @Test
    fun `asks a web server only a few times`() {
        // The largest number of requests for the details and for the icon.
        for ((name, details, icon) in listOf(Triple("ps3.pkg", 1, 1), Triple("psp.pkg", 1, 1), Triple("vita.pkg", 1, 1), Triple("EBOOT.PBP", 1, 1), Triple("ps4.pkg", 1, 1), Triple("ps5.pkg", 3, 3))) {
            val source = CountingSource(MemorySource(TestData.read(name)))
            PackageInfo.open(source, name).use { info ->
                assertTrue("$name: ${source.reads} for the details", source.reads <= details)
                info.readIcon()
                assertTrue("$name: ${source.reads} with the icon", source.reads <= icon)
                assertFalse(source.isClosed)
            }
            assertTrue(name, source.isClosed)
        }
    }

    @Test
    fun `finds the end of a split package`() {
        val parts = SplitSamples.packages()
        val folder = DiskFolder(temporary.root)
        for (part in listOf("x_0.pkg", "x_1.pkg", "x_sc.pkg")) File(folder.file, part).writeBytes(parts.getValue(part))
        val first = DiskFile(File(folder.file, "x_0.pkg"))
        PackageInfo.open(first, FileKind.Ps5Package, folder).use { info ->
            assertEquals("Beispiel Spiel", info.title)
            assertEquals("x_0.pkg", info.name)
            assertEquals(0x50000, info.size)
            assertEquals("x_sc.pkg", info.details.single { it.label == "Details from" }.value)
            assertNotNull(info.readIcon())
        }
        assertEquals("x_0.pkg is incomplete. Its details are in x_sc.pkg. Open that file.", problem { PackageInfo.open(first, FileKind.Ps5Package) })
        assertEquals("x_1.pkg is a middle part of a split package. Open x_sc.pkg.", problem { PackageInfo.open(DiskFile(File(folder.file, "x_1.pkg")), FileKind.Unknown, folder) })
        assertTrue(File(folder.file, "x_sc.pkg").delete())
        assertEquals("x_0.pkg is incomplete. Its details are in x_sc.pkg, which is not in the same folder.", problem { PackageInfo.open(first, FileKind.Ps5Package, folder) })

        // A package with only two files has no number in the name of the first one.
        val single = DiskFile(File(folder.file, "Tube.pkg").also { it.writeBytes(parts.getValue("x_0.pkg") + parts.getValue("x_1.pkg")) })
        for (place in listOf(folder, null)) assertEquals("Tube.pkg is incomplete. Its details are in the missing end of the file.", problem { PackageInfo.open(single, FileKind.Ps5Package, place) })
        File(folder.file, "Tube_sc.pkg").writeBytes(parts.getValue("x_sc.pkg"))
        PackageInfo.open(single, FileKind.Ps5Package, folder).use { info -> assertEquals("PPSA54321" to "Tube_sc.pkg", info.titleId to info.details.single { it.label == "Details from" }.value) }

        // The same with addresses of a web server. All sources are closed at the end.
        val sources = listOf("x_0.pkg", "x_sc.pkg").associateWith { CountingSource(MemorySource(parts.getValue(it))) }
        PackageInfo.open(sources.getValue("x_0.pkg"), "x_0.pkg") { sources[it] }.use { assertEquals("PPSA54321", it.titleId) }
        assertTrue(sources.values.all { it.isClosed })
    }

    @Test
    fun `closes the source when a file cannot be opened`() {
        val damaged = listOf(
            "x.pkg" to ByteArray(500), "x.zip" to ByteArray(500), "ps4.pkg" to TestData.read("ps4.pkg").copyOf(0x100),
            "ps5.pkg" to TestData.read("ps5.pkg").copyOf(0x9000), "x.pbp" to "\u0000PBP".toByteArray(),
        )
        for ((name, data) in damaged) {
            val source = CountingSource(MemorySource(data))
            assertThrows(UserException::class.java) { PackageInfo.open(source, name) }
            assertTrue(name, source.isClosed)
        }
        assertEquals("x.zip is not a package. Open a PKG or PBP file, a PARAM.SFO or the folder of a game.", problem { PackageInfo.open(MemorySource(ByteArray(500)), "x.zip") })
        assertEquals("x.iso is not a package. Open a PKG or PBP file, a PARAM.SFO or the folder of a game.", problem { PackageInfo.open(MemoryFile("x.iso", ByteArray(9)), FileKind.Ps3Iso) })
    }

    @Test
    fun `reads what there is of an incomplete package`() {
        open("ps3.pkg", "cut:C00").use { info ->
            assertEquals("The file is incomplete: 4.55 KB is missing at the end. Download or copy it again.", info.warning)
            assertNotNull(info.sfo)
            assertNotNull(info.readIcon())
            assertNotNull(info.readFile("SND0.AT3"))
            assertNull(info.readFile("USRDIR/EBOOT.BIN"))
            assertEquals(0, info.readTrophies().size)
            assertNull(info.verify(Operation()))
        }
        open("ps4.pkg", "cut:3000").use { info ->
            assertEquals("The file is incomplete: 6.30 MB is missing at the end. Download or copy it again.", info.warning)
            assertEquals("CUSA12345", info.title)
            assertTrue(info.files.isNotEmpty() && info.files.all { info.readFile(it.name) == null })
        }
        open("ps5.pkg", "cut:D4000").use { info ->
            assertEquals("Beispiel Spiel", info.title)
            assertNotNull(info.json)
            assertNull(info.readIcon())
        }
    }

    @Test
    fun `lists the pictures and reads the first one that works`() {
        open("ps5.pkg").use { info ->
            assertEquals(ConsoleId.PS5, info.console)
            assertTrue(info.pictures().any { it.name == "icon0.png" })
            // Both exist, so only one of them is listed.
            for (picture in info.pictures()) if (picture.name.endsWith(".dds")) assertNull(info.find(picture.name.dropLast(4) + ".png"))
            for (picture in info.pictures()) info.readPicture(picture.name)?.let { assertTrue(picture.name, Pictures.sizeOf(it).width > 0) }
            assertArrayEquals(info.readFile("icon0.png"), info.readPicture("missing.png", "param.json", "icon0.png"))
            assertNull(info.readPicture("missing.png"))
        }
    }

    @Test
    fun `gives only small files as bytes`() {
        open("ps3.pkg").use { info ->
            assertEquals(4001, info.readFile("usrdir/eboot.bin")!!.size)
            assertNull(info.readFile("USRDIR/EBOOT.BIN", 4000))
            assertNull(info.readFile("USRDIR"))
            assertNull(info.readFile("missing"))
            assertEquals("The file missing is missing.", problem { info.openFile(PackageFile("missing", 1)) })
        }
    }
}
