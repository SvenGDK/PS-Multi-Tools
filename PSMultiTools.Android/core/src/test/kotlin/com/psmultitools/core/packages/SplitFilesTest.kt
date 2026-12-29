package com.psmultitools.core.packages

import com.psmultitools.core.io.DiskFile
import com.psmultitools.core.io.DiskFolder
import com.psmultitools.core.io.MemorySource
import com.psmultitools.core.io.Operation
import com.psmultitools.core.io.RandomSource
import com.psmultitools.core.io.StorageFile
import com.psmultitools.core.io.UserException
import com.psmultitools.core.io.describe
import com.psmultitools.core.io.readAll
import com.psmultitools.core.io.readAt
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertThrows
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import java.io.File
import java.util.concurrent.CancellationException

/** What the comparison with the desktop version in [PackagePartsTest] does not show. */
class SplitFilesTest {
    @get:Rule
    val temporary = TemporaryFolder()

    private fun problem(block: () -> Unit): String = describe(assertThrows(UserException::class.java) { block() })

    private fun files(vararg names: String): List<StorageFile> = SplitSamples.packages().filterKeys { it in names }.map { (name, data) -> MemoryFile(name, data) }

    private fun save(folder: File, files: Map<String, ByteArray>): DiskFolder {
        for ((path, data) in files) File(folder, path).apply { parentFile.mkdirs() }.writeBytes(data)
        return DiskFolder(folder)
    }

    @Test
    fun `puts the parts of a list into the right order`() {
        val data = TestData.read("ps5.pkg").copyOf(0xF0000)
        val mixed = files("x_0.pkg", "x_1.pkg", "x_sc.pkg", "y_0.pkg").let { listOf(it[2], it[3], MemoryFile("notes.txt", ByteArray(0)), it[1], it[0]) }
        val sets = PackageMerger.find(mixed)
        assertEquals(listOf("x", "y"), sets.sets.map { it.name })
        assertEquals(listOf("x_0.pkg", "x_1.pkg", "x_sc.pkg"), sets.sets[0].parts.map { it.name })
        assertEquals("Only one part was found, so there is nothing to merge.", sets.sets[1].problem)
        assertEquals(emptyList<String>(), sets.skipped)

        val set = PackageMerger.findWith(mixed[3], mixed)!!
        assertNull(set.problem)
        assertEquals("x-merged.pkg", set.outputName)
        assertEquals(0xF0000, set.size)
        set.open().use { source ->
            assertEquals(0xF0000, source.size)
            assertArrayEquals(data, source.readAll())
            // Reads across the borders of the parts.
            for (border in listOf(0x50000, 0xD0000)) assertArrayEquals(data.copyOfRange(border - 100, border + 100), source.readAt(border - 100L, 200))
        }
        assertNull(PackageMerger.findWith(MemoryFile("game.pkg", ByteArray(0)), mixed))
        assertNull(PackageMerger.findWith(mixed[1], mixed))
        assertEquals(listOf("y"), PackageMerger.find(mixed, onlyName = "Y").sets.map { it.name })
    }

    @Test
    fun `says what is missing`() {
        fun problemOf(vararg names: String) = PackageMerger.find(files(*names)).sets.single().problem
        assertEquals("The first part x_0.pkg is missing.", problemOf("x_1.pkg", "x_sc.pkg"))
        assertEquals("The last part (_sc.pkg) does not match the others, or a part is missing or incomplete.", problemOf("x_0.pkg", "x_sc.pkg"))
        assertEquals("The last part (_sc.pkg) does not match the others, or a part is missing or incomplete.", problemOf("x_0.pkg", "x_1.pkg"))
        val set = PackageMerger.find(files("x_0.pkg", "x_1.pkg")).sets.single()
        assertTrue(problem { set.open() }.startsWith("x: The last part"))
        assertTrue(problem { PackageMerger.merge(set, CountingFolder(), Operation()) }.startsWith("x: The last part"))
    }

    @Test
    fun `a damaged first part does not hide the other packages`() {
        // The desktop version stops with an error for all packages here.
        val wrong = SplitSamples.packages().also { SplitSamples.change(it, "change x_0.pkg 58=0000000000000080") }
        val sets = PackageMerger.find(wrong.map { (name, data) -> MemoryFile(name, data) }).sets
        assertEquals(listOf("x", "y"), sets.map { it.name })
        assertEquals("The last part (_sc.pkg) does not match the others, or a part is missing or incomplete.", sets[0].problem)
        // The size of the content is so large that the end cannot be a number any more.
        val large = SplitSamples.packages().also { SplitSamples.change(it, "change x_sc.pkg 20=7FFFFFFFFFFFFFFF") }
        assertEquals("The last part (_sc.pkg) does not match the others, or a part is missing or incomplete.", PackageMerger.find(large.map { (name, data) -> MemoryFile(name, data) }, "x").sets[0].problem)
    }

