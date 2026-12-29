package com.psmultitools.core.ps3

import com.psmultitools.core.discs.Neighbours
import com.psmultitools.core.discs.isSpace
import com.psmultitools.core.discs.trimSpaces
import com.psmultitools.core.io.FileNames
import com.psmultitools.core.io.StorageFile
import com.psmultitools.core.io.StorageFolder
import com.psmultitools.core.io.UserException
import com.psmultitools.core.io.readAll
import com.psmultitools.core.io.toHex
import com.psmultitools.core.text.Texts
import com.psmultitools.core.text.t

/**
 * A key that was found for a disc image.
 * @property key 32 hex characters.
 * @property source Where it comes from, for the user.
 */
class DiscKey(val key: String, val source: String)

/** One line of the key table. */
class DiscKeyEntry(val titleId: String, val name: String, val size: Long, val key: String)

/** Reads the key of a PS3 disc from a text, from .dkey and .key files and from a key table (dkeydb.html). */
object DiscKeys {
    private const val KEY_LENGTH = 32
    private const val MAX_FILE_SIZE = 4096
    private const val MAX_TABLE_SIZE = 32 shl 20

    /** The folder for key files, as ps3netsrv expects it. */
    private const val KEY_FOLDER = "REDKEY"

    private val extensions = listOf(".dkey", ".key")

    /** The key without spaces in capital letters, or null when the text is no key. */
    fun parse(text: String): String? {
        val key = text.filter { !isSpace(it) && it != '-' }
        return if (key.length == KEY_LENGTH && key.all { it in '0'..'9' || it in 'a'..'f' || it in 'A'..'F' }) key.uppercase() else null
    }

    /** Reads a .dkey file (32 hex characters as text) or a .key file (the same key as 16 bytes). */
    fun readFile(file: StorageFile): String {
        if (file.size > MAX_FILE_SIZE) throw UserException(t("{0} is too large for a key file.", file.name))
        val data = file.open().use { it.readAll() }
        if (data.size == KEY_LENGTH / 2) return data.toHex()
        val line = data.toString(Charsets.UTF_8).trimStart('\uFEFF').lineSequence().map { it.trimSpaces() }.firstOrNull { it.isNotEmpty() }
        return line?.let { parse(it) } ?: throw UserException(t("{0} has no disc key. A .dkey file starts with 32 hex characters.", file.name))
    }

    /** The key in a field of a form. */
    fun fromInput(input: String): String {
        val text = input.trimSpaces().trim('"')
        if (text.isEmpty()) throw UserException(t("Enter the disc key. It has 32 hex characters."))
        return parse(text) ?: throw UserException(t("This is not a disc key. A key has 32 characters from 0 to 9 and A to F."))
    }

    /**
     * Searches the key of an image: a key file with the same name next to it or in the folder REDKEY, as ps3netsrv expects it, then the key table.
     * Null when there is none.
     * @param near The files next to the image.
     * @param titleId Title ID from PARAM.SFO.
     * @param size Size of the complete image. Tells different releases of a game apart.
     * @param keyFolder Another folder with key files.
     * @param table The key table.
     */
    fun find(iso: StorageFile, near: Neighbours, titleId: String, size: Long, keyFolder: StorageFolder? = null, table: StorageFile? = null): DiscKey? {
        val name = FileNames.stem(SplitFiles.joinedName(iso.name))
        val names = extensions.map { name + it }
        val files = names.asSequence().map { near.find(it) } + names.asSequence().map { near.findAt("$KEY_FOLDER/$it") } + names.asSequence().map { keyFolder?.find(it) as? StorageFile }
        for (file in files.filterNotNull()) {
            try {
                return DiscKey(readFile(file), file.location)
            } catch (_: UserException) {
                // Another file may have the key.
            }
        }

        if (titleId.isEmpty() || table == null) return null
        val entries = readTable(table).filter { it.titleId.equals(titleId, ignoreCase = true) }
        val match = entries.firstOrNull { FileNames.stem(it.name).equals(name, ignoreCase = true) } ?: entries.firstOrNull { it.size == size } ?: entries.firstOrNull()
        return match?.let { DiscKey(it.key, Texts.listOf(listOf(table.name, it.name))) }
    }

