package com.psmultitools.core.library

import com.psmultitools.core.ConsoleId
import com.psmultitools.core.files.BLANKS
import com.psmultitools.core.files.GameTitles
import com.psmultitools.core.files.TitleIds
import com.psmultitools.core.io.JsonText
import com.psmultitools.core.io.Operation
import com.psmultitools.core.io.StorageFile
import com.psmultitools.core.io.StorageFolder
import com.psmultitools.core.io.quietly
import com.psmultitools.core.io.readAll
import com.psmultitools.core.io.text
import com.psmultitools.core.io.write
import com.psmultitools.core.net.ConsoleText
import com.psmultitools.core.net.Web
import com.psmultitools.core.net.WebAddress
import com.psmultitools.core.text.HtmlNode
import com.psmultitools.core.text.HtmlTree
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import java.io.IOException
import java.net.URI
import java.util.concurrent.Semaphore

/** What psxdatacenter.com knows about a game. Missing values are "". */
data class GameData(
    val title: String = "",
    val region: String = "",
    val genre: String = "",
    val developer: String = "",
    val publisher: String = "",
    val releaseDate: String = "",
    val description: String = "",
    val coverUrl: String = "",
    /** Address of the page. */
    val page: String = "",
)

/**
 * Reads the pages of psxdatacenter.com for PS1 and PS2 games. What it has found is kept.
 * @param folder A folder of the app for the found data.
 * @param read Loads a page, null when it does not exist.
 */
