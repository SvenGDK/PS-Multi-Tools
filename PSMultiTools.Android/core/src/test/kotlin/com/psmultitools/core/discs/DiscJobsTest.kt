package com.psmultitools.core.discs

import com.psmultitools.core.discs.Samples.attempt
import com.psmultitools.core.discs.Samples.with
import com.psmultitools.core.io.ByteSize
import com.psmultitools.core.io.DiskFile
import com.psmultitools.core.io.DiskFolder
import com.psmultitools.core.io.Operation
import com.psmultitools.core.io.StorageFile
import java.io.File
import java.util.concurrent.CancellationException
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertThrows
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder

/** The tasks of the pages for disc images: names, questions, results in words and errors. */
class DiscJobsTest {
    @get:Rule
    val temporary = TemporaryFolder()

    private val source by lazy { temporary.newFolder("source") }
    private val target by lazy { DiskFolder(temporary.newFolder("target")) }

    /** A game with one data track and two sound tracks in their own files. */
    private fun game(name: String = "Game"): DiskFile {
        source.with("$name (Track 1).bin", Samples.raw(Samples.mixed(1, 300 * 2048), 2))
        source.with("$name (Track 2).bin", Samples.noise(2, 200 * 2352))
        source.with("$name (Track 3).bin", Samples.noise(3, 90 * 2352))
        val text = "FILE \"$name (Track 1).bin\" BINARY\n  TRACK 01 MODE2/2352\n    INDEX 01 00:00:00\n" +
            "FILE \"$name (Track 2).bin\" BINARY\n  TRACK 02 AUDIO\n    INDEX 00 00:00:00\n    INDEX 01 00:02:00\n" +
            "FILE \"$name (Track 3).bin\" BINARY\n  TRACK 03 AUDIO\n    INDEX 01 00:00:00\n"
        return DiskFile(source.with("$name.cue", text.toByteArray()))
    }

    private fun job(file: StorageFile) = DiscConvertJob(file, Neighbours(DiskFolder(source)), target)

    private fun names(folder: File = target.file) = folder.walkTopDown().filter { it.isFile }.map { it.relativeTo(folder).invariantSeparatorsPath }.sorted().toList()

    // --- Disc images ---

    @Test
    fun `writes tracks into files and keeps existing ones when wanted`() {
        val converter = DiscConverter(DiscConvertTask.Export)
        val jobs = listOf(job(game()))
        assertNull(converter.existing(jobs, Operation()))
        val result = converter.run(jobs, Operation())
        assertEquals("The tracks were written.", result.message)
        assertEquals(listOf("Game01.iso", "Game02.wav", "Game03.wav"), result.files.map { it.name })
        assertEquals("3 files with these names already exist, for example Game01.iso.", converter.existing(jobs, Operation())?.question)
        File(target.file, "Game01.iso").delete()
        File(target.file, "Game03.wav").delete()
        assertEquals("Game02.wav is already in ${target.location}.", converter.existing(jobs, Operation())?.question)

        converter.run(jobs, Operation(), keepBoth = true)
        assertEquals(listOf("Game (2)01.iso", "Game (2)02.wav", "Game (2)03.wav", "Game02.wav"), names())
        converter.run(jobs, Operation())
        assertEquals(6, names().size)
        val onlySound = DiscConverter(DiscConvertTask.Export, DataTrackOutput.None, AudioTrackOutput.Cdr).run(jobs, Operation())
        assertEquals(listOf("Game02.cdr", "Game03.cdr"), onlySound.files.map { it.name })
        assertEquals("! Choose at least one kind of tracks.", attempt { DiscConverter(DiscConvertTask.Export, DataTrackOutput.None, AudioTrackOutput.None).run(jobs, Operation()).message })
    }

