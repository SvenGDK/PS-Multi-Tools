package com.psmultitools.core.files

import com.psmultitools.core.ConsoleId
import com.psmultitools.core.Expected
import com.psmultitools.core.at
import com.psmultitools.core.int
import com.psmultitools.core.io.DiskFile
import com.psmultitools.core.io.UserException
import com.psmultitools.core.items
import com.psmultitools.core.string
import com.psmultitools.core.strings
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonNull
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertThrows
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder

/** Compares the names of backups with those of the desktop program. */
class NamesTest {
    @get:Rule
    val folder = TemporaryFolder()

    private val expected = Expected.read("files/names.json")
    private val JsonElement.orNull: String? get() = if (this is JsonNull) null else string

    @Test
    fun `cleans titles and knows regions`() {
        for (title in expected.at("titles").items) assertEquals(title.items[1].string, BackupInfo.cleanTitle(title.items[0].string))
        for (region in expected.at("regions").items) {
            val (id, content, name) = region.strings
            assertEquals("$id $content", name, BackupInfo.regionOf(id, content))
        }
    }

    @Test
    fun `checks patterns and translates the words of version 16`() {
        for (check in expected.at("checks").items) {
            val pattern = check.value("pattern")
            assertEquals(check.value("modern"), NamePattern.modern(pattern))
            assertEquals(pattern, check.at("error").orNull, NamePattern.check(pattern, hasTable = true))
        }
        for (check in expected.at("checksWithout").items) assertEquals(check.at("error").orNull, NamePattern.check(check.value("pattern"), hasTable = false))
        assertEquals(expected.at("fields").items.map { it.strings }, NamePattern.fields.map { listOf(it.name, it.description) })
        assertEquals(expected.at("presets").items.map { it.strings }, NamePattern.presets.map { listOf(it.name, it.pattern) })
        assertEquals("{Redump}", NamePattern.presets.single { it.needsTable }.pattern)
        assertEquals("{Title} [{Id}]", NamePattern.default.pattern)
    }

    @Test
    fun fieldsComeAndGo() {
        fun field(name: String) = NamePattern.fields.single { it.name == name }
        assertEquals("{Title} [{Id}] {Region}" to 23, NamePattern.add("{Title} [{Id}]", field("Region")))
        assertEquals("[{Id} {Region}]" to 14, NamePattern.add("[{Id}]", field("Region"), 5))
        assertEquals("[{Region}] {Title}" to 9, NamePattern.add("[xy] {Title}", field("Region"), 1, 3))
        assertEquals("{Title}" to 7, NamePattern.add("", field("Title")))
        val removals = listOf(
            Triple("{Title} [{Id}]", "Id", "{Title}"),
            Triple("{Title} [{Id}]", "Title", "[{Id}]"),
            Triple("{Id}-[{Title}]", "Id", "[{Title}]"),
            Triple("{Id}-[{Title}]", "Title", "{Id}"),
            Triple("{Title} ({Region}) [{Id}]", "Region", "{Title} [{Id}]"),
            Triple("{Title} - {Region} - {Id}", "Region", "{Title} - {Id}"),
            Triple("{Title} {Region}[{Id}]", "Region", "{Title} [{Id}]"),
            Triple("{Title} [{Id}] [{Type}] [v{Version}]", "Version", "{Title} [{Id}] [{Type}]"),
            Triple("{Title} {Title}", "Title", ""),
            Triple("{Title}", "Id", "{Title}"),
        )
        for ((pattern, name, expected) in removals) assertEquals("$pattern without $name", expected, NamePattern.remove(pattern, field(name)))
    }

    @Test
    fun `makes the same names as the desktop program`() {
        val table = RedumpTitles(expected.value("table"))
        val patterns = expected.at("checks").items.map { it.value("pattern") }
        val infos = expected.at("infos").items.map { SampleTree.infoOf(it) }
        for (line in expected.at("applied").items) {
            val info = infos[line.items[0].int]
            val pattern = patterns[line.items[1].int]
            val result = NamePattern.apply(pattern, info, "Present name") { if (info.console == ConsoleId.PS3) table.find(info.id, 0, info.version) else null }
            assertEquals("$pattern for $info", line.items[2].orNull, result.name)
            assertEquals("$pattern for $info", line.items[3].orNull, result.problem)
        }
    }

    @Test
    fun `limits names to the bytes that a file system can keep`() {
        val long = NamePattern.apply("{Title} [{Id}]", BackupInfo(ConsoleId.PS1, "例え".repeat(100), "SLPS-01234"), "x") { null }.name!!
        assertTrue(long.toByteArray().size in 200..220)
        val pairs = NamePattern.apply("{Title}", BackupInfo(ConsoleId.PS1, "\uD83C\uDFAE".repeat(120)), "x") { null }.name!!
        assertTrue(pairs.toByteArray().size <= 220 && pairs.length % 2 == 0)
    }

