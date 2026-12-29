package com.psmultitools.core.store

import com.psmultitools.core.Expected
import com.psmultitools.core.at
import com.psmultitools.core.files.value
import com.psmultitools.core.io.FormatException
import com.psmultitools.core.io.Operation
import com.psmultitools.core.io.UserException
import com.psmultitools.core.items
import com.psmultitools.core.string
import com.psmultitools.core.strings
import com.psmultitools.core.text.Language
import com.psmultitools.core.text.Texts
import com.psmultitools.core.textAt
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonPrimitive
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertSame
import org.junit.Assert.assertThrows
import org.junit.Assert.assertTrue
import org.junit.Test

/** Reads product pages of the PlayStation Store like the desktop program. The pages in this test are made up. */
class StorePageTest {
    private val expected = Expected.read("library/texts.json")
    private val pages = expected.at("store").items
    private val address = "https://example.invalid/product"

    @Test
    fun `reads the same data out of product pages`() {
        assertEquals(13, pages.size)
        for (page in pages) {
            val html = page.value("html")
            val entry = page.at("entry")
            when {
                page.value("error").isNotEmpty() -> assertEquals(page.value("error"), assertThrows(FormatException::class.java) { StorePage.parse(html, address) }.message)
                entry is JsonPrimitive -> assertNull(StorePage.parse(html, address))
                else -> {
                    // The list in the description stays here, the desktop program loses it.
                    val description = if (entry.value("Name").startsWith("Sample")) "First line\n\nSecond <b> line\nOne\nTwo" else entry.value("Description")
                    val wanted = StoreEntry(
                        entry.value("Name"), entry.value("Address"), description, entry.value("Category"), entry.value("Sku"), entry.value("Price"), entry.textAt("PictureUrl"), entry.value("Platforms"),
                        entry.value("Released"), entry.value("Publisher"), entry.value("Genres"), entry.value("Languages"),
                    )
                    assertEquals(wanted, StorePage.parse(html, address))
                }
            }
        }
    }

    @Test
    fun `knows content IDs and their stores`() {
        for (line in expected.at("contentIds").items) {
            val (id, isId, locale, page) = line.items.map { it.string }
            // A line break at the end does not belong to a content ID.
            assertEquals(id, isId == "true" && !id.endsWith("\n"), StorePage.isContentId(id))
            assertEquals(id, locale, StorePage.storeFor(id).locale)
            assertEquals(page, StorePage.addressOf(id, StorePage.storeFor(id)))
        }
        assertEquals(expected.at("stores").items.map { it.strings }, StorePage.stores.map { listOf(it.name, it.locale) })
        assertSame(StorePage.stores[1], StorePage.storeFor(" ep9000-CUSA00900_00-SAMPLE0000000001"))
        assertEquals("Game has no content ID, so it cannot be looked up in the store.", StorePage.missingContentId("Game"))
    }

    @Test
    fun `writes prices like the chosen language`() {
        val html = pages[0].value("html")
        try {
            Texts.use(Language.find("de")!!, emptyMap())
            assertEquals("19,99 EUR", StorePage.parse(html, address)?.price)
            // Digits are the same in all languages of the desktop program.
            Texts.use(Language.find("ar")!!, emptyMap())
            assertEquals("19.99 EUR", StorePage.parse(html, address)?.price)
        } finally {
            Texts.use(Language.English, emptyMap())
        }
    }

    @Test
    fun `loads the page and the picture of a product`() {
        val id = "EP9000-CUSA00900_00-SAMPLE0000000001"
        val asked = mutableListOf<String>()
        val picture = byteArrayOf(1, 2, 3)
        val store = StorePage({ url, _ -> asked += url; if ("en-gb" in url) pages[0].value("html") else if ("de-de" in url) pages[5].value("html") else null }, { url, _ -> asked += url; picture })
        val entry = store.find(id, StorePage.storeFor(id), Operation())
        assertEquals("Sample's Game\u2122", entry.name)
        assertArrayEquals(picture, store.findPicture(entry))
        assertArrayEquals(picture, store.findPicture(entry.copy(pictureUrl = "https://image.example.invalid/a.png?h=1")))
        assertEquals(
            listOf("https://store.playstation.com/en-gb/product/$id", "https://image.example.invalid/a.png?w=512", "https://image.example.invalid/a.png?h=1"), asked,
        )
        assertNull(store.findPicture(entry.copy(pictureUrl = null)))
        // A page without a product, and no page at all.
        for ((index, name) in listOf(2 to "Germany", 6 to "Japan")) {
            assertEquals("The store for $name does not sell this product. Try the store of its region.", assertThrows(UserException::class.java) { store.find(id, StorePage.stores[index]) }.message)
        }
        assertTrue(StorePage.isContentId(id))
        assertFalse(pages[0].at("entry") is JsonNull)
    }
}