class PsxDataCenter(
    private val folder: StorageFolder,
    private val now: () -> Long = System::currentTimeMillis,
    private val read: (url: String, operation: Operation?) -> ByteArray? = { url, operation -> Web.bytes(url, operation) },
) {
    private val lists = Semaphore(1)

    /**
     * Data of a game, or null when the site does not know it. Fails when there is no connection.
     * @param console PS1 or PS2.
     * @param id Title ID such as SLUS-00594. The other discs of a game have the same page.
     * @param title Title for guessing the address when the list of the site is not available.
     */
    fun find(console: ConsoleId, id: String, title: String, operation: Operation? = null): GameData? {
        val key = TitleIds.normalize(id) ?: return null
        val name = "$key.json"
        (folder.find(name) as? StorageFile)?.let { known ->
            if (known.size > NOTHING.length) readKept(known)?.let { return it }
            else if (now() - known.modified in 0 until MISSING_AGE) return null
        }
        val page = findPage(console, key, title, operation)
        val data = page?.let { read(it, operation) }?.let { parse(decode(it), page) }
        // The data can be shown even when the storage is full.
        quietly { folder.write(name, (if (data == null) NOTHING else toJson(data)).toByteArray()) }
        return data
    }

    /** The entry of a PS1 or PS2 game with its data. It stays the same when the site does not know the game. */
    fun describe(entry: LibraryEntry, operation: Operation? = null): LibraryEntry =
        if (entry.console != ConsoleId.PS1 && entry.console != ConsoleId.PS2) entry else find(entry.console, entry.id, entry.title, operation)?.let(entry::with) ?: entry

    /** Address of the page of a game, null when the site does not have it. The lists of the site name it for every disc. */
    fun findPage(console: ConsoleId, id: String, title: String, operation: Operation? = null): String? {
        val key = TitleIds.normalize(id) ?: return null
        return try {
            lists.hold(operation) { readList(console, regionLetter(key), operation) }[key]
        } catch (_: IOException) {
            operation?.throwIfCancelled()
            guessPage(console, key, title)
        }
    }

    private fun readList(console: ConsoleId, region: Char, operation: Operation?): Map<String, String> {
        val list = "${region.lowercaseChar()}list"
        val address = if (console == ConsoleId.PS2) "${SITE}psx2/${list}2.html" else "$SITE$list.html"
        val name = "${console.name}-$list.txt"
        (folder.find(name) as? StorageFile)?.takeIf { now() - it.modified in 0 until LIST_AGE }?.let { known ->
            val lines = known.open().use { String(it.readAll(MAX_SIZE), Charsets.UTF_8) }.lineSequence()
            return lines.map { it.split('\t') }.filter { it.size == 2 }.associate { it[0] to it[1] }
        }
        val pages = parseList(decode(read(address, operation) ?: throw IOException("The list does not exist.")), address)
        if (pages.isEmpty()) throw IOException("The list has another form.")
        quietly { folder.write(name, pages.entries.joinToString("") { "${it.key}\t${it.value}\n" }.toByteArray()) }
        return pages
    }

    private fun readKept(file: StorageFile): GameData? {
        val json = JsonText.objectOf(file.open().use { String(it.readAll(MAX_SIZE), Charsets.UTF_8) }) ?: return null
        return GameData(
            json.text("title"), json.text("region"), json.text("genre"), json.text("developer"), json.text("publisher"), json.text("releaseDate"), json.text("description"), json.text("coverUrl"),
            json.text("page"),
        )
    }

    private fun toJson(data: GameData): String = JsonObject(
        listOf(
            "title" to data.title, "region" to data.region, "genre" to data.genre, "developer" to data.developer, "publisher" to data.publisher, "releaseDate" to data.releaseDate,
            "description" to data.description, "coverUrl" to data.coverUrl, "page" to data.page,
        ).associate { (key, value) -> key to JsonPrimitive(value) },
    ).toString()

    companion object {
        private const val SITE = "https://psxdatacenter.com/"
        private const val NOTHING = "{}"
        private const val DAY = 24L * 60 * 60 * 1000
        private const val LIST_AGE = 60 * DAY
        private const val MISSING_AGE = 14 * DAY
        private const val MAX_SIZE = 32 shl 20

        private val spaces = Regex("[$BLANKS]+")
        private val lineBreak = Regex("<br[$BLANKS]*/?>|</p>", RegexOption.IGNORE_CASE)
        private val tag = Regex("<[^>]+>")
        private val pageLink = Regex("href=\"([^\"]*games2?/[^\"]+\\.html)\"", RegexOption.IGNORE_CASE)
        private val listedId = Regex("(?<![A-Za-z0-9_])[A-Z]{4}-[0-9]{5}(?![A-Za-z0-9_])")

        /** Address of the page as the site builds it: the PS1 pages are sorted by the first letter of the title. */
        fun guessPage(console: ConsoleId, id: String, title: String): String? {
            if (console == ConsoleId.PS2) return "${SITE}psx2/games2/$id.html"
            val first = title.firstOrNull { it.isLetterOrDigit() } ?: return null
            return WebAddress.encode("${SITE}games/${regionLetter(id)}/${if (first.isDigit()) "0-9" else first.uppercaseChar()}/$id.html")
        }

        /** Address of the cover without loading the page, or null. */
        fun guessCover(console: ConsoleId, id: String, title: String): String? =
            if (console == ConsoleId.PS2) "${SITE}psx2/images2/covers/$id.jpg" else guessPage(console, id, title)?.replace("/games/", "/images/covers/")?.replace(".html", ".jpg")

        /** Reads the tables of a page. The rows are found by their labels. */
        internal fun parse(html: String, page: String): GameData {
            val nodes = HtmlTree(html).nodes
            // Some pages use a name for more than one element.
            fun below(id: String, name: String): List<HtmlNode> = nodes.filter { it.attribute("id") == id }.flatMap { it.descendants }.filter { it.name == name }
            val values = HashMap<String, String>()
            for (row in below("table4", "tr")) {
                val cells = row.children.filter { it.name == "td" }
                val label = if (cells.size >= 2) textOf(cells[0]).uppercase() else ""
                if (label.isNotEmpty() && label !in values) values[label] = textOf(cells[1])
            }
            fun value(label: String): String = values[label].orEmpty().trim(' ', '.', '/')
            val cover = below("table2", "td").filter { "sectional" in it.attribute("class") }.flatMap { it.descendants }.firstOrNull { it.name == "img" && "covers/" in it.attribute("src") }
            return GameData(
                title = value("OFFICIAL TITLE"), genre = value("GENRE / STYLE"), developer = value("DEVELOPER"), publisher = value("PUBLISHER"), releaseDate = value("DATE RELEASED"),
                region = when (value("REGION").uppercase()) {
                    "PAL" -> "Europe"
                    "NTSC-U" -> "US"
                    "NTSC-J" -> "Japan"
                    else -> ""
                },
                description = below("table16", "td").firstOrNull()?.let { paragraphsOf(it.html) }.orEmpty(),
                coverUrl = cover?.let { addressOf(page, it.attribute("src")) }.orEmpty(), page = page,
            )
        }

        /** ID and page of every disc in a list of the site. */
        internal fun parseList(html: String, address: String): Map<String, String> {
            val pages = LinkedHashMap<String, String>()
            var start = html.indexOf("<tr", ignoreCase = true)
            while (start >= 0) {
                val end = html.indexOf("</tr>", start, ignoreCase = true)
                if (end < 0) break
                val row = html.substring(start, end)
                val page = pageLink.find(row)?.let { addressOf(address, it.groupValues[1]) }
                if (page != null) for (id in listedId.findAll(tag.replace(row, " "))) if (id.value !in pages) pages[id.value] = page
                start = html.indexOf("<tr", end, ignoreCase = true)
            }
            return pages
        }

        /** Text of a page. Some pages are UTF-16, the others use UTF-8 or the old Windows code page. */
        internal fun decode(html: ByteArray): String = when {
            html.size >= 2 && html[0] == 0xFF.toByte() && html[1] == 0xFE.toByte() -> String(html, 2, html.size - 2, Charsets.UTF_16LE)
            html.size >= 2 && html[0] == 0xFE.toByte() && html[1] == 0xFF.toByte() -> String(html, 2, html.size - 2, Charsets.UTF_16BE)
            else -> GameTitles.decode(html)
        }

        /** The site knows three regions: U, P (Europe) and J with all Asian countries. */
        private fun regionLetter(id: String): Char = when (TitleIds.regionOf(id)) {
            "US" -> 'U'
            "Europe" -> 'P'
            else -> 'J'
        }

        private fun addressOf(page: String, link: String): String? = try {
            URI(WebAddress.encode(page)).resolve(WebAddress.encode(link.trim())).toString()
        } catch (_: IllegalArgumentException) {
            null
        }

        private fun textOf(node: HtmlNode): String = spaces.replace(node.text, " ").trim()

        private fun paragraphsOf(html: String): String {
            val lines = ConsoleText.decodeHtml(tag.replace(lineBreak.replace(spaces.replace(html, " "), "\n"), "")).split('\n')
            return lines.map { it.trim() }.filter { it.isNotEmpty() }.joinToString("\n\n")
        }
    }
}
