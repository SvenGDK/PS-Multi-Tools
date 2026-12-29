package com.psmultitools.core.files

import com.psmultitools.core.Expected
import com.psmultitools.core.at
import com.psmultitools.core.formats.FileKind
import com.psmultitools.core.int
import com.psmultitools.core.io.DiskFolder
import com.psmultitools.core.io.Operation
import com.psmultitools.core.io.StorageEntry
import com.psmultitools.core.io.StorageFile
import com.psmultitools.core.io.UserException
import com.psmultitools.core.items
import com.psmultitools.core.string
import com.psmultitools.core.strings
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonNull
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertThrows
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import java.io.File
import java.util.Base64
import java.util.concurrent.CancellationException

/** Finds and renames the same files as the desktop program. */
class RenameTest {
    @get:Rule
    val temporary = TemporaryFolder()

    private val expected = Expected.read("files/backups.json")
    private val names = Expected.read("files/names.json")
    private val table = RedumpTitles(names.value("table"))
    private lateinit var root: File
    private lateinit var folder: DiskFolder
    private lateinit var history: RenameHistory

    @Before
    fun prepare() {
        root = temporary.newFolder("backups")
        folder = DiskFolder(root)
        SampleTree.extract("files/tree.zip", root)
        for (name in listOf("ps3", "ps4", "ps5", "psp", "vita", "debug")) File(root, "Packages/$name.pkg").writeBytes(SampleTree.packageOf(name))
        history = RenameHistory(DiskFolder(temporary.newFolder("app")))
        GameTitles.ps1 = GameTitles(names.value("ps1"))
        GameTitles.ps2 = GameTitles(GameTitles.decode(SampleTree.bytesOf(names.at("ps2"))!!))
    }

    @After
    fun forget() {
        GameTitles.ps1 = GameTitles("")
        GameTitles.ps2 = GameTitles("")
    }

    private fun find(options: FindOptions = FindOptions(), below: String = ""): List<FoundBackup> = BackupFinder().find(DiskFolder(File(root, below)), options, Operation())

    private fun treeNow(): List<String> = root.walkTopDown().filter { it.isFile }.map { file ->
        val data = if (file.length() < 4096 && file.extension != "pkg") Base64.getEncoder().encodeToString(file.readBytes()) else "-"
        "${file.relativeTo(root).invariantSeparatorsPath} ${file.length()} $data"
    }.sorted().toList()

    private fun treeOf(files: JsonElement): List<String> = files.items.map { file -> "${file.items[0].string} ${file.items[1].string} ${file.items[2].let { if (it is JsonNull) "-" else it.string }}" }.sorted()

    /** The damaged param.json has another message here, with line and column. */
    private fun noteOf(path: String, note: String): String = if (path == "PS5/broken") "damaged" else note

    private fun wanted(rows: JsonElement): List<List<String>> = rows.items.map { row ->
        listOf("path", "name", "headline", "oldName", "console", "state").map { row.value(it) } + noteOf(row.value("path"), row.value("note")) +
            listOf("isIncluded", "canChoose", "kind", "isFolder").map { row.value(it) }
    }.sortedBy { it[0] }

    private fun shown(list: RenameList): List<List<String>> = list.rows.map { row ->
        listOf(row.path, row.name, row.headline, row.oldName, row.console, row.state.name, noteOf(row.path, row.note), row.isIncluded.toString(), row.canChoose.toString(), row.kind.name, row.isFolder.toString())
    }.sortedBy { it[0] }

    private fun assertRows(message: String, wanted: List<List<String>>, shown: List<List<String>>) {
        assertEquals(message, wanted.size, shown.size)
        wanted.zip(shown).forEach { (a, b) -> assertEquals(message, a, b) }
    }

    @Test
    fun `finds the same backups with all options`() {
        for (search in expected.at("found").items) {
            val options = FindOptions(search.value("folders") == "true", search.value("packages") == "true", search.value("discImages") == "true", search.value("subFolders") == "true")
            assertEquals(options.toString(), search.at("paths").strings.sorted(), find(options).map { it.path }.sorted())
        }
        assertEquals(expected.at("direct").strings.map { it.substringAfter('/') }.sorted(), find(FindOptions(subFolders = false), "PS2").map { it.path }.sorted())
    }

