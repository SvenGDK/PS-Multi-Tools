package com.psmultitools.core.ps2

import com.psmultitools.core.discs.DiscIds
import com.psmultitools.core.discs.LegacyText
import com.psmultitools.core.discs.decodeUtf8
import com.psmultitools.core.discs.isSpace
import com.psmultitools.core.discs.trimSpaces
import com.psmultitools.core.io.FileNames
import com.psmultitools.core.io.StorageFile
import com.psmultitools.core.io.UserException
import com.psmultitools.core.io.readAll
import com.psmultitools.core.text.mark
import com.psmultitools.core.text.t

/** Letters of the codes. */
enum class CodeLetters(private val text: String) {
    Unchanged(mark("Letters as they are")),
    Lower(mark("Lowercase letters")),
    Upper(mark("Uppercase letters")),
    ;

    val label: String get() = t(text)
}

/** Converts cheats between PNACH files of PCSX2 and RAW codes for Open PS2 Loader and cheat devices. */
object CheatCodes {
    private const val MAX_FILE_SIZE = 4 shl 20

    // Java, Android and .NET do not agree on what \s, \b and the point stand for, so all of them are written out.
    private const val SPACE = "[\\t\\n\\x0B\\f\\r\\u0085\\p{Z}]*"
    private const val WORD_END = "(?![\\p{L}\\p{Mn}\\p{Nd}\\p{Pc}])"

    private val tag = regex("^$SPACE(gametitle|author|comment|description)$SPACE=$SPACE([^\\n]*)\\z")
    private val pictureLine = regex("gsaspectratio=|gsinterlacemode=")
    private val patch = regex("patch$SPACE=$SPACE[0-9]$SPACE,${SPACE}EE$SPACE,$SPACE([0-9A-F]{8})$SPACE,$SPACE(extended|extends|byte|half|short|word)$SPACE,$SPACE([0-9A-F]{1,8})$WORD_END")
    private val rawCode = regex("^$SPACE([0-9A-F]{8})[ \\t:]+([0-9A-F]{8})(?![0-9A-F])([^\\n]*)\\z")
    private val knownLine = regex("^(patch|gametitle|author|comment|description|gsaspectratio|gsinterlacemode)=")

    /**
     * Turns a PNACH file into RAW codes, line by line. Titles and descriptions become comments.
     * Lines that have no RAW form, such as patches for the I/O processor, stay as they are.
     */
    fun toRaw(pnach: String, skipTitle: Boolean = false, skipBlankLines: Boolean = false, letters: CodeLetters = CodeLetters.Unchanged): String =
        lines(pnach).map { toRawLine(it, skipTitle, letters) }.filter { !skipBlankLines || !it.all(::isSpace) }.joinToString("") { it + "\n" }

    /**
     * Turns RAW codes into a PNACH file. Comments stay comments, other texts between the codes are taken as names of the cheats that follow.
     * @param raw Lines with two numbers of eight digits.
     * @param title Title of the game, written as "gametitle". Empty for none.
     * @param namesAsGroups Writes a name as "[Name]", so PCSX2 2.x shows a switch for each cheat. Otherwise it becomes a comment.
     * @param skipBlankLines Leaves out empty lines.
     * @param letters Letters of the codes.
     */
    fun toPnach(raw: String, title: String = "", namesAsGroups: Boolean = true, skipBlankLines: Boolean = false, letters: CodeLetters = CodeLetters.Upper): String {
        val titles = ArrayDeque<String>()
        val result = ArrayList<String>()
        val name = title.trimSpaces()
        if (name.isNotEmpty()) titles += "gametitle=$name"
        for (line in lines(raw)) {
            val text = line.trimSpaces()
            val code = if (text.isEmpty()) null else rawCode.find(line)?.groupValues
            when {
                text.isEmpty() -> if (!skipBlankLines) result += ""
                code != null -> {
                    val note = code[3].trimSpaces()
                    val patch = "patch=1,EE,${change(code[1], letters)},extended,${change(code[2], letters)}" + if (note.isEmpty()) "" else if (note.startsWith("//")) " $note" else " // $note"
                    // Codes that start with 9 or F switch a cheat device on. PCSX2 needs none and would report an error.
                    result += if (code[1][0] in "9Ff") "// $patch" else patch
                }
                text.startsWith("//[") && text.endsWith(']') -> result += if (namesAsGroups) text.substring(2) else text
                text.startsWith("//") -> result += text
                text[0] == '#' || text[0] == ';' -> result += "//" + text.substring(1)
                gameName(text) != null -> if (name.isEmpty()) titles.addFirst("gametitle=${gameName(text)}")
                knownLine.containsMatchIn(text) -> result += text
                else -> result += if (namesAsGroups) "[${text.trim('[', ']')}]" else "// $text"
            }
        }
        removeEmptyGroups(result)
        return (titles + result).joinToString("") { it + "\n" }
    }

