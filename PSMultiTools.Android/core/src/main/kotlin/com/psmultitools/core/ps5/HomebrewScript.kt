package com.psmultitools.core.ps5

import com.psmultitools.core.io.UserException
import com.psmultitools.core.text.t

/**
 * The file homebrew.js that websrv reads for each homebrew. It is a small JavaScript program. The known values are found in the text and only
 * these places change, so code, comments and indentation stay as they are.
 */
class HomebrewScript private constructor(private var text: String) {
    /** Name in the menu. Null when the script calculates it. */
    var name: String?
        get() = menuText("mainText")?.let { decode(it) }
        set(value) = setText(menuText("mainText"), value)

    var description: String?
        get() = menuText("secondaryText")?.let { decode(it) }
        set(value) = setText(menuText("secondaryText"), value)

    /** Path of the program below the homebrew folder, for example "/emulator.elf". */
    var payload: String?
        get() = pathOf("PAYLOAD")
        set(value) = setText(pathLiteral("PAYLOAD"), value)

    /** Folder with the ROM files below the homebrew folder. */
    var romFolder: String?
        get() = pathOf("ROMDIR")
        set(value) = setText(pathLiteral("ROMDIR"), value)

    var mediaFolder: String?
        get() = pathOf("MEDIADIR")
        set(value) = setText(pathLiteral("MEDIADIR"), value)

    /** JavaScript list of the arguments without the outer brackets, for example "'-fullscreen', '-joy'". */
    var arguments: String?
        get() = constant("ARGS")?.takeIf { text[it.start] == '[' && text[it.end - 1] == ']' }?.let { text.substring(it.start + 1, it.end - 1).trim() }
        set(value) {
            if (value == null || value.trim() == arguments) return
            val place = constant("ARGS") ?: return
            check(value, t("Arguments"))
            text = text.substring(0, place.start) + "[" + value.trim() + "]" + text.substring(place.end)
        }

    /** JavaScript object with the environment variables, with its braces. */
    var environment: String?
        get() = constant("ENVVARS")?.let { text.substring(it.start, it.end) }
        set(value) {
            if (value == null || value.trim() == environment) return
            val place = constant("ENVVARS") ?: return
            val code = value.trim().ifEmpty { "{}" }
            if (code.first() != '{' || code.last() != '}') throw UserException(t("The environment variables have to be in braces, for example {HOME: '/data'}."))
            check(code, t("Environment variables"))
            text = text.substring(0, place.start) + code + text.substring(place.end)
        }

    /** File extension of the ROM pictures this script looks for. */
    val pictureExtension: String get() = if (listOf(".png'", ".png\"", ".png`").any { text.contains(it, ignoreCase = true) }) ".png" else ".jpg"

    override fun toString(): String = text

    fun toBytes(): ByteArray = text.toByteArray()

    private class Place(val start: Int, val end: Int)

    private class Word(val place: Place, val depth: Int)

    /** The value of "const NAME = value;". Values can go over several lines. */
    private fun constant(name: String): Place? {
        for (word in words()) {
            if (text.substring(word.place.start, word.place.end) !in declarations) continue
            var i = skipSpace(word.place.end)
            if (!text.startsWith(name, i) || i + name.length < text.length && isWord(text[i + name.length])) continue
            i = skipSpace(i + name.length)
            if (i >= text.length || text[i] != '=') continue
            i = skipSpace(i + 1)
            val end = endOfValue(i)
            if (end > i) return Place(i, end)
        }
        return null
    }

    /** The text behind "mainText:" or "secondaryText:". Scripts can have more menu entries inside of functions, so the one with the lowest nesting counts. */
    private fun menuText(name: String): Place? {
        var best: Place? = null
        var bestDepth = Int.MAX_VALUE
        for (word in words()) {
            if (word.depth >= bestDepth || word.place.end - word.place.start != name.length || !text.startsWith(name, word.place.start)) continue
            var i = skipSpace(word.place.end)
            if (i >= text.length || text[i] != ':') continue
            i = skipSpace(i + 1)
            if (i >= text.length || !isQuote(text[i])) continue
            val end = skipLiteral(i)
            // "text" + variable is calculated and cannot be edited as text.
            val next = skipSpace(end)
            if (next < text.length && text[next] != ',' && text[next] != '}') continue
            best = Place(i, end)
            bestDepth = word.depth
        }
        return best
    }

    /** The last text in "window.workingDir + '/roms/'". */
    private fun pathLiteral(name: String): Place? {
        val value = constant(name) ?: return null
        var last: Place? = null
        var i = value.start
        while (i < value.end) {
            if (isQuote(text[i])) {
                val end = skipLiteral(i)
                last = Place(i, end)
                i = end
            } else i++
        }
        return last
    }

    private fun pathOf(name: String): String? = pathLiteral(name)?.let { decode(it) }

