package com.psmultitools.core.files

import com.psmultitools.core.ConsoleId
import com.psmultitools.core.io.FileNames
import com.psmultitools.core.text.mark
import com.psmultitools.core.text.t

/** A placeholder for a pattern. [token] is what stands in the pattern, for example "{Title}". */
class PatternField internal constructor(val name: String, private val about: String) {
    val token: String get() = "{$name}"

    /** What it is replaced with. */
    val description: String get() = t(about)

    /** True when it needs the table with the Redump names. */
    val needsTable: Boolean get() = name == NamePattern.REDUMP

    override fun toString(): String = token
}

/** A pattern to choose from. */
class PatternPreset internal constructor(private val text: String, val pattern: String) {
    val name: String get() = t(text)

    /** True when it needs the table with the Redump names. */
    val needsTable: Boolean get() = "{${NamePattern.REDUMP}}" in pattern

    override fun toString(): String = name
}

/** The new name of a backup without extension, or the reason why there is none. */
class PatternResult internal constructor(val name: String?, val problem: String?)

/**
 * A pattern for file names such as "{Title} [{Id}]". The words of version 16 (GAMETITLE, GAMEID, REGION, EXTENSION) work too.
 * The extension always stays.
 */
object NamePattern {
    internal const val REDUMP = "Redump"
    private const val VERSION = "Version"
    private const val OPEN = "([{-_."
    private const val SEPARATORS = "-_.,"
    private val BRACKETS = setOf("()", "[]", "{}")
    private const val MAX_LENGTH = 180

    /** File systems keep up to 255 bytes for a name. The rest is for endings such as " (Track 01).bin". */
    private const val MAX_BYTES = 220

    private val token = Regex("\\{([\\p{L}\\p{Mn}\\p{Nd}\\p{Pc}]+)\\}")
    private val oldWord = Regex("(?<!\\{)(GAMETITLE|GAMEID|REGION)(?!\\})")
    private val oldExtension = Regex("\\.?EXTENSION")
    private val colon = Regex("[$BLANKS]*:[$BLANKS]+")
    private val emptyBrackets = Regex("[$BLANKS]*(\\([$BLANKS]*v?[$BLANKS]*\\)|\\[[$BLANKS]*v?[$BLANKS]*\\])[$BLANKS]*")
    private val blanks = Regex("[$BLANKS]+")

    val fields: List<PatternField> = listOf(
        PatternField("Title", mark("Title of the game")),
        PatternField("Id", mark("Title ID, for example BLES01234")),
        PatternField("Region", mark("Europe, USA, Japan, Asia, Korea or China")),
        PatternField(VERSION, mark("Version of the game")),
        PatternField("Type", mark("Game, Update or Add-on")),
        PatternField("Console", "PS3, PS4, ..."),
        PatternField("ContentId", mark("Content ID of a package")),
        PatternField("Firmware", mark("Lowest firmware")),
        PatternField(REDUMP, mark("PS3 discs: title, region and languages from the Redump database")),
        PatternField("Name", mark("Current name without extension")),
    )

    /** Patterns to choose from. The first five are those of version 16. */
    val presets: List<PatternPreset> = listOf(
        PatternPreset(mark("Title"), "{Title}"),
        PatternPreset(mark("Title [ID]"), "{Title} [{Id}]"),
        PatternPreset(mark("Title (ID)"), "{Title} ({Id})"),
        PatternPreset(mark("ID-[Title]"), "{Id}-[{Title}]"),
        PatternPreset(mark("Redump name"), "{Redump}"),
        PatternPreset(mark("Title (Region) [ID]"), "{Title} ({Region}) [{Id}]"),
        PatternPreset(mark("Title [ID] [Type] [Version]"), "{Title} [{Id}] [{Type}] [v{Version}]"),
    )

    /** The pattern for the first start. */
    val default: PatternPreset get() = presets[1]

    /** The pattern with a field in place of the characters from [start] to [end], and the position behind it. A space keeps it apart from the text in front of it. */
    fun add(pattern: String, field: PatternField, start: Int = pattern.length, end: Int = start): Pair<String, Int> {
        val before = pattern.take(start)
        val added = if (before.isEmpty() || before.last().isWhitespace() || before.last() in OPEN) field.token else " ${field.token}"
        return pattern.replaceRange(start, end, added) to start + added.length
    }