    /** Number of codes in a text of either form. */
    fun count(text: String): Int = lines(text).count { patch.containsMatchIn(it) || rawCode.containsMatchIn(it) }

    /** True when a text contains PNACH patches, false when it contains RAW codes. */
    fun isPnach(text: String): Boolean = lines(text).any { patch.containsMatchIn(it) }

    /** True when more than one letter was added at once. Such a text comes from the clipboard, so its content knows the direction. */
    fun isPasted(before: String, after: String): Boolean {
        val start = before.commonPrefixWith(after).length
        val end = before.substring(start).commonSuffixWith(after.substring(start)).length
        return after.length - start - end > 1
    }

    /** File name that PCSX2 looks for: "SLUS-20062_1A2B3C4D.pnach". */
    fun pnachName(id: String, crc: Long): String = "${if (id.isEmpty()) "" else "${id}_"}${crc.toString(16).uppercase().padStart(8, '0')}.pnach"

    /**
     * Name for a file with converted cheats. The programs find their cheats by the id of the game, PCSX2 also needs the CRC of its program.
     * @param source Name of the file that the cheats come from, "" for typed text.
     * @param game Id and CRC from the disc image of the game, see [Ps2Elf.ofDisc].
     */
    fun fileName(isPnach: Boolean, source: String = "", game: Ps2Program? = null): String {
        val stem = FileNames.stem(source).ifEmpty { "cheats" }
        if (isPnach) return if (game != null) pnachName(game.id, game.crc) else "$stem.pnach"
        val id = if (game != null) game.id else DiscIds.normalize(stem).orEmpty()
        return (if (id.isEmpty()) stem else DiscIds.toBootName(id)) + ".cht"
    }

    /** Text for the number of codes in a converted text: "12 codes". */
    fun countText(text: String): String = count(text).let { if (it == 0) t("No codes found") else t(it, "{0} code", "{0} codes", it) }

    /** Text of a file in UTF-8 or in the old Windows code page. Files that are no texts with cheats are refused. */
    fun read(file: StorageFile): String {
        if (file.size > MAX_FILE_SIZE) throw UserException(t("{0} is too large for a file with cheats.", file.name))
        val data = file.open().use { it.readAll(MAX_FILE_SIZE) }
        val text = decodeUtf8(data)?.trimStart('\uFEFF') ?: String(data, LegacyText.windows(1252) ?: Charsets.ISO_8859_1)
        if ('\u0000' in text) throw UserException(t("{0} is not a text file.", file.name))
        return text
    }

    /** A group without a patch, such as the mastercode, would be a switch without function. */
    private fun removeEmptyGroups(lines: MutableList<String>) {
        var hasPatch = false
        for (i in lines.indices.reversed()) {
            val line = lines[i]
            if (line.startsWith('[')) {
                if (!hasPatch) lines[i] = "// ${line.substring(1, line.length - 1)}"
                hasPatch = false
            } else if (line.startsWith("patch=", ignoreCase = true)) {
                hasPatch = true
            }
        }
    }

    private fun toRawLine(line: String, skipTitle: Boolean, letters: CodeLetters): String {
        tag.find(line)?.let { match ->
            val value = match.groupValues[2].trimEnd(::isSpace)
            return when (match.groupValues[1].lowercase()) {
                "gametitle" -> if (skipTitle) "" else "//$value"
                "author" -> "// author: $value"
                else -> "//$value"
            }
        }
        if (pictureLine.containsMatchIn(line)) return ""
        if (line.startsWith('[')) return "//$line"
        return patch.replace(line) { match ->
            val (address, size, value) = match.destructured
            val kind = when (size.lowercase()) {
                "word" -> '2'
                "half", "short" -> '1'
                "byte" -> '0'
                else -> address[0]
            }
            "${change(kind + address.substring(1), letters)} ${change(value.padStart(8, '0'), letters)}"
        }
    }

    /** The name in the first line of a CHT file of Open PS2 Loader, for example "Name /ID SLUS_200.62" with quotation marks around it. Null for other lines. */
    private fun gameName(text: String): String? {
        if (text.length < 3 || text[0] != '"' || !text.endsWith('"')) return null
        val inside = text.substring(1, text.length - 1)
        val start = inside.trimEnd { !isSpace(it) }.trimEnd(::isSpace)
        val hasId = !isSpace(inside.last()) && start.endsWith("/ID") && start.length > 3
        return (if (hasId) start.dropLast(3) else inside).trimSpaces()
    }

    private fun change(code: String, letters: CodeLetters): String = when (letters) {
        CodeLetters.Lower -> code.lowercase()
        CodeLetters.Upper -> code.uppercase()
        CodeLetters.Unchanged -> code
    }

    /** The lines of a text. The end of the last line does not start another one. */
    private fun lines(text: String): List<String> = text.lines().let { if (it.last().isEmpty()) it.dropLast(1) else it }

    private fun regex(pattern: String) = Regex(pattern, RegexOption.IGNORE_CASE)
}
