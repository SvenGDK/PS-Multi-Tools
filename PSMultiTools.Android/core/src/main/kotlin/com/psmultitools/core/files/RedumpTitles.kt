package com.psmultitools.core.files

import com.psmultitools.core.io.StorageFile
import com.psmultitools.core.io.UserException
import com.psmultitools.core.io.readAll
import com.psmultitools.core.net.ConsoleText
import com.psmultitools.core.text.t

/** Names of PS3 discs in the form of the Redump database, "Title (Region) (En,Fr,De)", from the table [FILE_NAME]. */
class RedumpTitles(table: String) {
    private class Row(val title: String, val size: Long, val details: String)

    private val rows = HashMap<String, MutableList<Row>>()

    init {
        for (match in tableRow.findAll(table)) {
            val (details, id, name, size) = match.destructured
            var title = ConsoleText.decodeHtml(name).trim()
            if (title.endsWith(".iso", ignoreCase = true)) title = title.dropLast(4)
            if (id.isEmpty() || title.isEmpty()) continue
            var list = rows[id]
            if (list == null) {
                list = mutableListOf()
                rows[id] = list
            }
            list += Row(title, size.replace(",", "").toLongOrNull() ?: 0, details)
        }
    }

    /** Number of discs in the table. */
    val size: Int get() = rows.size

    /**
     * Name of a disc, or null when the table does not know it.
     * @param id For example BLES01017.
     * @param size Size of the image, 0 when unknown. It tells several versions of one disc apart.
     * @param version Version of the disc, for example 01.00.
     */
    fun find(id: String, size: Long = 0, version: String = ""): String? {
        val discs = rows[id.replace("-", "").uppercase()] ?: return null
        var wanted = "v" + version.trimStart('0')
        if (wanted.startsWith("v.")) wanted = "v0" + wanted.substring(1)
        val row = discs.firstOrNull { size > 0 && it.size == size } ?: discs.firstOrNull { version.isNotEmpty() && wanted in it.details } ?: discs[0]
        return row.title
    }

    companion object {
        /** Usual name of the table. */
        const val FILE_NAME = "dkeydb.html"

        private const val MAX_SIZE = 64L shl 20

        /** The table that the user has given to the app, null without one. */
        @Volatile
        var current: RedumpTitles? = null

        /** The cells are nested in this file because their end tags stand at the end of the row. */
        private val tableRow = Regex(
            "<a href=\"[^\"]*\"(?: title=\"([^\"]*)\")?>[$BLANKS]*([A-Za-z0-9]*)[$BLANKS]*</a>[$BLANKS]*(?:</td>[$BLANKS]*)?" +
                "<td>[$BLANKS]*([^<]*?)[$BLANKS]*(?:</td>[$BLANKS]*)?<td>[$BLANKS]*([0-9,]*)",
        )

        /** Reads the table. A file without any disc in it is refused. */
        fun read(file: StorageFile): RedumpTitles {
            if (file.size > MAX_SIZE) throw UserException(t("{0} is too large for this file type.", file.name))
            val titles = RedumpTitles(file.open().use { it.readAll() }.toString(Charsets.UTF_8))
            if (titles.size == 0) throw UserException(t("{0} is not a table with Redump names.", file.name))
            return titles
        }
    }
}
