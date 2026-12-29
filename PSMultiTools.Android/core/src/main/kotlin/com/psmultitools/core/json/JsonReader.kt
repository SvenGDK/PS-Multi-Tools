package com.psmultitools.core.json

import com.psmultitools.core.io.FormatException
import com.psmultitools.core.text.mark
import com.psmultitools.core.text.t

/** Where and why a JSON text cannot be read. Line and column start at 1, 0 means that the place is unknown. */
data class JsonProblem(val message: String, val line: Int = 0, val column: Int = 0) {
    override fun toString(): String = if (line > 0) t("Line {0}, column {1}: {2}", line, column, message) else message
}

/** Stops the reader at the first error of a text. */
internal class JsonException(val problem: JsonProblem, val position: Int) : Exception(problem.message)

internal enum class JsonToken { None, GroupStart, GroupEnd, ListStart, ListEnd, Name, Text, Number, Switch, Null }

/** What a reader accepts although it is not valid JSON. */
internal enum class JsonTolerance {
    None,
    Comments,

    /** Comments and a comma behind the last value. */
    All,
}

/** Reads a JSON text piece by piece. The places of errors are those of the desktop program. */
internal class JsonReader(private val text: String, private val tolerance: JsonTolerance) {
    var token = JsonToken.None
        private set

    /** First letter of the token. */
    var start = 0
        private set

    /** The place behind the token. Behind a name it is the place of the colon or of a blank before it. */
    var end = 0
        private set

    private var position = 0
    private val open = BooleanArray(MAX_DEPTH)
    private var depth = 0

    private val isAtEnd: Boolean get() = position >= text.length

    /** Goes to the next token. False at the end of the text. */
    fun next(): Boolean {
        skipBlanks()
        when (token) {
            JsonToken.None -> readValue()
            JsonToken.GroupStart -> if (peek() == '}') close() else readName()
            JsonToken.ListStart -> if (peek() == ']') close() else readValue()
            JsonToken.Name -> readValue()
            else -> {
                if (depth == 0) {
                    if (isAtEnd) return false
                    fail(BEHIND_END)
                }
                readNext()
            }
        }
        return true
    }

    /** The letters of a name. */
    fun name(): String = JsonValue.decode(text, start + 1, end - 1)

    /** The token as it is written in the text. */
    fun raw(): String = text.substring(start, end)

    /** What follows a value inside of a group or list. */
    private fun readNext() {
        val isGroup = open[depth - 1]
        when (peek()) {
            ',' -> {
                position++
                if (isAtEnd) fail(TOO_SHORT, position - 1)
                skipBlanks()
                val next = peek()
                if (next == (if (isGroup) '}' else ']')) {
                    if (tolerance == JsonTolerance.All) close() else fail(LAST_COMMA)
                } else if (isGroup) readName() else readValue()
            }
            '}', ']' -> close()
            else -> fail(NO_COMMA)
        }
    }

    private fun readName() {
        if (peek() != '"') fail(NO_NAME)
        readText()
        // No comment is possible between a name and its colon.
        skipSpaces()
        if (peek() != ':') fail(NO_COLON)
        position++
        token = JsonToken.Name
    }

    private fun readValue() {
        when (val c = peek()) {
            '"' -> readText()
            '{', '[' -> {
                if (depth == MAX_DEPTH) fail(TOO_DEEP)
                open[depth++] = c == '{'
                take(if (c == '{') JsonToken.GroupStart else JsonToken.ListStart, 1)
            }
            '-', in '0'..'9' -> readNumber()
            't' -> readWord("true", JsonToken.Switch)
            'f' -> readWord("false", JsonToken.Switch)
            'n' -> readWord("null", JsonToken.Null)
            else -> fail(NO_VALUE)
        }
    }

    private fun close() {
        val isGroup = peek() == '}'
        if (open[depth - 1] != isGroup) fail(WRONG_BRACKET)
        depth--
        take(if (isGroup) JsonToken.GroupEnd else JsonToken.ListEnd, 1)
    }

    private fun readWord(word: String, kind: JsonToken) {
        for (i in word.indices) if (text.getOrNull(position + i) != word[i]) fail(NO_VALUE, position + i)
        take(kind, word.length)
    }

    private fun readText() {
        var i = position + 1
        while (true) {
            val c = if (i < text.length) text[i] else fail(NO_QUOTE, i)
            when {
                c == '"' -> break
                c == '\n' || c == '\r' -> fail(NO_QUOTE, i)
                c < ' ' -> fail(CONTROL_SIGN, i)
                c == '\\' -> {
                    val sign = text.getOrNull(++i) ?: fail(NO_QUOTE, i)
                    if (sign !in "\"\\/bfnrtu") fail(BACKSLASH, i)
                    if (sign == 'u') repeat(4) {
                        val digit = text.getOrNull(++i) ?: fail(NO_QUOTE, i)
                        if (digit !in '0'..'9' && digit !in 'a'..'f' && digit !in 'A'..'F') fail(BACKSLASH, i)
                    }
                }
                c.isSurrogate() -> {
                    if (c.isLowSurrogate() || text.getOrNull(i + 1)?.isLowSurrogate() != true) fail(NOT_VALID, i)
                    i++
                }
            }
            i++
        }
        take(JsonToken.Text, i + 1 - position)
    }

