package com.psmultitools.core.text

import java.text.Collator
import java.text.NumberFormat
import java.util.concurrent.ArrayBlockingQueue
import java.util.concurrent.ConcurrentHashMap

/**
 * Translates the texts of the app. The source code has the English ones: t("Open folder"), t("The console has the new version of {0}.", name) or, with a number,
 * t(count, "{0} file is saved.", "{0} files are saved.", count). A text without translation stays English.
 * The desktop program uses the same texts and files, see Docs/Translations.md.
 */
object Texts {
    private const val VALUE_START = '\u2068'
    private const val VALUE_END = '\u2069'
    private const val LEFT_TO_RIGHT = '\u2066'
    private const val LEFT_TO_RIGHT_MARK = '\u200E'
    private const val LINE_CAN_END = '\u200B'

    /** The first character of ".bak" or "/data" in a sentence, but not the one of "game.iso" or "BIN/CUE". */
    private val WORD_START = Regex("""(?<![\p{L}\p{N}./\u200E\u2066-\u2069])[./](?=[A-Za-z0-9])""")

    /** Shorter words stay in one piece. */
    private const val LONG_WORD = 12
    private const val PART_OF_WORD = 4

    /** Stands between the explanation of a text and the text itself, as in the files with the translations. */
    internal const val EXPLANATION_END = '\u0004'

    private class State(val language: Language, val translations: Map<String, List<String>>)

    @Volatile
    private var state = State(Language.English, emptyMap())

    /** The English words of the last translated texts, and the order in which they came. */
    private val known = ConcurrentHashMap<String, () -> String>()
    private val order = ArrayBlockingQueue<String>(500)

    /** The language of all texts. */
    val current: Language get() = state.language

    /** Switches the texts. The translations have the English text as key and one entry for each plural form. */
    fun use(language: Language, translations: Map<String, List<String>>) {
        state = State(language, translations)
    }

    internal fun translate(text: String, values: Array<out Any?>): String {
        val now = state
        val english = text.substringAfter(EXPLANATION_END)
        val translation = now.translations[text]?.first() ?: return if (values.isEmpty()) english else fill(english, false, values)
        return remember(if (values.isEmpty()) translation else fill(translation, now.language.isRightToLeft, values)) { fillInEnglish(english, values) }
    }

    internal fun translate(count: Long, one: String, other: String, values: Array<out Any?>): String {
        val now = state
        val english = if (count == 1L) one else other
        // The number itself is a quantity, so it gets separators between its thousands.
        val shown = if (count < 1000) values else Array(values.size) { i -> values[i].let { if (it is Number && it.toLong() == count) number(count) else it } }
        val forms = now.translations[one] ?: return fill(english, false, shown)
        return remember(fill(forms[minOf(now.language.plural(Math.abs(count)), forms.size - 1)], now.language.isRightToLeft, shown)) { fillInEnglish(english, shown) }
    }

    /** The English words of a text that was translated a short time ago. The log file is for the people who look for a fault. */
    fun inEnglish(text: String): String = known[text]?.invoke() ?: text

    private fun fillInEnglish(text: String, values: Array<out Any?>): String =
        if (values.isEmpty()) text else fill(text, false, Array(values.size) { i -> values[i].let { if (it is String) inEnglish(it) else it } })

    private fun remember(translated: String, english: () -> String): String {
        if (translated.isEmpty() || known.putIfAbsent(translated, english) != null) return translated
        while (!order.offer(translated)) order.poll()?.let(known::remove)
        return translated
    }

    private fun join(separator: String, englishSeparator: String, parts: List<String>): String {
        if (parts.size < 2) return parts.firstOrNull().orEmpty()
        // Next to words of a language that runs from right to left, "5.00 MB" would lose its order.
        val text = parts.joinToString(separator, transform = ::inOrder)
        return if (state.language == Language.English) text else remember(text) { parts.joinToString(englishSeparator, transform = ::inEnglish) }
    }

    private fun fill(text: String, isRightToLeft: Boolean, values: Array<out Any?>): String {
        val result = StringBuilder(text.length + 32)
        var i = 0
        while (i < text.length) {
            val c = text[i]
            if (c == '{') {
                val end = text.indexOf('}', i)
                val index = if (end > i + 1) text.substring(i + 1, end).toIntOrNull() else null
                if (index != null && index < values.size) {
                    val value = values[index]?.toString().orEmpty()
                    // The two marks keep the order of a value, for example a path, inside of a text that runs from right to left.
                    if (isRightToLeft && value.isNotEmpty()) result.append(VALUE_START).append(value).append(VALUE_END) else result.append(value)
                    i = end + 1
                    continue
                }
            }
            result.append(c)
            // Two braces stand for one.
            if ((c == '{' || c == '}') && i + 1 < text.length && text[i + 1] == c) i++
            i++
        }
        return result.toString()
    }