    @Test
    fun `reads the same details`() {
        val found = find().associateBy { it.path }
        for (line in expected.at("infos").items) {
            val backup = found.getValue(line.value("path"))
            if (line.at("info") is JsonNull) assertEquals(null, backup.info) else {
                val titleProblem = line.at("titleProblem").takeIf { it !is JsonNull }?.string
                val wanted = SampleTree.infoOf(line.at("info")).copy(titleProblem = titleProblem).let {
                    // The desktop program does not look at the program inside of a PSP package here, only in its library.
                    if (backup.path == "Packages/psp.pkg") it.copy(version = "1.00", firmware = "6.20") else it
                }
                // Category and group belong to the library.
                assertEquals(wanted, backup.info!!.copy(category = "", group = BackupGroups.GAMES))
            }
            if (backup.path == "PS5/broken") assertNotNull(backup.problem) else assertEquals(backup.path, line.at("problem").takeIf { it !is JsonNull }?.string, backup.problem)
            assertEquals(line.value("stem"), backup.stem)
            val prefix = backup.path.substringBeforeLast('/', "").let { if (it.isEmpty()) "" else "$it/" }
            assertEquals(line.at("parts").strings.sorted(), backup.files.map { prefix + it.name }.filter { it != backup.path }.sorted())
            assertEquals(line.at("companions").strings.sorted(), backup.companions.map { prefix + it }.sorted())
        }
        assertEquals(found.getValue("PS1/old.cue").files.sumOf { it.size }, found.getValue("PS1/old.cue").size)
    }

    @Test
    fun `shows the same new names and conflicts`() {
        val run = RenameRun(find(), table)
        for (list in expected.at("lists").items) {
            val excluded = runCatching { list.at("excluded").strings }.getOrDefault(emptyList())
            run.prepare(list.value("pattern"), list.value("companions") == "true")
            for (path in excluded) run.choose(run.state.value.rows.first { it.path == path }, false)
            val pattern = list.value("pattern")
            // The version of a PSP package is known here.
            val other = mapOf("{Title} [{Id}] [{Type}] [v{Version}]" to "PSP Sample [NPEZ00123] [Game] [v1.00].pkg", "{Firmware}" to "6.20.pkg")[pattern]
            fun rows(all: List<List<String>>) = if (other == null) all else all.filter { it[0] != "Packages/psp.pkg" }
            assertRows(pattern, rows(wanted(list.at("rows"))), rows(shown(run.state.value)))
            if (other != null) assertEquals(other, run.state.value.rows.single { it.path == "Packages/psp.pkg" }.headline)
        }
        assertEquals(2, run.state.value.rows.count { !it.isIncluded })
    }

    @Test
    fun `renames and undoes the same files`() {
        for (step in expected.at("runs").items) {
            val before = treeNow()
            val run = RenameRun(find(), table)
            run.prepare(step.value("pattern"), step.value("companions") == "true")
            assertEquals(step.at("renamed").int, run.state.value.readyCount)
            val log = mutableListOf<String>()
            val result = run.run(history, "content://tree", Operation(log::add))
            assertEquals(step.at("renamed").int, result.renamed)
            assertEquals(step.at("failed").int, result.failed)
            assertEquals(step.at("log").strings.sorted(), log.filter { !it.startsWith("Not renamed") }.sorted())
            assertRows("after", wanted(step.at("rows")), shown(run.state.value))
            assertEquals(treeOf(step.at("after")), treeNow())
            assertEquals(step.at("count").int, history.count)
            assertEquals("content://tree", history.address)

            run.prepare(step.value("pattern"), step.value("companions") == "true")
            assertRows("again", wanted(step.at("again")), shown(run.state.value))

            val undone = history.undo(folder, Operation())
            assertEquals(step.at("undone").int, undone.undone)
            assertTrue(undone.problems.isEmpty() && !undone.isWarning)
            assertEquals(before, treeNow())
            assertEquals(0, history.count)
            assertEquals("", history.address)
        }
    }

