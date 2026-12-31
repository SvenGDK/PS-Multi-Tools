package com.psmultitools.core.ps5

import com.psmultitools.core.io.UserException
import com.psmultitools.core.text.t
import java.io.ByteArrayOutputStream
import java.nio.ByteBuffer
import java.nio.CharBuffer

/**
 * The file homebrew.js that websrv reads for each homebrew. It is a small JavaScript program. The known values are found in the text and only
 * these places change, so code, comments and indentation stay as they are.
 * @property text The code without the byte order mark. A byte that is not UTF-8 is a single half of a surrogate pair in it, see [textOf].
 */
class HomebrewScript private constructor(private var text: String, private val mark: String) {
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
        set(value) = setText(pathText("PAYLOAD"), value)

    /** True when nothing stands in front of the path of the program, for example "window.workingDir". See [Homebrew.contentFolder]. */
    val isPayloadComplete: Boolean get() = isComplete("PAYLOAD")

    /** Folder with the ROM files, normally below the homebrew folder. */
    var romFolder: String?
        get() = pathOf("ROMDIR")
        set(value) = setText(pathText("ROMDIR"), value)

    val isRomFolderComplete: Boolean get() = isComplete("ROMDIR")

    var mediaFolder: String?
        get() = pathOf("MEDIADIR")
        set(value) = setText(pathText("MEDIADIR"), value)

    val isMediaFolderComplete: Boolean get() = isComplete("MEDIADIR")

    /** JavaScript list of the arguments without the outer brackets, for example "'-fullscreen', '-joy'". */
    var arguments: String?
        get() = constant("ARGS")?.takeIf { text[it.start] == '[' && text[it.end - 1] == ']' }?.let { readable(text.substring(it.start + 1, it.end - 1)).trim() }
        set(value) {
            if (value == null || value.trim() == arguments) return
            val place = constant("ARGS") ?: return
            text = text.substring(0, place.start) + "[" + checked(value.trim(), t("Arguments")) + "]" + text.substring(place.end)
        }

    /** JavaScript object with the environment variables, with its braces. */
    var environment: String?
        get() = variables?.let { readable(text.substring(it.start, it.end)) }
        set(value) {
            if (value == null || value.trim() == environment) return
            val place = variables ?: return
            val code = value.trim().ifEmpty { "{}" }
            if (code.first() != '{' || code.last() != '}') throw UserException(t("The environment variables have to be in braces, for example {HOME: '/data'}."))
            text = text.substring(0, place.start) + checked(code, t("Environment variables")) + text.substring(place.end)
        }

    /** The scripts of websrv use both names. */
    private val variables: Place? get() = constant("ENVVARS") ?: constant("ENV")

    /** File extension of the ROM pictures this script looks for. */
    val pictureExtension: String get() = if (listOf(".png'", ".png\"", ".png`").any { text.contains(it, ignoreCase = true) }) ".png" else ".jpg"

    override fun toString(): String = readable(text)

    /** The content of the file. A script without changes is the same as before, byte for byte. */
    fun toBytes(): ByteArray = bytesOf(mark + text)

    private class Place(val start: Int, val end: Int)

    /** A text or a part of one, without its quotation marks. */
    private class TextPlace(val start: Int, val end: Int, val quote: Char) {
        val isEmpty: Boolean get() = start == end
    }

    /** [isName] is true at the places where an object has the names of its values. */
    private class Word(val place: Place, val depth: Int, val isName: Boolean)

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

    /**
     * The text behind "mainText:" or "secondaryText:". Scripts can have more menu entries inside of functions, so the one with the lowest nesting counts. Null when
     * all of this level are calculated, because then they cannot be edited as text.
     */
    private fun menuText(name: String): TextPlace? {
        var best: TextPlace? = null
        var bestDepth = Int.MAX_VALUE
        for (word in words()) {
            if (!word.isName || word.depth > bestDepth || word.depth == bestDepth && best != null) continue
            if (word.place.end - word.place.start != name.length || !text.startsWith(name, word.place.start)) continue
            var i = skipSpace(word.place.end)
            if (i >= text.length || text[i] != ':') continue
            i = skipSpace(i + 1)
            best = null
            bestDepth = word.depth
            if (i >= text.length || !isQuote(text[i])) continue
            val end = skipText(i)
            // "text" + variable, or code inside of the text.
            val next = skipSpace(end)
            if (next < text.length && text[next] != ',' && text[next] != '}') continue
            best = partsOf(i, end).singleOrNull()
        }
        return best
    }

