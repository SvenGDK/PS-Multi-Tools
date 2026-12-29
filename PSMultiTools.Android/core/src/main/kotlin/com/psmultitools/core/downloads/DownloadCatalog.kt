package com.psmultitools.core.downloads

import com.psmultitools.core.ConsoleId
import com.psmultitools.core.io.JsonText
import com.psmultitools.core.io.asText
import com.psmultitools.core.io.long
import com.psmultitools.core.net.WebAddress
import com.psmultitools.core.text.SearchWords
import com.psmultitools.core.text.t
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonObject

/** One file of the download list. Category, title and note are English. They are translated where they are shown. */
class DownloadEntry internal constructor(
    val console: ConsoleId,
    /** Filter, for example "Homebrew" or "Firmware". */
    val category: String,
    val title: String,
    val author: String = "",
    val version: String = "",
    /** Web address, "mirror:/path" for the own download server or "sony:console:type" for the newest official firmware. */
    val url: String,
    /** GitHub repository "owner/name". With [asset] the newest release is looked up before the download. */
    val repo: String? = null,
    /** Name of the file in a release. * stands for any text. */
    val asset: String? = null,
    /** Home page of the project. */
    val page: String? = null,
    /** Hint about the file. */
    val note: String? = null,
    /** "Windows", "Linux" or "macOS" for programs that run on a computer. */
    val system: String? = null,
    /** Size in bytes, 0 when it is not known. */
    val size: Long = 0,
    /** Own file name, needed for firmware files that all have the same name. */
    val fileName: String? = null,
) {
    val isMirror: Boolean get() = url.startsWith(DownloadCatalog.MIRROR)

    val isFirmwareFeed: Boolean get() = url.startsWith("sony:")

    /** Where the file comes from, as shown in the list. */
    val source: String
        get() = when {
            isMirror -> t("Mirror")
            isFirmwareFeed -> "Sony"
            else -> when (val host = WebAddress.hostOf(url)) {
                "github.com", "raw.githubusercontent.com" -> "GitHub"
                "buildbot.libretro.com" -> "RetroArch"
                else -> host.orEmpty()
            }
        }

    /** True when the entry has all words. The search knows the English words, too. */
    fun fits(words: SearchWords): Boolean = words.fitIn(listOfNotNull(t(title), title, author, version, t(category), category, note?.let { t(it) }, system).joinToString(" "))

    override fun toString(): String = title
}

/** A filter of the download list with the number of its entries. */
data class DownloadCategory(val name: String, val count: Int) {
    val label: String get() = "${t(name)} ($count)"
}

/**
 * The download list that is part of the app.
 * @param downloads The text of downloads.json. A damaged list ends in an IllegalArgumentException.
 * @param mirror The text of mirror.txt with the address of the server for files without an official source. It is not part of the public source code, so it can be missing.
 */
class DownloadCatalog(downloads: String, mirror: String? = null) {
    val entries: List<DownloadEntry> = readList(downloads).map {
        DownloadEntry(
            console = consoleOf(it),
            category = it.needed("category"),
            title = it.needed("title"),
            author = it["author"].asText().orEmpty(),
            version = it["version"].asText().orEmpty(),
            url = it.needed("url"),
            repo = it["repo"].asText(),
            asset = it["asset"].asText(),
            page = it["page"].asText(),
            note = it["note"].asText(),
            system = it["system"].asText(),
            size = it.long("size") ?: 0,
            fileName = it["fileName"].asText(),
        )
    }

    /** Address of the download server of this version, null when it has none. */
    val mirrorAddress: String? = mirror?.trim()?.trimEnd('/')?.takeIf { WebAddress.hostOf(it) != null }

    fun of(console: ConsoleId): List<DownloadEntry> = entries.filter { it.console == console }

    /** The filters of a console in the order of the list. */
    fun categoriesOf(console: ConsoleId): List<DownloadCategory> = of(console).groupingBy { it.category }.eachCount().map { (name, count) -> DownloadCategory(name, count) }

    /**
     * The entries of a console that the page shows.
     * @param category Name of a filter, null for all entries.
     * @param text Words that the user has typed.
     */
    fun find(console: ConsoleId, category: String? = null, text: String = ""): List<DownloadEntry> {
        val wanted = of(console).filter { category == null || it.category == category }
        return if (text.isBlank()) wanted else SearchWords.find(text) { words -> wanted.filter { it.fits(words) } }
    }

    /** Entries of all consoles, for the search of the app. */
    fun search(words: SearchWords): List<DownloadEntry> = entries.filter { words.fitIn("${t(it.title)} ${it.title} ${it.author} ${t(it.category)} ${it.category} ${it.version} ${it.console.name}") }

    /** The server to use: the own one of the settings, else the one of this version. */
    fun mirrorOr(own: String): String? = own.trim().ifEmpty { null } ?: mirrorAddress

    companion object {
        internal const val MIRROR = "mirror:"

        /** The list of the app. It is empty until the app has read its files. */
        @Volatile
        var current = DownloadCatalog("[]")

        /** Replaces "mirror:" by the address of the server. Null when there is no address. */
        fun expandMirror(text: String?, mirror: String?): String? = when {
            text == null || !text.startsWith(MIRROR) -> text
            mirror == null -> null
            else -> mirror.trimEnd('/') + text.substring(MIRROR.length)
        }
    }
}

internal fun readList(text: String): List<JsonObject> {
    val entries = JsonText.parse(text) as? JsonArray
    if (entries == null || entries.any { it !is JsonObject }) throw IllegalArgumentException("The list is damaged.")
    return entries.map { it as JsonObject }
}

internal fun JsonObject.needed(key: String): String = this[key].asText() ?: throw IllegalArgumentException("An entry has no $key.")

internal fun consoleOf(entry: JsonObject): ConsoleId {
    val name = entry.needed("console")
    return ConsoleId.entries.firstOrNull { it.name.equals(name, ignoreCase = true) } ?: throw IllegalArgumentException("The console $name is not known.")
}