    @Test
    fun `gives all files of an entry their old names when one step fails`() {
        val run = RenameRun(find(below = "PS1"), table)
        run.prepare("{Title} [{Id}]")
        val before = treeNow()
        // Another program writes a file with the new name of the sheet after the list was shown.
        val other = File(root, "PS1/Metal Example (Disc 1) [SLUS-00594].cue").apply { writeText("mine") }
        val log = mutableListOf<String>()
        val result = run.run(history, "", Operation(log::add))
        assertEquals(1, result.failed)
        assertEquals(2, result.renamed)
        assertTrue(result.isWarning)
        assertEquals("2 entries were renamed. 1 entry could not be renamed. See the list.", result.text)
        val row = run.state.value.rows.single { it.state == RenameState.Failed }
        assertEquals("old.cue", row.name)
        assertEquals("Metal Example (Disc 1) [SLUS-00594].cue already exists.", row.note)
        assertEquals(listOf(row), run.state.value.rowsOf(RenameFilter.Conflicts))
        assertEquals("mine", other.readText())
        assertTrue(File(root, "PS1/old (Track 1).bin").isFile && File(root, "PS1/old.sbi").isFile)
        assertTrue(other.delete())
        assertEquals(2, history.undo(DiskFolder(File(root, "PS1")), Operation()).undone)
        assertEquals(before, treeNow())
    }

    @Test
    fun `keeps entries in the history that cannot be undone`() {
        val run = RenameRun(find(below = "PS2"), table)
        run.prepare("{Name} {Id}")
        assertEquals(4, run.run(history, "a", Operation()).renamed)
        val blocker = File(root, "PS2/b second.iso").apply { writeText("other") }
        val log = mutableListOf<String>()
        val first = history.undo(DiskFolder(File(root, "PS2")), Operation(log::add))
        assertEquals(3, first.undone)
        assertEquals(listOf("b second SLUS-20062.iso: b second.iso already exists."), first.problems)
        assertEquals("3 entries have their old names again. 1 entry could not be changed. See the log.", first.text)
        assertTrue(first.problems.single() in log)
        assertEquals(1, history.count)
        assertEquals("a", history.address)
        assertTrue(blocker.delete())
        assertEquals(1, history.undo(DiskFolder(File(root, "PS2")), Operation()).undone)
        assertEquals(0, history.count)
    }

    @Test
    fun `stops between two entries and can undo what was done`() {
        val before = treeNow()
        val run = RenameRun(find(), table)
        run.prepare("{Console} {Name}")
        lateinit var operation: Operation
        var lines = 0
        operation = Operation { if (" -> " in it && ++lines == 3) operation.cancel() }
        val result = run.run(history, "", operation)
        assertEquals(3, result.renamed)
        assertTrue(result.isCancelled)
        assertEquals("Canceled. 3 entries were renamed.", result.text)
        assertEquals(3, history.count)
        lateinit var second: Operation
        second = Operation { second.cancel() }
        val part = history.undo(folder, second)
        assertTrue(part.isCancelled)
        assertEquals(1, part.undone)
        assertEquals(2, history.count)
        assertEquals(2, history.undo(folder, Operation()).undone)
        assertEquals(before, treeNow())
    }

    @Test
    fun `reads a history whose last line is incomplete`() {
        val run = RenameRun(find(below = "PS1"), table)
        run.prepare("{Name} x")
        val renamed = run.run(history, "", Operation()).renamed
        val file = File(temporary.root, "app/rename-history.jsonl")
        file.writeText(file.readText().dropLast(20))
        assertEquals(renamed - 1, history.count)
        assertEquals(0, RenameHistory(DiskFolder(temporary.newFolder("empty"))).count)
        assertEquals("Undo last run", RenameHistory.buttonText(0))
        assertEquals("Undo last run (4)", RenameHistory.buttonText(4))
    }

