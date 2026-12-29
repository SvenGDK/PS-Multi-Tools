package com.psmultitools.core.library

import com.psmultitools.core.ConsoleId
import com.psmultitools.core.at
import com.psmultitools.core.files.value
import com.psmultitools.core.io.DiskFolder
import com.psmultitools.core.io.Operation
import com.psmultitools.core.io.UserException
import com.psmultitools.core.io.sha256
import com.psmultitools.core.io.toHex
import com.psmultitools.core.items
import com.psmultitools.core.strings
import com.psmultitools.core.textAt
import kotlinx.serialization.json.JsonElement
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertSame
import org.junit.Assert.assertThrows
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import java.io.File
import java.io.RandomAccessFile
import java.util.concurrent.CancellationException

/** One scan finds what the desktop program shows on the library pages of all consoles. */
class LibraryScannerTest {
    @get:Rule
    val temporary = TemporaryFolder()

    private lateinit var library: SampleLibrary

    @Before
    fun prepare() {
        library = SampleLibrary(temporary.newFolder("backups"))
    }

    @After
    fun forget() = SampleLibrary.forgetTitles()

    /** The entries of a page that belong to its console. The page of the PS3 also lists the discs of other consoles, for example. */
    private fun itemsOf(console: String): Map<String, JsonElement> = library.expected.at("scans").items.first { it.value("console") == console }.at("items").items.filter { item ->
        val group = item.value("group")
        when (console) {
            "PS2" -> item.value("path") != "PS2/packed data.cso" // Nothing in this image belongs to a PlayStation.
            "PS3" -> group in setOf("PS3 ISO", "PS3 folders", "Installed games", "PKG") && !item.value("path").contains("/psp.pkg") && !item.value("path").startsWith("Other/.hidden")
            "PS5" -> group != "PS4"
            "Vita" -> group != "PSP and PS1"
            else -> true
        }
    }.associateBy { it.value("path") }

    /** Titles have no trademark signs and no needless blanks here. */
    private fun titleOf(item: JsonElement): String = if (item.value("path") == "PS3/No Title [BLES01018]") "No Title" else item.value("title").replace("\u2122", "").trim().replace(Regex("\\s+"), " ")

    private fun detailsOf(item: JsonElement): Map<String, String> = item.at("details").items.associate { it.strings[0] to it.strings[1] }

    private val regions = mapOf("US" to "USA", "America" to "USA", "International" to "Homebrew", "Other region" to "")

    @Test
    fun `finds the same backups as the pages of the desktop program`() {
        for (console in ConsoleId.entries.filter { it != ConsoleId.PSX }) {
            val items = itemsOf(console.name)
            val scan = library.scan(setOf(console))
            // The other program shows these files on the page of the PS3.
            val classics = if (console == ConsoleId.PS2) setOf("PS2/Classic [SLUS-20062].BIN.ENC", "PS2/SLES_500.09.Other classic.bin.enc") else emptySet()
            assertEquals(items.keys + classics, scan.found.keys)
            for ((path, item) in items) {
                val entry = scan.found.getValue(path)
                assertEquals(path, titleOf(item), entry.title)
                assertEquals(path, item.value("id"), entry.id)
                assertEquals(console, entry.console)
                assertEquals(path, if (path.endsWith(".img")) "IMG" else item.value("format"), entry.format + if (path == "PS3/split.iso.0") " x2" else "")
                assertEquals(path, if (path == "PS3/cut.pkg") "The package is incomplete. 728 B is missing." else item.textAt("note"), entry.note)
                assertEquals(path, item.at("covers").strings, entry.covers)
                assertEquals(path, item.value("online") == "true" && entry.covers.isNotEmpty(), entry.prefersOnlineCover)
            }
        }
    }

    @Test
    fun `puts the backups into the same groups and regions`() {
        for (console in ConsoleId.entries.filter { it != ConsoleId.PSX }) {
            val scan = library.scan(setOf(console))
            for ((path, item) in itemsOf(console.name)) {
                val entry = scan.found.getValue(path)
                when (console) {
                    ConsoleId.PS1, ConsoleId.PS2 -> assertEquals(path, item.value("group").let { regions[it] ?: it }, entry.region)
                    // The other page sorts by the kind of the files.
                    ConsoleId.PS3 -> assertEquals(path, if (path == "PS3/debug.pkg") "Updates" else "Games", entry.group)
                    else -> assertEquals(path, item.value("group"), entry.group)
                }
                val region = detailsOf(item)["Region"]?.let { regions[it] ?: it }
                if (region != null) assertEquals(path, region, entry.region)
            }
        }
    }