    @Test
    fun `finds discs in the Redump table`() {
        val table = RedumpTitles(expected.value("table"))
        for (line in expected.at("redump").items) {
            val (id, size, version) = line.items.map { it.string }
            assertEquals("$id $size $version", line.items[3].orNull, table.find(id, size.toLong(), version))
        }
        val file = folder.newFile("dkeydb.html").apply { writeText(expected.value("table")) }
        assertEquals(table.size, RedumpTitles.read(DiskFile(file)).size)
        val other = folder.newFile("other.html").apply { writeText("<html><a href=\"x\">nothing</a></html>") }
        assertThrows(UserException::class.java) { RedumpTitles.read(DiskFile(other)) }
    }

    @Test
    fun `reads the title lists in both encodings`() {
        val ps1 = GameTitles(expected.value("ps1"))
        val file = folder.newFile("ps2ids.txt").apply { writeBytes(SampleTree.bytesOf(expected.at("ps2"))!!) }
        val ps2 = GameTitles.read(DiskFile(file))
        for (line in expected.at("lists").items) {
            assertEquals(line.items[1].orNull, ps1.find(line.items[0].string))
            assertEquals(line.items[2].orNull, ps2.find(line.items[0].string))
        }
        assertEquals("SLUS-20062", TitleIds.normalize("cdrom0:\\SLUS_200.62;1"))
        assertNull(TitleIds.normalize("XSLUS_200.62"))
    }

    @Test
    fun `knows which files belong together`() {
        val files = expected.at("files").strings
        for (line in expected.at("stems").items) assertEquals(line.items[1].orNull, RenameFiles.stemOfPart(line.items[0].string))
        for (line in expected.at("parts").items) assertEquals(line.value("name"), line.at("parts").strings, RenameFiles.partsOf(line.value("name"), files))
        for (line in expected.at("companions").items) {
            val name = line.value("name")
            // A file with only an extension has no name for the desktop program. Here the extension is its name.
            if (name != ".jpg") assertEquals(name, line.at("files").strings, RenameFiles.companionsOf(name, com.psmultitools.core.io.FileNames.stem(name), files))
        }
        for (line in expected.at("newNames").items) line.strings.let { (name, old, new, result) -> assertEquals(result, RenameFiles.newNameFor(name, old, new)) }
    }

    @Test
    fun `replaces the names in sheets and keeps everything else`() {
        for (line in expected.at("sheets").items) {
            val names = line.at("names").strings
            val sheet = Sheet(names.map { SheetEntry(it, 1, true) }, names.size)
            val result = RenameFiles.replaceNames(SampleTree.bytesOf(line.at("data"))!!, sheet, names)
            assertEquals(SampleTree.bytesOf(line.at("result"))!!.toString(Charsets.UTF_8), result.toString(Charsets.UTF_8))
            assertArrayEquals(SampleTree.bytesOf(line.at("result")), result)
        }
    }

    @Test
    fun `replaces names in unusual sheets`() {
        val sheet = Sheet(listOf(SheetEntry("a.bin", 1, true), SheetEntry("b.wav", 3, false)), 3)
        val names = RenameFiles.trackNames(sheet, "New")
        assertEquals(listOf("New (Track 1).bin", null), names)
        // The same file stands in two lines, and the other one is in another folder.
        val text = "\uFEFFFILE \"A.bin\" BINARY\r\nTRACK 01 MODE1/2352\r\nFILE \"A.BIN\" BINARY\r\nFILE \"..\\audio\\b.wav\" WAVE\r\n"
        val wanted = "\uFEFFFILE \"New (Track 1).bin\" BINARY\r\nTRACK 01 MODE1/2352\r\nFILE \"New (Track 1).bin\" BINARY\r\nFILE \"..\\audio\\b.wav\" WAVE\r\n"
        for (charset in listOf(Charsets.UTF_8, Charsets.UTF_16LE, Charsets.UTF_16BE)) {
            assertEquals(wanted, RenameFiles.replaceNames(text.toByteArray(charset), sheet, names).toString(charset))
        }
        assertEquals(listOf("New (Track 01).bin"), RenameFiles.trackNames(Sheet(listOf(SheetEntry("x.bin", 1, true), SheetEntry("y.bin", 2, true)), 12), "New").take(1))
        assertEquals(listOf("New.img"), RenameFiles.trackNames(Sheet(listOf(SheetEntry("x.img", 1, true)), 12), "New"))
    }
}