    @Test
    fun `merges tracks and splits them again`() {
        val (operation, log) = Samples.logged()
        val merged = DiscConverter(DiscConvertTask.Merge).run(listOf(job(game())), operation)
        assertEquals("The tracks are in one BIN file now.", merged.message)
        assertEquals("3 files merged into Game_merged.bin", log.single())
        assertEquals(listOf("Game_merged.bin", "Game_merged.cue"), names())

        // Moved to another folder, the file gets its old name back.
        val single = temporary.newFolder("single")
        File(target.file, "Game_merged.bin").renameTo(File(single, "Game_merged.bin"))
        File(target.file, "Game_merged.cue").renameTo(File(single, "Game.cue"))
        val sheet = DiskFile(File(single, "Game.cue"))
        val job = DiscConvertJob(sheet, Neighbours(DiskFolder(single)), target)
        log.clear()
        val split = DiscConverter(DiscConvertTask.Split).run(listOf(job), operation)
        assertEquals("Every track has its own BIN file now.", split.message)
        assertEquals(listOf("Game (Track 1).bin", "Game (Track 2).bin", "Game (Track 3).bin"), log)
        assertEquals("Game.cue", split.files[0].name)
        for (name in log) assertEquals(name, Samples.sha1(File(source, name).readBytes()), Samples.sha1(File(target.file, "Game_tracks/$name").readBytes()))
        assertEquals("4 files with these names already exist, for example Game.cue.", DiscConverter(DiscConvertTask.Split).existing(listOf(job), Operation())?.question)
        File(target.file, "Game_tracks").listFiles()!!.filter { it.name != "Game.cue" }.forEach { it.delete() }
        assertEquals("Game.cue is already in ${target.location}/Game_tracks.", DiscConverter(DiscConvertTask.Split).existing(listOf(job), Operation())?.question)
        DiscConverter(DiscConvertTask.Split).run(listOf(job), Operation(), keepBoth = true)
        assertTrue("Game (2)_tracks/Game (2) (Track 3).bin" in names())

        assertEquals("! Game.cue already has all tracks in one BIN file.", attempt { DiscConverter(DiscConvertTask.Merge).run(listOf(job), Operation()).message })
        source.with("One.bin", Samples.raw(ByteArray(20 * 2048), 1))
        assertEquals("! One.bin has only one track.", attempt { DiscConverter(DiscConvertTask.Split).run(listOf(job(DiskFile(File(source, "One.bin")))), Operation()).message })
    }

    @Test
    fun `names TOC files like the BIN file`() {
        source.with("Disc.bin", Samples.raw(ByteArray(300 * 2048), 2))
        val sheet = DiskFile(source.with("Other name.cue", "FILE \"Disc.bin\" BINARY\n  TRACK 01 MODE2/2352\n    INDEX 01 00:00:00\n".toByteArray()))
        val converter = DiscConverter(DiscConvertTask.Toc)
        assertEquals("The TOC file was created. Keep it next to the BIN file.", converter.run(listOf(job(sheet)), Operation()).message)
        assertEquals("Disc.TOC is already in ${target.location}.", converter.existing(listOf(job(sheet)), Operation())?.question)
        converter.run(listOf(job(sheet)), Operation(), keepBoth = true)
        assertEquals(listOf("Disc.TOC", "Other name.TOC"), names())
    }

    @Test
    fun `goes on after an image that fails`() {
        val good = job(game())
        val bad = job(DiskFile(source.with("Bad.cue", "nothing".toByteArray())))
        val converter = DiscConverter(DiscConvertTask.Merge)
        assertNull(converter.existing(listOf(bad, good), Operation()))
        val (operation, log) = Samples.logged()
        val result = converter.run(listOf(bad, good), operation)
        val reason = "Could not read Bad.cue: it contains no tracks. It is not a CUE sheet."
        assertEquals("1 of 2 files was converted. $reason", result.message)
        assertTrue(result.isWarning && !result.isError)
        assertEquals(listOf("Bad.cue:", "Error: $reason", "Game.cue:", "3 files merged into Game_merged.bin"), log)
        assertEquals("2 files were converted.", converter.run(listOf(good, job(game("Second"))), Operation()).message)
        val none = converter.run(listOf(bad, bad), Operation())
        assertEquals("0 of 2 files were converted. 2 failed. The log shows the reasons.", none.message)
        assertTrue(none.isError && !none.isWarning)
        assertEquals("! $reason", attempt { converter.run(listOf(bad), Operation()).message })
    }

