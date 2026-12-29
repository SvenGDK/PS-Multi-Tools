package com.psmultitools.core.library

import com.psmultitools.core.ConsoleId
import com.psmultitools.core.Expected
import com.psmultitools.core.at
import com.psmultitools.core.files.value
import com.psmultitools.core.items
import com.psmultitools.core.net.WebAddress
import com.psmultitools.core.string
import com.psmultitools.core.strings
import com.psmultitools.core.textAt
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.jsonObject
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test
import java.util.Base64

/** Names, categories and the pages of the cover sites give the same texts as in the desktop program. */
class LibraryTextsTest {
    private val expected = Expected.read("library/texts.json")

    @Test
    fun `reads titles and IDs out of file names`() {
        for (line in expected.at("names").items) {
            val (name, title, id) = line.strings
            // More endings are known here, for example the one of images for POPS.
            assertEquals(name, if (name == "Game.vcd") NameParts("Game", "") else NameParts(title, id), BackupNames.parse(name))
        }
        for (line in expected.at("discs").items) {
            val (name, title, isLater) = line.strings
            assertEquals(name, title, BackupNames.discTitle(name, "Some Folder"))
            assertEquals(name, isLater == "true", BackupNames.isLaterTrack(name))
        }
        assertEquals("IMAGE0", BackupNames.discTitle("IMAGE0.VCD"))
        assertEquals("SLES-01234", BackupNames.discId("Game (sles_012.34).bin"))
        assertNull(BackupNames.discId("BLES01234.iso"))
        assertNull(BackupNames.discId("Game.bin"))
    }

    @Test
    fun `makes versions regions and categories readable`() {
        for (line in expected.at("versions").items) assertEquals(line.strings[1], TitleTexts.version(line.strings[0]))
        for (line in expected.at("regions").items) assertEquals(line.strings[0], line.strings[1], TitleTexts.contentIdRegion(line.strings[0]))
        for (line in expected.at("ps4").items) assertEquals(line.strings[1], TitleTexts.ps4Category(line.strings[0]))
        for (line in expected.at("psp").items) assertEquals(line.strings[1], TitleTexts.pspCategory(line.strings[0]))
        for (line in expected.at("vita").items) assertEquals(line.strings[1], TitleTexts.vitaCategory(line.strings[0]))
        // Digits of other scripts are no version numbers.
        assertEquals("\u0661.\u0660\u0661", TitleTexts.version("\u0661.\u0660\u0661"))
    }

    @Test
    fun `guesses the addresses of pages and covers`() {
        for (line in expected.at("guesses").items) {
            val (id, title) = line.items.take(2).map { it.string }
            // The addresses are ready to use here, letters such as É are encoded.
            val addresses = line.items.drop(2).map { address -> if (address is JsonNull) null else WebAddress.encode(address.string) }
            val message = "$id $title"
            assertEquals(message, addresses[0], PsxDataCenter.guessPage(ConsoleId.PS1, id, title))
            assertEquals(message, addresses[1], PsxDataCenter.guessPage(ConsoleId.PS2, id, title))
            assertEquals(message, addresses[2], PsxDataCenter.guessCover(ConsoleId.PS1, id, title))
            assertEquals(message, addresses[3], PsxDataCenter.guessCover(ConsoleId.PS2, id, title))
        }
    }

    @Test
    fun `reads the pages and lists of the data site`() {
        for (page in expected.at("pages").items) {
            val data = page.at("data")
            val wanted = GameData(
                data.value("Title"), data.value("Region"), data.value("Genre"), data.value("Developer"), data.value("Publisher"), data.value("ReleaseDate"), data.value("Description"), data.value("CoverUrl"),
                data.value("Page"),
            )
            assertEquals(wanted, PsxDataCenter.parse(page.value("html"), wanted.page))
        }
        val list = expected.at("list")
        assertEquals(list.at("pages").jsonObject.map { (id, address) -> id to address.string }, PsxDataCenter.parseList(list.value("html"), "https://example.invalid/ulist.html").toList())
        for (line in expected.at("decoded").items) assertEquals(line.items[1].string, PsxDataCenter.decode(Base64.getDecoder().decode(line.items[0].string)))
    }

    @Test
    fun `finds the icon address in the page of a PS5 title`() {
        for (line in expected.at("icons").items) {
            val address = line.items[1].takeIf { it !is JsonNull }?.string
            // The desktop program leaves the names of characters in the address.
            assertEquals(line.items[0].string, address?.replace("&amp;", "&"), Ps5Covers.iconAddress(line.items[0].string))
        }
    }

    @Test
    fun `reads the values of the test`() {
        // A damaged file with expected values would let the loops above do nothing.
        assertEquals(listOf(28, 16, 17, 16, 32, 32, 32, 49, 4, 6, 12), listOf("names", "discs", "versions", "regions", "ps4", "psp", "vita", "guesses", "pages", "decoded", "icons").map { expected.at(it).items.size })
        assertNull(expected.textAt("nothing"))
    }
}