    @Test
    fun `merges into another folder and stops when the user cancels`() {
        val folder = save(temporary.newFolder("parts"), SplitSamples.packages().filterKeys { it.startsWith("x") })
        val target = DiskFolder(temporary.newFolder("target"))
        val set = PackageMerger.find(folder).sets.single()
        val operation = Operation()
        operation.cancel()
        assertThrows(CancellationException::class.java) { PackageMerger.merge(set, target, operation) }
        assertEquals(0, target.list().size)
        val merged = PackageMerger.merge(set, target, Operation()) as DiskFile
        assertArrayEquals(TestData.read("ps5.pkg").copyOf(0xF0000), merged.file.readBytes())
        // A merged package is neither a part nor another package of the folder.
        PackageMerger.merge(set, folder, Operation())
        assertEquals(1, PackageMerger.find(folder).sets.size)
        assertEquals(0, PackageMerger.find(folder).skipped.size)
    }

    @Test
    fun `finds the lists of disc backups in folders`() {
        val list = TestData.read("app.json")
        val folder = save(
            temporary.root,
            mapOf(
                "app/PPSA54321/APP.JSON" to list, "app.json" to list, "a/b/c/app.json" to list, "a/b/c/d/app.json" to list,
                "other/app.json" to "{\"name\": 1}".toByteArray(), "text/app.json" to ByteArray(9),
            ),
        )
        val found = Ps5DiscBackup.find(folder, Operation())
        assertEquals(listOf("a/b/c/app.json", "app.json", "app/PPSA54321/APP.JSON"), found.map { it.path })
        assertEquals("PPSA54321", found[2].folder.name)
        assertEquals("app_0.pkg is missing.", problem { Ps5DiscBackup.open(found[0]) })
        val operation = Operation()
        operation.cancel()
        assertThrows(CancellationException::class.java) { Ps5DiscBackup.find(folder, operation) }
    }

    @Test
    fun `never overwrites a part of a disc backup`() {
        val folder = save(temporary.root, SplitSamples.disc())
        val backup = Ps5DiscBackup.open(folder.find("app.json") as StorageFile, folder)
        assertEquals("The new package cannot have the name of a part. Choose another name.", problem { backup.join(folder, "app_1.pkg", Operation()) })
        assertArrayEquals(SplitSamples.disc().getValue("app_1.pkg"), File(folder.file, "app_1.pkg").readBytes())
        backup.join(DiskFolder(temporary.newFolder("target")), "app_1.pkg", Operation())
        assertArrayEquals(TestData.read("ps5.pkg").copyOf(0xF0000), File(temporary.root, "target/app_1.pkg").readBytes())
    }

    @Test
    fun `stops the work with a disc backup`() {
        val folder = save(temporary.root, SplitSamples.disc())
        val backup = Ps5DiscBackup.open(folder.find("app.json") as StorageFile, folder)
        val operation = Operation()
        operation.cancel()
        assertThrows(CancellationException::class.java) { backup.check(operation) }
        assertThrows(CancellationException::class.java) { backup.join(folder, "new.pkg", operation) }
        assertFalse(File(folder.file, "new.pkg").exists())
        assertEquals(5, folder.list().size)

        // A damaged part ends the copy, too.
        File(folder.file, "app_1.pkg").let { file -> file.writeBytes(file.readBytes().also { it[0x12345] = 7 }) }
        assertEquals("app_1.pkg is damaged at 0x10000. Copy it from the disc again.", problem { Ps5DiscBackup.open(folder.find("app.json") as StorageFile, folder).join(folder, "new.pkg", Operation()) })
        assertEquals(5, folder.list().size)
    }

    @Test
    fun `reads a disc backup as a package`() {
        val opened = mutableListOf<CountingSource>()
        val files = SplitSamples.disc().map { (name, data) ->
            object : StorageFile by MemoryFile(name, data) {
                override fun open(): RandomSource = CountingSource(MemorySource(data)).also { opened += it }
            }
        }
        val folder = object : CountingFolder() {
            override fun list() = files
        }
        val backup = Ps5DiscBackup.open(files[0], folder)
        assertEquals("UP0002-PPSA54321_00-SAMPLEGAME000005", backup.readContentId())
        backup.openPackage().use { assertEquals("Beispiel Spiel", PackageSummary.read(it, "app.pkg").title) }
        assertTrue(opened.all { it.isClosed })
    }
}