    /** The last text in "window.workingDir + '/roms/'" or `${window.workingDir}/roms/`. An empty one only counts when there is no other. */
    private fun pathText(name: String): TextPlace? {
        val value = constant(name) ?: return null
        var last: TextPlace? = null
        var i = value.start
        while (i < value.end) {
            val next = skipComment(i)
            if (next > i) {
                i = next
            } else if (isQuote(text[i])) {
                val end = skipText(i)
                for (part in partsOf(i, end)) if (!part.isEmpty || last?.isEmpty != false) last = part
                i = end
            } else i++
        }
        return last
    }

    /** The parts of a text: one, or with code such as "${name}" those around it. None when the text has no end. */
    private fun partsOf(start: Int, end: Int): List<TextPlace> {
        val quote = text[start]
        if (end - start < 2 || text[end - 1] != quote) return emptyList()
        val parts = ArrayList<TextPlace>()
        var first = start + 1
        var i = first
        while (i < end - 1) {
            if (text[i] == '\\') i++
            else if (isCode(i, quote)) {
                parts += TextPlace(first, i, quote)
                first = skipCode(i)
                i = first - 1
            }
            i++
        }
        return parts + TextPlace(first, end - 1, quote)
    }

    private fun pathOf(name: String): String? = pathText(name)?.let { decode(it) }

    /** True when a path starts with its text. Only the quotation mark stands in front of it then. */
    private fun isComplete(name: String): Boolean = constant(name)?.let { it.start + 1 == pathText(name)?.start } == true

    private fun setText(place: TextPlace?, value: String?) {
        if (place == null || value == null || value == decode(place)) return
        val code = StringBuilder()
        for (c in value) {
            if (c == place.quote || c == '\\' || place.quote == '`' && c == '$') code.append('\\').append(c)
            else if (c == '\n') code.append("\\n")
            else if (c >= ' ') code.append(c)
        }
        text = text.substring(0, place.start) + code + text.substring(place.end)
    }