    @Test
    fun `does not replace the source and leaves nothing behind when it is cancelled`() {
        val before = game().let { names(source) }
        val same = DiscConvertJob(DiskFile(File(source, "Game.cue")), Neighbours(DiskFolder(source)), DiskFolder(source))
        // The new sheet for "Game_merged.cue" would have another name, so this one is made by hand.
        val text = attempt { BinMerger.merge(CueSheet.open(same.source, same.near), DiskFolder(source), "Game.cue", Operation()).cue.name }
        assertEquals("! The new files would have the same names as the source files. Choose another name or folder.", text)
        assertEquals(before, names(source))
        for (task in listOf(DiscConvertTask.Export, DiscConvertTask.Merge)) {
            val operation = Operation().apply { cancel() }
            assertThrows(CancellationException::class.java) { DiscConverter(task).run(listOf(same, same), operation) }
        }
        assertEquals(before, names(source))
    }

    // --- POPS ---

    @Test
    fun `creates VCD files and extracts them`() {
        val (operation, log) = Samples.logged()
        val sheet = game()
        assertEquals("Game.VCD Game.cue", PopsJobs.vcdName(sheet.name) + " " + PopsJobs.cueName("Game.VCD"))
        assertTrue(PopsJobs.isVcd("Game.VCD") && !PopsJobs.isVcd("Game.cue"))
        val result = PopsJobs.create(sheet, Neighbours(DiskFolder(source)), target, "Game.VCD", PopsOptions(), operation)
        assertEquals("Game.VCD is ready for POPS.", result.message)
        assertEquals("3 tracks, 00:07:65", log[0])

        assertTrue(PopsJobs.existing(target, "Game.cue").isEmpty())
        val back = PopsJobs.extract(result.files[0] as StorageFile, target, "Game.cue", Operation())
        assertEquals("Game.bin and its CUE sheet are ready.", back.message)
        assertEquals(listOf("Game.cue", "Game.bin"), back.files.map { it.name })
        assertEquals(listOf("Game.cue", "Game.bin"), PopsJobs.existing(target, "Game.cue").map { it.name })
        assertEquals("Game (2).cue", PopsJobs.freeCueName(target, "Game.cue"))
        assertEquals("Other.cue", PopsJobs.freeCueName(target, "Other.cue"))
        File(target.file, "Game.cue").delete()
        assertEquals("Game (2).cue", PopsJobs.freeCueName(target, "Game.cue"))
        val all = listOf(1, 2, 3).map { File(source, "Game (Track $it).bin").readBytes() }.reduce { a, b -> a + b }
        assertEquals(Samples.sha1(all), Samples.sha1(File(target.file, "Game.bin").readBytes()))
        assertEquals("! Game.cue is not a VCD file for POPS.", attempt { PopsJobs.extract(sheet, target, "x.cue", Operation()).message })
    }

    // --- Compressed images ---

    @Test
    fun `compresses images and tells the sizes`() {
        val iso = DiskFile(source.with("Game.iso", Samples.numbers(1, 1_000_000)))
        assertFalse(CompressionJobs.isCompressed(iso.name))
        for (name in listOf("a.cso", "a.ZSO", "a.dax", "a.ciso", "a.ziso")) assertTrue(name, CompressionJobs.isCompressed(name))
        val name = CompressionJobs.outputName(iso.name, CompressedIsoFormat.Zso)
        assertEquals("Game.zso Game.iso", name + " " + CompressionJobs.outputName(name, null))
        val packed = CompressionJobs.compress(iso, target, name, CompressedIsoFormat.Zso, CompressionJobs.DEFAULT_LEVEL, 16384, Operation())
        val file = packed.files[0] as StorageFile
        assertEquals("Game.zso was saved (${ByteSize.format(file.size)}, ${Math.round(file.size / 10_000.0)}% of the original).", packed.message)
        val back = CompressionJobs.decompress(file, target, "Game.iso", Operation())
        assertEquals("Game.iso was saved (977 KB).", back.message)
        assertEquals(Samples.sha1(iso.open()), Samples.sha1((back.files[0] as StorageFile).open()))
    }

