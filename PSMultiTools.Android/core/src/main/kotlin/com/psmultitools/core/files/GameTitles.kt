package com.psmultitools.core.files

import com.psmultitools.core.ConsoleId
import com.psmultitools.core.io.StorageFile
import com.psmultitools.core.io.UserException
import com.psmultitools.core.io.readAll
import com.psmultitools.core.text.t
import java.nio.ByteBuffer
import java.nio.charset.CharacterCodingException
import java.nio.charset.Charset

/** Titles of PS1 or PS2 games by their ID, from a text with lines such as "SLUS-00594;Title". The discs themselves have no title. */
class GameTitles(text: String) {
    private val titles = HashMap<String, String>()

    init {
        for (line in text.lineSequence()) {
            val cut = line.indexOf(';')
            if (cut <= 0) continue
            val key = keyOf(line.substring(0, cut))
            val title = line.substring(cut + 1).trim()
            // The first line of an ID counts.
            if (title.isNotEmpty() && key !in titles) titles[key] = title
        }
    }

    val size: Int get() = titles.size

    /** The title as it stands in the list, for example "Game [Disc1of2]". */
    fun find(id: String): String? = titles[keyOf(id)]

    companion object {
        private const val MAX_SIZE = 32L shl 20
        private val disc = Regex("[$BLANKS]*\\[Disc[$BLANKS]*([0-9]+)[$BLANKS]*of[$BLANKS]*([0-9]+)\\]", RegexOption.IGNORE_CASE)
        private val note = Regex("[$BLANKS]*\\[[^\\]]*\\]")
        private val blanks = Regex("[$BLANKS]{2,}")

        /** The list for PS1 games. Empty until the app has loaded one. */
        @Volatile
        var ps1 = GameTitles("")

        /** The list for PS2 games. */
        @Volatile
        var ps2 = GameTitles("")

        /** The title of a disc from the list of its console, null when it is not there. */
        fun find(console: ConsoleId, id: String): String? = (if (console == ConsoleId.PS2) ps2 else ps1).find(id)

        /** Reads a list. One of the known lists is UTF-8, the other uses the old Windows code page. */
        fun read(file: StorageFile): GameTitles {
            if (file.size > MAX_SIZE) throw UserException(t("{0} is too large for this file type.", file.name))
            return GameTitles(decode(file.open().use { it.readAll() }))
        }

        /** The lists write IDs in three ways: SLUS-01234, SLUS01234 and SLUS_012.34. */
        private fun keyOf(id: String): String = id.filter { it in '0'..'9' || it in 'A'..'Z' || it in 'a'..'z' }.uppercase()

        /** "Name [Disc1of2] [The Best]" becomes "Name (Disc 1 of 2)". */
        internal fun tidy(title: String): String = blanks.replace(note.replace(disc.replace(BackupInfo.marks.replace(title, ""), " (Disc $1 of $2)"), ""), " ").trim()

        /** The text of old files: UTF-8 when the bytes fit, else Windows-1252. */
        internal fun decode(data: ByteArray): String = try {
            Charsets.UTF_8.newDecoder().decode(ByteBuffer.wrap(data)).toString().removePrefix("\uFEFF")
        } catch (_: CharacterCodingException) {
            String(data, Charset.forName("windows-1252"))
        }
    }
}