    private fun readNumber() {
        var i = position
        fun digits() {
            val first = i
            while (i < text.length && text[i] in '0'..'9') i++
            if (i == first) fail(NO_NUMBER, i)
        }
        if (text[i] == '-') i++
        if (text.getOrNull(i) == '0') i++ else digits()
        if (text.getOrNull(i) == '.') {
            i++
            digits()
        }
        if (text.getOrNull(i) == 'e' || text.getOrNull(i) == 'E') {
            i++
            if (text.getOrNull(i) == '+' || text.getOrNull(i) == '-') i++
            digits()
        }
        // The end of the text is only fine for a single number.
        if (if (i < text.length) text[i] !in ",}] \n\r\t/" else depth > 0) fail(NO_NUMBER, i)
        take(JsonToken.Number, i - position)
    }

    private fun take(kind: JsonToken, length: Int) {
        token = kind
        start = position
        position += length
        end = position
    }

    /** The next letter. Fails at the end of the text. */
    private fun peek(): Char = if (isAtEnd) fail(TOO_SHORT) else text[position]

    private fun skipSpaces() {
        while (position < text.length && text[position].let { it == ' ' || it == '\n' || it == '\r' || it == '\t' }) position++
    }

    private fun skipBlanks() {
        skipSpaces()
        while (tolerance != JsonTolerance.None) {
            if (text.startsWith("/*", position)) {
                val last = text.indexOf("*/", position + 2)
                if (last < 0) fail(TOO_SHORT, text.length)
                position = last + 2
            } else if (text.startsWith("//", position)) {
                while (position < text.length && text[position] != '\n' && text[position] != '\r') position++
            } else return
            skipSpaces()
        }
    }

    private fun fail(message: String, place: Int = position): Nothing = throw errorAt(text, place, t(message))

    companion object {
        const val MAX_DEPTH = 64

        val LAST_COMMA = mark("There is a comma after the last value.")
        val NO_COMMA = mark("Unexpected character. A comma may be missing before it.")
        val NO_QUOTE = mark("A closing \" is missing before the end of the line.")
        val TOO_SHORT = mark("The file ends too early. It is damaged or incomplete.")
        val NOT_VALID = mark("The text is not valid.")
        val NO_VALUE = mark("A value is missing here, or a text has no quotes.")
        val NO_NAME = mark("The name of a key needs quotes.")
        val NO_COLON = mark("A colon is missing after the name of a key.")
        val NO_NUMBER = mark("The number has a wrong format.")
        val BACKSLASH = mark("Write \\\\ for a single \\ in a text.")
        val CONTROL_SIGN = mark("A text must not contain tabs or other control characters.")
        val WRONG_BRACKET = mark("The closing bracket does not match the opening one.")
        val BEHIND_END = mark("There is more text after the last bracket.")
        private val TOO_DEEP = mark("Too many brackets are inside each other.")

        fun errorAt(text: String, place: Int, message: String): JsonException {
            val before = text.substring(0, place)
            return JsonException(JsonProblem(message, before.count { it == '\n' } + 1, before.length - before.lastIndexOf('\n')), place)
        }
    }
}

/** A text as tree with its layout. */
internal class ParsedJson(val root: JsonNode, val style: JsonStyle)

/** Builds the tree of a text and learns its layout. */
internal class JsonParser(private val text: String, private val tolerance: JsonTolerance = JsonTolerance.None) {
    /** A group or list whose end was not read yet, with the first name that it has twice. */
    private class OpenNode(val node: JsonNode) {
        var repeated: String? = null
    }

    /** Fails with a [FormatException] that names the place of the error. */
    fun parse(): ParsedJson = try {
        read()
    } catch (error: JsonException) {
        throw FormatException(t("The text is not valid JSON. {0}", error.problem), error)
    }

    /** Fails with a [JsonException]. */
    fun read(): ParsedJson {
        val reader = JsonReader(text, tolerance)
        val style = JsonStyle.Learner(text)
        val open = ArrayDeque<OpenNode>()
        // The second place of every name that is used twice.
        val places = HashMap<String, Int>()
        var repeated: String? = null
        var root: JsonNode? = null
        var name = ""
        while (reader.next()) {
            style.read(reader)
            when (reader.token) {
                JsonToken.Name -> {
                    name = reader.name()
                    if (JsonValue.hasHalfCharacter(name)) throw JsonReader.errorAt(text, reader.start, t("The name of a key contains an incomplete character."))
                    val group = open.last()
                    if (name in group.node as JsonGroup) {
                        if (name !in places) places[name] = reader.start
                        if (group.repeated == null) group.repeated = name
                    }
                    continue
                }
                JsonToken.GroupEnd, JsonToken.ListEnd -> {
                    val group = open.removeLast()
                    if (repeated == null) repeated = group.repeated
                    continue
                }
                else -> {}
            }
            val node = when (reader.token) {
                JsonToken.GroupStart -> JsonGroup()
                JsonToken.ListStart -> JsonList()
                JsonToken.Text -> JsonValue.ofFile(reader.raw(), JsonValue.Kind.Text)
                JsonToken.Number -> JsonValue.ofFile(reader.raw(), JsonValue.Kind.Number)
                JsonToken.Switch -> JsonValue.ofFile(reader.raw(), JsonValue.Kind.Switch)
                else -> JsonValue.ofFile(reader.raw(), JsonValue.Kind.Null)
            }
            when (val parent = open.lastOrNull()?.node) {
                is JsonGroup -> parent[name] = node
                is JsonList -> parent.items.add(node)
                else -> root = node
            }
            if (node !is JsonValue) {
                open.addLast(OpenNode(node))
                style.open(node)
            }
        }
        // Errors of the form come first, because they can be the reason for a name that seems to be there twice.
        repeated?.let { throw JsonReader.errorAt(text, places.getValue(it), t("The key \"{0}\" is used twice.", it)) }
        return ParsedJson(root!!, style.finish())
    }
}