    /** Lines of the key table with a valid key. */
    fun readTable(file: StorageFile): List<DiscKeyEntry> {
        val html = file.open().use { it.readAll(MAX_TABLE_SIZE) }.toString(Charsets.UTF_8)
        return tableRows(html).mapNotNull { cells ->
            val key = if (cells.size < 6) null else parse(cells.last())
            key?.let { DiscKeyEntry(cells[0].replace("-", ""), cells[1], cells[2].replace(",", "").takeIf { size -> size.all { it in '0'..'9' } }?.toLongOrNull() ?: 0, it) }
        }
    }

    /** The cells of all rows. In some versions of the table they are nested, so only the own text of each cell counts, and the text of a link in it. */
    private fun tableRows(html: String): List<List<String>> {
        val rows = mutableListOf<List<String>>()
        var cells: MutableList<StringBuilder>? = null
        // The open elements of the present row. The number is the position of a cell, -1 for other elements.
        val open = ArrayDeque<Pair<String, Int>>()
        fun endRow() {
            cells?.let { row -> rows += row.map { decode(it.toString()).trimSpaces() } }
            cells = null
            open.clear()
        }

        var position = 0
        while (position < html.length) {
            val start = html.indexOf('<', position).let { if (it < 0) html.length else it }
            val row = cells
            if (start > position && row != null) {
                val inside = open.lastOrNull { it.first != "a" }
                if (inside != null && inside.second >= 0) row[inside.second].append(html, position, start)
            }
            if (start == html.length) break
            if (html.startsWith("<!--", start)) {
                position = html.indexOf("-->", start).let { if (it < 0) html.length else it + 3 }
                continue
            }
            val end = html.indexOf('>', start).let { if (it < 0) html.length else it }
            val isEnd = html.startsWith("</", start)
            val tag = html.substring(minOf(start + if (isEnd) 2 else 1, end), end).takeWhile { it.isLetterOrDigit() }.lowercase()
            position = end + 1
            when {
                tag == "tr" -> {
                    endRow()
                    if (!isEnd) cells = mutableListOf()
                }
                tag == "table" -> endRow()
                cells == null || tag.isEmpty() || tag in emptyElements -> {}
                isEnd -> open.indexOfLast { it.first == tag }.let { found -> if (found >= 0) while (open.size > found) open.removeLast() }
                else -> {
                    if (tag == "td") cells?.add(StringBuilder())
                    open += tag to if (tag == "td") cells!!.size - 1 else -1
                }
            }
        }
        endRow()
        return rows
    }

    private val emptyElements = setOf("br", "hr", "img", "input", "wbr", "col", "meta", "link")

    /** The names of the letters from 160 to 255 in their order. */
    private const val LETTERS =
        "nbsp iexcl cent pound curren yen brvbar sect uml copy ordf laquo not shy reg macr deg plusmn sup2 sup3 acute micro para middot cedil sup1 ordm raquo frac14 frac12 frac34 iquest " +
            "Agrave Aacute Acirc Atilde Auml Aring AElig Ccedil Egrave Eacute Ecirc Euml Igrave Iacute Icirc Iuml " +
            "ETH Ntilde Ograve Oacute Ocirc Otilde Ouml times Oslash Ugrave Uacute Ucirc Uuml Yacute THORN szlig " +
            "agrave aacute acirc atilde auml aring aelig ccedil egrave eacute ecirc euml igrave iacute icirc iuml " +
            "eth ntilde ograve oacute ocirc otilde ouml divide oslash ugrave uacute ucirc uuml yacute thorn yuml"

    private val entities = LETTERS.split(' ').withIndex().associate { (i, name) -> name to (160 + i).toChar().toString() } + mapOf(
        "amp" to "&", "lt" to "<", "gt" to ">", "quot" to "\"", "apos" to "'", "ndash" to "\u2013", "mdash" to "\u2014", "lsquo" to "\u2018", "rsquo" to "\u2019", "trade" to "\u2122",
    )

    private val entity = Regex("&(#[0-9]{1,7}|#[xX][0-9a-fA-F]{1,6}|[a-zA-Z][a-zA-Z0-9]{1,7});")

    private fun decode(text: String): String = entity.replace(text) { match ->
        val name = match.groupValues[1]
        val code = when {
            name.startsWith("#x", ignoreCase = true) -> name.substring(2).toInt(16)
            name.startsWith("#") -> name.substring(1).toInt()
            else -> return@replace entities[name] ?: match.value
        }
        if (Character.isValidCodePoint(code)) String(Character.toChars(code)) else match.value
    }
}
