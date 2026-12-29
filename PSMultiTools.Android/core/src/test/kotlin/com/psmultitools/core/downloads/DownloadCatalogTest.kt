package com.psmultitools.core.downloads

import com.psmultitools.core.ConsoleId
import com.psmultitools.core.Expected
import com.psmultitools.core.at
import com.psmultitools.core.items
import com.psmultitools.core.string
import com.psmultitools.core.strings
import com.psmultitools.core.text.Language
import com.psmultitools.core.text.SearchWords
import com.psmultitools.core.text.Texts
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertThrows
import org.junit.Assert.assertTrue
import org.junit.Test

class DownloadCatalogTest {
    private val catalog = DownloadCatalog(Expected.text("downloads/downloads.json"))
    private val guides = GuideCatalog(Expected.text("downloads/guides.json"))
    private val languages = Expected.read("downloads/catalog.json").items

    @After
    fun useEnglish() = Texts.use(Language.English, emptyMap())

    private fun use(expected: JsonElement) = Texts.use(Language.find(expected.at("language").string)!!, (expected.at("texts") as JsonObject).mapValues { it.value.strings })

    private fun indexesOf(entries: List<DownloadEntry>): List<String> = entries.map { catalog.entries.indexOf(it).toString() }

    @Test
    fun `finds the same entries as the desktop program`() {
        val different = ArrayList<String>()
        for (expected in languages) {
            use(expected)
            for (console in expected.at("consoles").items) {
                val id = ConsoleId.valueOf(console.at("console").string)
                assertEquals(console.at("filters").strings, listOf("${com.psmultitools.core.text.t("All")} (${catalog.of(id).size})") + catalog.categoriesOf(id).map { it.label })
                for (step in console.at("found").items) {
                    val text = step.at("search").string
                    val all = indexesOf(catalog.find(id, null, text))
                    if (all != step.at("all").strings) different += "${Texts.current} $id \"$text\": ${step.at("all").strings} is $all"
                    val filter = step.at("filter").string.takeIf { it != "All" }
                    val filtered = indexesOf(catalog.find(id, filter, text))
                    if (filtered != step.at("filtered").strings) different += "${Texts.current} $id $filter \"$text\": ${step.at("filtered").strings} is $filtered"
                }
            }
            for (step in expected.at("everywhere").items) {
                val found = indexesOf(SearchWords.find(step.at("search").string, catalog::search))
                if (found != step.at("found").strings) different += "${Texts.current} \"${step.at("search").string}\": ${step.at("found").strings} is $found"
            }
        }
        assertEquals("", different.joinToString("\n"))
    }

    @Test
    fun `shows the same guides and sources`() {
        for (expected in languages.filter { it.at("sources") !is JsonNull }) {
            use(expected)
            assertEquals(expected.at("sources").strings, catalog.entries.map { it.source })
            for (console in expected.at("consoles").items) {
                val id = ConsoleId.valueOf(console.at("console").string)
                assertEquals(sectionsOf(console.at("guides")), guides.of(id, null))
                assertEquals(sectionsOf(console.at("guidesWithServer")), guides.of(id, "https://example.invalid/files/"))
            }
        }
    }

    private fun sectionsOf(expected: JsonElement): List<GuideSection> = expected.items.map { section ->
        GuideSection(section.at("Name").string, section.at("items").items.map { item -> item.items.map { if (it is JsonNull) null else it.string }.let { GuideItem(it[0]!!, it[1]!!, it[2], it[3]) } })
    }

    @Test
    fun `reads the address of the own server`() {
        assertNull(catalog.mirrorAddress)
        assertEquals("https://example.invalid/files", DownloadCatalog("[]", " https://example.invalid/files//\r\n").mirrorAddress)
        assertNull(DownloadCatalog("[]", "\n").mirrorAddress)
        assertNull(DownloadCatalog("[]", "no address").mirrorAddress)
        assertEquals("https://example.invalid/files", DownloadCatalog("[]", "https://example.invalid/files").mirrorOr(" "))
        assertEquals("http://192.168.1.2:8000", catalog.mirrorOr("http://192.168.1.2:8000"))
        assertEquals("https://example.invalid/a/b", DownloadCatalog.expandMirror("mirror:/a/b", "https://example.invalid/"))
        assertNull(DownloadCatalog.expandMirror("mirror:/a/b", null))
        assertEquals("1.1.1.1", DownloadCatalog.expandMirror("1.1.1.1", null))
        assertNull(DownloadCatalog.expandMirror(null, "https://example.invalid/"))
    }

    @Test
    fun `refuses a damaged list`() {
        for (text in listOf("", "{", "{}", "[1]", """[{"console":"PS5"}]""", """[{"console":"PS6","category":"a","title":"b","url":"c"}]""", """[{"console":"PS5","category":"a","title":null,"url":"c"}]""")) {
            assertThrows(text, IllegalArgumentException::class.java) { DownloadCatalog(text) }
        }
        assertThrows(IllegalArgumentException::class.java) { GuideCatalog("""[{"console":"PS5","title":"a"}]""") }
        val entry = DownloadCatalog("""[{"console":"vita","category":"Tools","title":"a","url":"b c"}]""").entries.single()
        assertEquals(listOf(ConsoleId.Vita, "", 0L, null), listOf(entry.console, entry.source, entry.size, entry.note))
        assertTrue(DownloadCatalog.current.entries.isEmpty() && GuideCatalog.current.entries.isEmpty())
    }
}
