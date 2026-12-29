package com.psmultitools.core.downloads

import com.psmultitools.core.ConsoleId
import com.psmultitools.core.io.asText
import com.psmultitools.core.text.t

/** A link, address or value for the page with the guides. Its texts are English. */
class GuideEntry internal constructor(
    val console: ConsoleId,
    /** Heading, for example "Firmware 9.00". */
    val section: String,
    val title: String,
    val text: String = "",
    /** Page to open. */
    val url: String? = null,
    /** Value to copy, such as a DNS address. "mirror:/path" stands for a page of the own download server. */
    val value: String? = null,
)

/** One line of the page with the guides, in the language of the user. */
data class GuideItem(val title: String, val text: String, val url: String?, val value: String?)

/** Guides below one heading. */
data class GuideSection(val name: String, val items: List<GuideItem>)

/**
 * Exploit pages, host addresses and DNS values.
 * @param guides The text of guides.json. A damaged list ends in an IllegalArgumentException.
 */
class GuideCatalog(guides: String) {
    val entries: List<GuideEntry> = readList(guides).map {
        GuideEntry(consoleOf(it), it.needed("section"), it.needed("title"), it["text"].asText().orEmpty(), it["url"].asText(), it["value"].asText())
    }

    /**
     * What the page of a console shows. Pages of the download server are left out when there is no address for it.
     * @param mirror The address of the server, see [DownloadCatalog.mirrorOr].
     */
    fun of(console: ConsoleId, mirror: String?): List<GuideSection> = entries.filter { it.console == console }
        .map { t(it.section) to GuideItem(t(it.title), t(it.text), it.url, DownloadCatalog.expandMirror(it.value, mirror)) }
        .filter { (_, item) -> item.url != null || item.value != null }
        .groupBy({ it.first }, { it.second })
        .map { (name, items) -> GuideSection(name, items) }

    companion object {
        /** The list of the app. It is empty until the app has read its files. */
        @Volatile
        var current = GuideCatalog("[]")

        /** All entries of the current list. */
        val all: List<GuideEntry> get() = current.entries
    }
}