    private fun decode(place: TextPlace): String {
        val result = StringBuilder()
        val end = place.end
        var i = place.start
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
                    val code = readCode(i, end, escaped == 'u')
                    if (code == null) result.append(escaped)
                    else {
                        result.appendCodePoint(code.first)
                        i = code.second
                    }
                }
                else -> result.append(escaped)
            }
        }
        return readable(result.toString())
    }

    /** The character of a code such as 00e4, {1F3AE} or, with two digits, e4, and the position behind it. Null when there is none. */
    private fun readCode(start: Int, end: Int, isLong: Boolean): Pair<Int, Int>? {
        if (isLong && start < end && text[start] == '{') {
            val close = text.indexOf('}', start).takeIf { it in start until end } ?: return null
            return numberOf(start + 1, close)?.takeIf { it <= Character.MAX_CODE_POINT && it !in surrogates }?.let { it to close + 1 }
        }
        val next = start + if (isLong) 4 else 2
        val code = (if (next <= end) numberOf(start, next) else null) ?: return null
        if (code !in surrogates) return code to next
        // Two codes can stand for one character.
        val second = if (next + 6 <= end && text.startsWith("\\u", next)) numberOf(next + 2, next + 6) else null
        if (second == null || !code.toChar().isHighSurrogate() || !second.toChar().isLowSurrogate()) return UNREADABLE.code to next
        return Character.toCodePoint(code.toChar(), second.toChar()) to next + 6
    }

    private fun numberOf(start: Int, end: Int): Int? =
        text.substring(start, end).takeIf { digits -> digits.length in 1..6 && digits.all { it in '0'..'9' || it in 'a'..'f' || it in 'A'..'F' } }?.toInt(16)

    /** All words of the code with their nesting depth. Comments and texts are skipped. */
    private fun words(): Sequence<Word> = sequence {
        var depth = 0
        // The last sign that is no blank or comment.
        var before = ','
        var i = 0
        while (i < text.length) {
            val next = skipComment(i)
            if (next > i) {
                i = next
                continue
            }
            val c = text[i]
            when {
                isQuote(c) -> i = skipText(i)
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
                    yield(Word(Place(start, i), depth, before == ',' || before == '{'))
                }
            }
            if (!c.isWhitespace()) before = c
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
                i = skipText(i)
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

    /** The end of a text with its quotation marks. */
    private fun skipText(start: Int): Int {
        val quote = text[start]
        var i = start + 1
        while (i < text.length) {
            if (text[i] == '\\') i++
            else if (isCode(i, quote)) i = skipCode(i) - 1
            else if (text[i] == quote || text[i] == '\n' && quote != '`') return i + 1
            i++
        }
        return text.length
    }

    /** The end of "${code}" in a text. The code can have braces and texts itself, and these can have code again. */
    private fun skipCode(start: Int): Int {
        // What is open: a brace of the code or the quotation mark of a text.
        val open = ArrayDeque(listOf('{'))
        var i = start + 2
        while (i < text.length) {
            val c = text[i]
            val last = open.last()
            if (last == '{') {
                val next = skipComment(i)
                if (next > i) i = next - 1
                else if (c == '{' || isQuote(c)) open.addLast(c)
                else if (c == '}') {
                    open.removeLast()
                    if (open.isEmpty()) return i + 1
                }
            } else if (c == '\\') i++
            else if (isCode(i, last)) {
                open.addLast('{')
                i++
            } else if (c == last || c == '\n' && last != '`') open.removeLast()
            i++
        }
        return text.length
    }

    /** True for "${" in a text with backticks. */
    private fun isCode(i: Int, quote: Char): Boolean = quote == '`' && text.startsWith("\${", i)

    companion object {
        private val declarations = setOf("const", "let", "var")
        private const val MARK = "\uFEFF"

        /** Is shown in the place of a byte that is no text. */
        private const val UNREADABLE = '\uFFFD'

        /** The halves of the characters that need two. */
        private val surrogates = 0xD800..0xDFFF

        /** Characters that stand for the bytes from 0x80 on. */
        private val foreign = 0xDC80..0xDCFF

        fun parse(text: String): HomebrewScript = HomebrewScript(text.removePrefix(MARK), if (text.startsWith(MARK)) MARK else "")

        fun parse(data: ByteArray): HomebrewScript = parse(textOf(data))

        /** Reads UTF-8. A byte that does not belong to it becomes the second half of a surrogate pair without a first one, which no text has, so [bytesOf] finds it again. */
        private fun textOf(data: ByteArray): String {
            val decoder = Charsets.UTF_8.newDecoder()
            val input = ByteBuffer.wrap(data)
            val output = CharBuffer.allocate(data.size)
            while (true) {
                val result = decoder.decode(input, output, true)
                if (!result.isMalformed) return String(output.array(), 0, output.position())
                repeat(result.length()) { output.put((0xDC00 or (input.get().toInt() and 0xFF)).toChar()) }
            }
        }

        private fun bytesOf(text: String): ByteArray {
            val output = ByteArrayOutputStream(text.length)
            var start = 0
            for (i in text.indices) {
                if (!isForeign(text, i)) continue
                output.write(text.substring(start, i).toByteArray())
                output.write(text[i].code)
                start = i + 1
            }
            output.write(text.substring(start).toByteArray())
            return output.toByteArray()
        }

        /** The text without the characters that stand for bytes. */
        private fun readable(text: String): String = if (text.indices.none { isForeign(text, it) }) text
        else String(CharArray(text.length) { if (isForeign(text, it)) UNREADABLE else text[it] })

        /** The second half of a pair is a part of a normal character. */
        private fun isForeign(text: String, i: Int): Boolean = text[i].code in foreign && (i == 0 || !text[i - 1].isHighSurrogate())

        private fun isQuote(c: Char) = c == '\'' || c == '"' || c == '`'

        private fun isWord(c: Char) = c.isLetterOrDigit() || c == '_' || c == '$'

        /** Returns the code for the script. An open bracket or quotation mark would break the whole script. */
        private fun checked(code: String, what: String): String {
            val open = ArrayDeque<Char>()
            var isLineComment = false
            var isLongComment = false
            var i = 0
            while (i < code.length) {
                val c = code[i]
                if (c == ';') throw UserException(t("{0}: There is a semicolon outside of a text.", what))
                if (isLineComment) {
                    isLineComment = c != '\n'
                } else if (isLongComment) {
                    if (code.startsWith("*/", i)) {
                        isLongComment = false
                        i++
                    }
                } else if (code.startsWith("//", i)) {
                    isLineComment = true
                } else if (code.startsWith("/*", i)) {
                    isLongComment = true
                    i++
                } else if (isQuote(c)) {
                    i = endOfText(code, i, what)
                } else if (c in "([{") {
                    open.addLast(c)
                } else if (c in ")]}") {
                    if (open.isEmpty() || "([{".indexOf(open.removeLast()) != ")]}".indexOf(c)) throw UserException(t("{0}: The brackets do not match.", what))
                }
                i++
            }
            if (open.isNotEmpty() || isLongComment) throw UserException(t("{0}: A bracket is not closed.", what))
            // Without a new line everything that follows would be a part of the comment.
            return if (isLineComment) code + "\n" else code
        }

        /** The position of the quotation mark that ends a text. */
        private fun endOfText(code: String, start: Int, what: String): Int {
            val quote = code[start]
            var i = start + 1
            // Only texts in backticks can go over several lines.
            while (i < code.length && code[i] != quote && (code[i] != '\n' || quote == '`')) i += if (code[i] == '\\') 2 else 1
            if (i >= code.length || code[i] != quote) throw UserException(t("{0}: A quotation mark is not closed.", what))
            return i
        }
    }
}