    @Test
    fun `shows the same details`() {
        for (console in listOf(ConsoleId.PS3, ConsoleId.PS4, ConsoleId.PS5, ConsoleId.PSP, ConsoleId.Vita)) {
            val scan = library.scan(setOf(console))
            for ((path, item) in itemsOf(console.name)) {
                val wanted = detailsOf(item)
                val rows = scan.found.getValue(path).details().associate { it.label to it.value }
                assertEquals(path, wanted["Content ID"], rows["Content ID"])
                if (console == ConsoleId.PS5) {
                    val category = if (item.value("group") == "Homebrew") "Homebrew" else wanted["Type"]
                    assertEquals(path, category, rows["Category"])
                    continue
                }
                assertEquals(path, wanted["Category"], rows["Category"])
                val firmware = if (path == "Vita/vita.pkg") "3.60 or newer" else wanted["Firmware"]?.let { if (console == ConsoleId.PS3) "$it or newer" else it }
                assertEquals(path, firmware, rows["Firmware"])
                // The version of the app counts, not the one of the disc it came from.
                assertEquals(path, wanted["App version"] ?: wanted["Game version"] ?: wanted["Version"], rows["Version"])
            }
        }
        val scan = library.scan(setOf(ConsoleId.PS1, ConsoleId.PS2, ConsoleId.PS4, ConsoleId.Vita))
        fun row(path: String, label: String): String? = scan.found.getValue(path).details().firstOrNull { it.label == label }?.value
        assertEquals("BIN/CUE with 2 files", row("PS1/Game One (Europe).cue", "Format"))
        assertEquals("VCD for POPS", row("PS1/Pops Game/IMAGE0.VCD", "Format"))
        assertEquals("PS2 classic for the PS3", row("PS2/Classic [SLUS-20062].BIN.ENC", "Format"))
        assertEquals("Folder, files encrypted (PFS)", row("Vita/protected", "Format"))
        assertEquals("2 files", row("PS4/Split_0.pkg", "Files"))
        assertEquals(File(library.root, "PS1").path, row("PS1/disc image.iso", "Folder"))
        assertEquals(File(library.root, "Vita/app").path, row("Vita/app", "Folder"))
    }

    @Test
    fun `finds the same icons and sizes`() {
        for (console in listOf(ConsoleId.PS3, ConsoleId.PS4, ConsoleId.PSP, ConsoleId.Vita)) {
            val scan = library.scan(setOf(console))
            for ((path, item) in itemsOf(console.name)) {
                val entry = scan.found.getValue(path)
                assertEquals(path, item.textAt("icon"), LibraryScanner().readIcon(entry)?.let { sha256(it).toHex().take(16) })
                // Here the size of a split package is the one of all parts.
                val size = if (path == "PS4/Split_0.pkg") 6_619_136L else item.value("size").toLong()
                assertEquals(path, if (entry.isFolder) 0L else size, entry.size)
                val measured = LibraryScanner().measure(entry, Operation())
                assertEquals(path, size, measured.size)
                assertEquals(entry.key, measured.key)
                if (!entry.isFolder) assertSame(entry, measured)
            }
        }
        val games = library.scan(setOf(ConsoleId.PS5)).found
        assertEquals("file", String(LibraryScanner().readIcon(games.getValue("PS5/PPSA01235-app0"))!!))
        assertEquals("icon of the script", String(LibraryScanner().readIcon(games.getValue("PS5/script"))!!))
        assertTrue(LibraryScanner().readIcon(games.getValue("PS5/ps5.pkg"))!!.isNotEmpty())
        assertNull(LibraryScanner().readIcon(library.scan(setOf(ConsoleId.PS1)).found.getValue("PS1/disc image.iso")))
    }

    @Test
    fun `tells which files it cannot read`() {
        val unknown = mapOf(
            "PS2/data.iso" to "This is not a disc for a PlayStation console.", "PS2/packed data.cso" to "This is not a disc for a PlayStation console.",
            "PS4/broken.pkg" to "The file is damaged or is not a package.", "PSP/broken.pbp" to "The file is damaged or is not a package.",
            "PS1/broken.cue" to "Could not read broken.cue: the file \"gone.bin\" is missing. It has to be in the folder of the CUE sheet.",
        )
        val own = mapOf(
            ConsoleId.PS3 to mapOf("PS3/damaged" to "This is not a PARAM.SFO file."), ConsoleId.Vita to mapOf("Vita/empty.vpk" to "This VPK file has no sce_sys/param.sfo."),
            ConsoleId.PS5 to mapOf("PS5/broken" to "param.json cannot be read. Line 1, column 14: The file ends too early. It is damaged or incomplete.", "PS5/no param" to "The file sce_sys/param.json is missing."),
        )
        for (console in ConsoleId.entries) assertEquals(unknown + own[console].orEmpty(), library.scan(setOf(console)).skipped)
        val all = library.scan(ConsoleId.entries.toSet())
        assertEquals(unknown + own.values.reduce { a, b -> a + b }, all.skipped)
        // Files that nobody misses: small images, payloads, audio CDs and tracks of a disc.
        assertTrue(listOf("PS1/small.bin", "PS1/payload.bin", "PS1/audio.cue", "PS1/audio.wav.bin", "PS1/Loose (Track 2).bin", "PS1/Game One (Europe) (Track 1).bin", "Other/readme.txt").none { it in all.found })
    }