    @Test
    fun `names all choices`() {
        assertEquals(listOf("CSO (works everywhere)", "ZSO (unpacks faster)"), CompressionJobs.writableFormats.map { CompressionJobs.formatLabel(it) })
        assertEquals("1 (fast), 2, 3, 4, 5, 6, 7, 8, 9 (small)", CompressionJobs.levels.joinToString { CompressionJobs.levelLabel(it) })
        assertEquals("2 KB (standard), 16 KB, 32 KB, 64 KB", CompressionJobs.blockSizes.joinToString { CompressionJobs.blockSizeLabel(it) })
        for (task in DiscConvertTask.entries) assertTrue(task.label.isNotEmpty() && task.help.endsWith(".") && task.action.isNotEmpty())
        assertEquals("Create TOC", DiscConvertTask.Toc.action)
        assertEquals("ISO, 2048 bytes per sector / WAV", DataTrackOutput.Iso.label + " / " + AudioTrackOutput.Wave.label)
        assertEquals(listOf(0, 2, -2), PopsGap.entries.map { it.seconds })
    }

    // --- Files that belong together ---

    @Test
    fun `finds the files of a sheet in a list or a folder`() {
        val sheet = game()
        val parts = listOf(1, 2, 3).map { DiskFile(File(source, "Game (Track $it).bin")) }
        // Files that were chosen together in the system picker
        assertEquals(3, CueSheet.load(sheet, Neighbours(files = parts)).files.size)
        assertEquals(3, CueSheet.open(parts[1], Neighbours(files = parts + sheet)).files.size)
        val alone = assertThrows(MissingFilesException::class.java) { CueSheet.load(sheet) }
        assertEquals("The app cannot see the files next to Game.cue. Choose its folder, or choose all files that belong together.", alone.message)
        assertEquals(parts.map { it.name }, alone.names)
        val some = assertThrows(MissingFilesException::class.java) { CueSheet.load(sheet, Neighbours(files = parts.take(2))) }
        assertEquals("Could not read Game.cue: the file \"Game (Track 3).bin\" is missing. It has to be in the folder of the CUE sheet.", some.message)
        val two = assertThrows(MissingFilesException::class.java) { CueSheet.load(sheet, Neighbours(files = parts.take(1))) }
        assertEquals("Could not read Game.cue: 2 files are missing, for example \"Game (Track 2).bin\". They have to be in the folder of the CUE sheet.", two.message)
        // A list and the folder together
        assertEquals(3, CueSheet.load(sheet, Neighbours(DiskFolder(source), parts.take(1))).files.size)
    }

    @Test
    fun `finds files at paths but not outside of the folder`() {
        source.with("cd/Track 01.BIN", ByteArray(5))
        source.with("a.bin", ByteArray(1))
        source.with("A.bin.txt", ByteArray(2))
        val near = Neighbours(DiskFolder(File(source, "cd").parentFile!!))
        assertEquals("Track 01.BIN", near.findAt("CD\\track 01.bin")?.name)
        assertEquals("a.bin", near.findAt("./A.BIN")?.name)
        for (path in listOf("../source/a.bin", "C:\\a.bin", "", "/", "cd", "cd/none.bin", "none/a.bin")) assertNull(path, near.findAt(path))
        assertEquals(listOf("a.bin", "A.bin.txt"), near.files.map { it.name })
        assertTrue(Neighbours.None.isUnknown && !near.isUnknown)
    }
}