    @Test
    fun `chooses all entries or none`() {
        val run = RenameRun(find(), table)
        run.prepare("{Title} [{Id}]")
        val all = run.state.value.readyCount
        assertEquals("Rename $all entries", run.state.value.buttonText)
        run.choose(run.state.value.rows.first { it.state == RenameState.Ready }, false)
        run.chooseAllOrNone()
        assertEquals(all, run.state.value.readyCount)
        run.chooseAllOrNone()
        assertEquals(0, run.state.value.readyCount)
        assertEquals("Rename", run.state.value.buttonText)
        run.chooseAllOrNone()
        run.prepare("{Nothing}")
        assertEquals("There is no field {Nothing}.", run.state.value.patternError)
        assertEquals(0, run.state.value.readyCount)
        assertEquals(0, run.run(history, "", Operation()).renamed)
        val list = run.state.value
        assertEquals(list.rows.size, RenameFilter.entries.drop(1).sumOf { list.count(it) })
        assertEquals(listOf("All", "To rename", "Conflicts", "No change"), RenameFilter.entries.map { it.label })
    }

    @Test
    fun `changes only the case of letters`() {
        val folder = File(root, "PS3")
        File(folder, "disc.iso").renameTo(File(folder, "bles01017.iso"))
        File(folder, "bles01017.png").writeText("cover")
        val discs = object : BackupReader by BackupFormats {
            override fun kindOf(entry: StorageEntry, near: NearbyFiles?) = FileKind.Ps3Iso
            override fun openDisc(file: StorageFile, near: NearbyFiles?) = object : DiscReader {
                override val titleId: String? = null
                override val isPs2 = false
                override fun hasFile(path: String) = true
                override fun readFile(path: String, maxSize: Int): ByteArray? = File(folder, "Part 2/$path").takeIf { it.exists() }?.readBytes()
                override fun close() = Unit
            }
        }
        val options = FindOptions(folders = false, packages = false, subFolders = false)
        val run = RenameRun(BackupFinder(GameTitles::find, discs).find(DiskFolder(folder), options, Operation()), null)
        run.prepare("{Id}")
        assertEquals(RenameState.Ready, run.state.value.rows.single().state)
        assertEquals("BLES01017.iso", run.state.value.rows.single().headline)
        assertEquals(1, run.run(history, "PS3", Operation()).renamed)
        // Windows would find the old name as well, so the list of the folder counts.
        assertEquals(listOf("BLES01017.iso", "BLES01017.png"), folder.list()!!.filter { it.contains("01017") }.sorted())
        assertEquals(RenameState.Unchanged, RenameRun(BackupFinder(GameTitles::find, discs).find(DiskFolder(folder), options, Operation()), null).also { it.prepare("{Id}") }.state.value.rows.single().state)
    }

    @Test
    fun `does not rename the chosen folder itself and stops when it is told to`() {
        val found = find(below = "PS4/app").single()
        assertEquals("App: Four", found.info?.title)
        val run = RenameRun(listOf(found), null)
        run.prepare("{Title}")
        assertEquals("To rename app, choose the folder that contains it.", run.state.value.rows.single().note)
        assertFalse(run.state.value.rows.single().canChoose)

        val cancelled = Operation().apply { cancel() }
        assertThrows(CancellationException::class.java) { BackupFinder().find(folder, FindOptions(), cancelled) }
        val late = Operation()
        val stopping = object : BackupReader by BackupFormats {
            override fun kindOf(entry: StorageEntry, near: NearbyFiles?) = BackupFormats.kindOf(entry, near).also { late.cancel() }
        }
        assertThrows(CancellationException::class.java) { BackupFinder(GameTitles::find, stopping).find(folder, FindOptions(), late) }
    }

    @Test
    fun `one damaged file does not stop the others`() {
        val failing = object : BackupReader by BackupFormats {
            override fun openDisc(file: StorageFile, near: NearbyFiles?): DiscReader =
                if (file.name == "a first.iso") throw IllegalStateException("broken") else if (file.name == "b second.iso") throw UserException("worse") else BackupFormats.openDisc(file, near)
        }
        val found = BackupFinder(GameTitles::find, failing).find(DiskFolder(File(root, "PS2")), FindOptions(), Operation()).associateBy { it.name }
        assertEquals("broken", found.getValue("a first.iso").problem)
        assertEquals("worse", found.getValue("b second.iso").problem)
        assertEquals("Ghost\u2122".dropLast(1), found.getValue("c third.iso").info?.title)
    }
}