    @Test
    fun `finds everything in one scan`() {
        val single = ConsoleId.entries.flatMap { console -> library.scan(setOf(console)).found.values.map { it.path } }.toSet()
        val names = mutableListOf<String>()
        val operation = Operation()
        val all = library.scan(ConsoleId.entries.toSet(), operation = operation)
        assertEquals(single, all.found.keys)
        // Images that do not tell their console count as PS1 discs.
        assertEquals(ConsoleId.PS1, all.found.getValue("PS1/no files at all.img").console)
        assertEquals(1.0, operation.progress.value.fraction ?: 0.0, 0.0001)
        names += all.found.values.map { it.toString() }
        assertTrue("App: Four" in names)
        assertEquals(emptySet<String>(), library.scan(emptySet()).found.keys)
        // A single backup as chosen folder.
        val game = library.scan(ConsoleId.entries.toSet(), below = "PS4/app").found.values.single()
        assertEquals("app" to "App: Four", game.path to game.title)
    }

    @Test
    fun `searches the whole image for the ID and remembers it`() {
        // The boot line stands behind the part that is searched at once.
        val image = File(library.root, "PS2/late.bin")
        RandomAccessFile(image, "rw").use { file ->
            file.setLength(9L shl 20)
            file.write(byteArrayOf(0) + ByteArray(10) { -1 } + byteArrayOf(0, 0, 2, 0, 2))
            file.seek(8L shl 20)
            file.write("BOOT2 = cdrom0:\\SLUS_200.62;1".toByteArray())
        }
        val folder = DiskFolder(temporary.newFolder("app"))
        val scanner = LibraryScanner(FoundIds(folder))
        val before = library.scan(setOf(ConsoleId.PS1, ConsoleId.PS2), scanner).found.getValue("PS2/late.bin")
        assertEquals(listOf("", "late", ConsoleId.PS1), listOf(before.id, before.title, before.console))
        assertTrue(before.note!!.startsWith("The files on this disc cannot be read. "))
        val after = scanner.searchId(before, Operation())
        assertEquals(listOf("SLUS-20062", "Caf\u00e9 Racer: Special/Edition?", ConsoleId.PS2, before.key), listOf(after.id, after.title, after.console, after.key))
        assertEquals("SLUS-20062", library.scan(setOf(ConsoleId.PS2), LibraryScanner(FoundIds(folder))).found.getValue("PS2/late.bin").id)
        // A changed file is searched again.
        assertTrue(image.setLastModified(image.lastModified() - 100_000))
        assertEquals("", library.scan(setOf(ConsoleId.PS2), LibraryScanner(FoundIds(folder))).found.getValue("PS2/late.bin").id)

        val empty = library.scan(setOf(ConsoleId.PS1), scanner).found.getValue("PS1/no files at all.img")
        assertEquals("The image contains no title ID.", assertThrows(UserException::class.java) { scanner.searchId(empty, Operation()) }.message)
        assertThrows(CancellationException::class.java) { scanner.searchId(empty, Operation().apply { cancel() }) }
    }

    @Test
    fun `stops when it is told to`() {
        assertThrows(CancellationException::class.java) { library.scan(ConsoleId.entries.toSet(), operation = Operation().apply { cancel() }) }
        val operation = Operation()
        assertThrows(CancellationException::class.java) { LibraryScanner().scan(DiskFolder(library.root), ConsoleId.entries.toSet(), operation, { operation.cancel() }, { operation.cancel() }) }
        val folder = library.scan(setOf(ConsoleId.PS4)).found.getValue("PS4/complete")
        assertThrows(CancellationException::class.java) { LibraryScanner().measure(folder, Operation().apply { cancel() }) }
        // Somebody can remove the drive in between.
        assertTrue(File(library.root, "PS4/complete").deleteRecursively())
        assertEquals(0L, LibraryScanner().measure(folder, Operation()).size)
    }
}