    /**
     * Keeps the order of a value on a page that runs from right to left: "5.00 MB" would become "MB 5.00" there, "Game [SLES-01234]" would lose its last bracket,
     * and ".bak" in a sentence would become "bak.".
     * Texts that look right without help stay as they are, so copied names and IDs have no hidden characters.
     */
    fun inOrder(text: String): String = when {
        !state.language.isRightToLeft || text.isEmpty() -> text
        '\n' in text -> text.split('\n').joinToString("\n", transform = ::lineInOrder)
        else -> lineInOrder(text)
    }

    private fun lineInOrder(line: String): String {
        if (line.isEmpty() || (line.first() == LEFT_TO_RIGHT && line.last() == VALUE_END)) return line
        val runs = line.mapTo(HashSet()) { Character.getDirectionality(it) }
        val isReversed = Character.DIRECTIONALITY_RIGHT_TO_LEFT in runs || Character.DIRECTIONALITY_RIGHT_TO_LEFT_ARABIC in runs
        return when {
            isReversed -> line.replace(WORD_START) { "$LEFT_TO_RIGHT_MARK${it.value}" }
            Character.DIRECTIONALITY_LEFT_TO_RIGHT !in runs || (line.first().isLetter() && line.last().isLetterOrDigit()) -> line
            else -> "$LEFT_TO_RIGHT$line$VALUE_END"
        }
    }

    /** Takes out the hidden marks that keep the order of values. Texts from the clipboard can have them. */
    fun withoutMarks(text: String): String = if (text.any(::isMark)) text.filterNot(::isMark) else text

    private fun isMark(c: Char) = c in LEFT_TO_RIGHT..VALUE_END || c == LEFT_TO_RIGHT_MARK

    /**
     * Lets a line end after the hyphens of long words. Android does not do that by itself, so "manifest.json-Editor" would fall apart at any letter where the space is narrow.
     * The result has hidden characters and is only for the screen.
     */
    fun withBreaks(text: String): String {
        if ('-' !in text) return text
        val result = StringBuilder(text.length + 4)
        var start = 0
        while (start < text.length) {
            var end = start
            while (end < text.length && !text[end].isWhitespace()) end++
            for (i in start until end) {
                result.append(text[i])
                val isBreak = text[i] == '-' && end - start >= LONG_WORD && i - start >= PART_OF_WORD && end - i > PART_OF_WORD && text[i + 1].isLetter()
                if (isBreak) result.append(LINE_CAN_END)
            }
            if (end < text.length) result.append(text[end])
            start = end + 1
        }
        return result.toString()
    }

    /** Joins words to a list and leaves out empty ones: "a, b, c". */
    fun listOf(words: Iterable<String?>): String = join(state.language.listSeparator, ", ", words.filterNot { it.isNullOrEmpty() }.map { it!! })

    /** The first words of a long list: "a, b, c and 5 more". */
    fun firstOf(words: Collection<String>, most: Int = 4): String =
        if (words.size <= most) listOf(words) else t("{0} and {1} more", listOf(words.take(most - 1)), words.size - most + 1)

    /** Joins complete sentences and leaves out empty ones. */
    fun sentences(vararg sentences: String?): String = join(state.language.sentenceSeparator, " ", sentences.filterNot { it.isNullOrEmpty() }.map { it!! })

    /** Puts a title in front of a text: "Title: text". */
    fun titled(title: String, text: String): String = join(state.language.titleSeparator, ": ", listOf<String>(title, text))

    /** A number with separators between thousands. Arabic and Persian use the digits 0 to 9, too, like the desktop program. */
    fun number(value: Long): String = NumberFormat.getIntegerInstance(if (state.language.isRightToLeft) java.util.Locale.US else state.language.locale).format(value)

    /** Compares two names as people sort them. */
    fun collator(): Comparator<String> = Collator.getInstance(state.language.locale).let { collator -> Comparator { a, b -> collator.compare(a, b) } }
}

/** Translates a text. {0}, {1} and so on stand for the values. */
fun t(text: String, vararg values: Any?): String = if (text.isEmpty()) text else Texts.translate(text, values)

/** Translates a text that depends on a number. Both texts need the same values in the same order. */
fun t(count: Long, one: String, other: String, vararg values: Any?): String = Texts.translate(count, one, other, values)

fun t(count: Int, one: String, other: String, vararg values: Any?): String = Texts.translate(count.toLong(), one, other, values)

/** Marks a text that is translated later, where it is shown: t(variable). */
fun mark(text: String): String = text

/** Marks a word that has more than one meaning. The explanation tells the translators which one is meant. The result is only good for t(variable). */
fun mark(explanation: String, text: String): String = explanation + Texts.EXPLANATION_END + text