    /** The pattern without a field. Brackets around the field and separators that would stand alone disappear, too. */
    fun remove(pattern: String, field: PatternField): String {
        var text = pattern
        while (true) {
            var start = text.indexOf(field.token)
            if (start < 0) return text
            var end = start + field.token.length
            if (field.name == VERSION && text.getOrNull(start - 1) == 'v') start--
            while (start > 0 && end < text.length && (text.substring(start - 1, start) + text[end]) in BRACKETS) {
                start--
                end++
            }
            val before = text.take(start).trimEnd()
            val after = text.substring(end)
            text = when {
                before.isEmpty() -> after.trimStart { it.isWhitespace() || it in SEPARATORS }
                after.isBlank() -> before.trimEnd { it.isWhitespace() || it in SEPARATORS }
                before.last() in SEPARATORS && after.trimStart().first() == before.last() -> before.dropLast(1).trimEnd() + after
                before.length < start && !after.first().isWhitespace() -> "$before $after"
                else -> before + after
            }
        }
    }

    /** Says what is wrong with a pattern, or null. */
    fun check(pattern: String, hasTable: Boolean = RedumpTitles.current != null): String? {
        val modern = modern(pattern)
        if (modern.isBlank()) return t("Enter a pattern, for example {Title} [{Id}].")
        val used = token.findAll(modern).toList()
        used.firstOrNull { fieldOf(it) == null }?.let { return t("There is no field {0}.", it.value) }
        if (token.replace(modern, "").any { it in "{}/\\" }) return t("Use { and } only for fields. The characters / and \\ are not allowed.")
        if (used.isEmpty()) return t("The pattern needs at least one field, for example {Title}. Otherwise all names would be the same.")
        return if (!hasTable && used.any { fieldOf(it)?.needsTable == true }) t("The table with the Redump names is missing. Choose the file {0} first.", RedumpTitles.FILE_NAME) else null
    }

    /**
     * Makes the new name of a backup.
     * @param pattern A pattern without mistakes, see [check].
     * @param presentName The present name without extension.
     * @param redumpName Looks into the table with the Redump names.
     */
    fun apply(pattern: String, info: BackupInfo, presentName: String, redumpName: () -> String?): PatternResult {
        var missing: String? = null
        var hasValue = false
        var name = token.replace(modern(pattern)) { match ->
            val field = fieldOf(match) ?: return@replace match.value
            val value = when (field.name) {
                "Title" -> info.title
                "Id" -> info.id
                "Region" -> info.region
                "Version" -> info.version
                "Type" -> info.type
                "Console" -> nameOf(info.console)
                "ContentId" -> info.contentId
                "Firmware" -> info.firmware
                REDUMP -> redumpName().orEmpty()
                else -> presentName
            }
            // A name without its main part makes no sense. Other missing values only leave a gap.
            if (value.isEmpty() && missing == null && (field.name == "Title" || field.name == "Id" || field.name == "ContentId" || field.needsTable)) missing = field.name
            hasValue = hasValue || value.isNotEmpty()
            cleanValue(value)
        }
        val problem = when (missing) {
            "Title" -> info.titleProblem ?: t("It has no title.")
            "Id" -> t("It has no title ID.")
            "ContentId" -> t("It has no content ID.")
            REDUMP -> if (info.console != ConsoleId.PS3) t("Redump names are only available for PS3 discs.") else t("The Redump table has no name for {0}.", info.id)
            else -> if (hasValue) null else t("None of the fields has a value.")
        }
        if (problem != null) return PatternResult(null, problem)
        // Brackets around missing values disappear.
        do {
            val before = name
            name = emptyBrackets.replace(name, " ")
        } while (name != before)
        name = blanks.replace(name, " ").trim(' ', '-', '_', '.')
        if (name.length > MAX_LENGTH) name = cut(name, MAX_LENGTH)
        if (name.isEmpty()) return PatternResult(null, t("The new name would be empty."))
        name = FileNames.clean(name, presentName)
        while (name.toByteArray().size > MAX_BYTES) name = cut(name, name.length - 1)
        return PatternResult(name, null)
    }

    /** Translates the words of version 16 into fields. */
    fun modern(pattern: String): String = oldWord.replace(oldExtension.replace(pattern, "")) {
        when (it.value) {
            "GAMETITLE" -> "{Title}"
            "GAMEID" -> "{Id}"
            else -> "{Region}"
        }
    }

    /** The console in file names. */
    fun nameOf(console: ConsoleId): String = console.label

    private fun fieldOf(match: MatchResult): PatternField? = match.groupValues[1].let { name -> fields.firstOrNull { it.name.equals(name, ignoreCase = true) } }

    /** Characters that are not allowed in file names, replaced so that the text stays readable: "A: B" becomes "A - B". */
    private fun cleanValue(value: String): String {
        val text = colon.replace(value, " - ")
        return buildString(text.length) {
            for (c in text) {
                when (c) {
                    ':', '/', '\\', '|' -> append('-')
                    '"' -> append('\'')
                    '?', '*', '<', '>' -> Unit
                    else -> append(c)
                }
            }
        }
    }

    /** The first letters of a name. Characters of two units, for example emoji, are not cut in half. */
    private fun cut(name: String, length: Int): String = name.take(if (name[length - 1].isHighSurrogate()) length - 1 else length).trimEnd()
}