    private fun setText(place: Place?, value: String?) {
        if (place == null || value == null || value == decode(place)) return
        val quote = text[place.start]
        val literal = StringBuilder().append(quote)
        for (c in value) {
            if (c == quote || c == '\\' || quote == '`' && c == '$') literal.append('\\').append(c)
            else if (c == '\n') literal.append("\\n")
            else if (c >= ' ') literal.append(c)
        }
        text = text.substring(0, place.start) + literal.append(quote) + text.substring(place.end)
    }

    private fun decode(place: Place): String {
        val result = StringBuilder()
        val end = place.end - 1
        var i = place.start + 1
        while (i < end) {
            val c = text[i++]
            if (c != '\\' || i >= end) {
                result.append(c)
                continue
            }
            when (val escaped = text[i++]) {
                'n' -> result.append('\n')
                't' -> result.append('\t')
                'r' -> Unit
                'u', 'x' -> {
                    val length = if (escaped == 'u') 4 else 2
                    val code = if (i + length <= end) codeOf(text.substring(i, i + length)) else null
                    if (code == null) result.append(escaped)
                    else {
                        result.append(code.toChar())
                        i += length
                    }
                }
                else -> result.append(escaped)
            }
        }
        return result.toString()
    }

    private fun codeOf(digits: String): Int? = if (digits.all { it in '0'..'9' || it in 'a'..'f' || it in 'A'..'F' }) digits.toInt(16) else null

    /** All words of the code with their nesting depth. Comments and texts are skipped. */
    private fun words(): Sequence<Word> = sequence {
        var depth = 0
        var i = 0
        while (i < text.length) {
            val next = skipComment(i)
            if (next > i) {
                i = next
                continue
            }
            val c = text[i]
            when {
                isQuote(c) -> i = skipLiteral(i)
                c in "{[(" -> {
                    depth++
                    i++
                }
                c in "}])" -> {
                    depth--
                    i++
                }
                !isWord(c) -> i++
                else -> {
                    val start = i
                    while (i < text.length && isWord(text[i])) i++
                    yield(Word(Place(start, i), depth))
                }
            }
        }
    }

    /** End of an expression: a semicolon or comma on the same level, or a line end where the expression is complete. */
    private fun endOfValue(start: Int): Int {
        var depth = 0
        var end = start
        var i = start
        while (i < text.length) {
            val next = skipComment(i)
            if (next > i) {
                i = next
                continue
            }
            val c = text[i]
            if (isQuote(c)) {
                i = skipLiteral(i)
                end = i
                continue
            }
            if (c in "{[(") depth++
            else if (c in "}])") {
                if (depth == 0) return end
                depth--
            } else if (depth == 0 && (c == ';' || c == ',')) return end
            else if (depth == 0 && c == '\n' && end > start) {
                val following = skipSpace(i)
                if (text[end - 1] !in "+=" && (following >= text.length || text[following] !in "+.")) return end
            }
            i++
            if (!c.isWhitespace()) end = i
        }
        return if (depth == 0) end else start
    }

    private fun skipSpace(from: Int): Int {
        var i = from
        while (i < text.length) {
            val next = skipComment(i)
            if (next > i) i = next
            else if (text[i].isWhitespace()) i++
            else break
        }
        return i
    }

    private fun skipComment(i: Int): Int = when {
        text.startsWith("//", i) -> text.indexOf('\n', i).let { if (it < 0) text.length else it }
        text.startsWith("/*", i) -> text.indexOf("*/", i + 2).let { if (it < 0) text.length else it + 2 }
        else -> i
    }

    private fun skipLiteral(start: Int): Int {
        val quote = text[start]
        var i = start + 1
        while (i < text.length) {
            if (text[i] == '\\') i++
            else if (text[i] == quote || text[i] == '\n' && quote != '`') return i + 1
            i++
        }
        return text.length
    }

    companion object {
        private val declarations = setOf("const", "let", "var")

        fun parse(text: String): HomebrewScript = HomebrewScript(text.trimStart('\uFEFF'))

        fun parse(data: ByteArray): HomebrewScript = parse(String(data, Charsets.UTF_8))

        private fun isQuote(c: Char) = c == '\'' || c == '"' || c == '`'

        private fun isWord(c: Char) = c.isLetterOrDigit() || c == '_' || c == '$'

        /** An open bracket or quotation mark would break the whole script. */
        private fun check(code: String, what: String) {
            val open = ArrayDeque<Char>()
            var i = 0
            while (i < code.length) {
                val c = code[i]
                when {
                    isQuote(c) -> {
                        var end = i + 1
                        while (end < code.length && code[end] != c) end += if (code[end] == '\\') 2 else 1
                        if (end >= code.length) throw UserException(t("{0}: A quotation mark is not closed.", what))
                        i = end
                    }
                    c in "([{" -> open.addLast(c)
                    c in ")]}" -> if (open.isEmpty() || "([{".indexOf(open.removeLast()) != ")]}".indexOf(c)) throw UserException(t("{0}: The brackets do not match.", what))
                    c == ';' -> throw UserException(t("{0}: There is a semicolon outside of a text.", what))
                }
                i++
            }
            if (open.isNotEmpty()) throw UserException(t("{0}: A bracket is not closed.", what))
        }
    }
}
