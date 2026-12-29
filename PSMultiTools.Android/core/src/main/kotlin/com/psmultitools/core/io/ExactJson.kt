package com.psmultitools.core.io

import com.psmultitools.core.text.Texts
import com.psmultitools.core.text.t
import kotlinx.serialization.ExperimentalSerializationApi
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.JsonUnquotedLiteral

/**
 * JSON of a console that is changed and written back. Names keep their order and numbers their digits, and the output is the same as the one of the
 * desktop program.
 */
object ExactJson {
    private const val MAX_DEPTH = 64
    private const val HEX = "0123456789ABCDEF"

    /** Reads a text. Comments and commas at the end are fine, everything else must be valid JSON. [name] is the file for the error message. */
    fun parse(text: String, name: String): JsonElement = Reader(text, name).read()

    /** Without blanks and line breaks. */
    fun write(element: JsonElement): String = StringBuilder().also { write(it, element, null, "", 0) }.toString()

    /** With one value per line. [indent] is written once for each level. */
    fun write(element: JsonElement, indent: String, newLine: String = "\n"): String = StringBuilder().also { write(it, element, indent, newLine, 0) }.toString()

    private fun write(output: StringBuilder, element: JsonElement, indent: String?, newLine: String, depth: Int) {
        fun line(depth: Int) {
            if (indent == null) return
            output.append(newLine)
            repeat(depth) { output.append(indent) }
        }
        when (element) {
            is JsonObject -> {
                output.append('{')
                element.entries.forEachIndexed { i, (name, value) ->
                    if (i > 0) output.append(',')
                    line(depth + 1)
                    writeText(output, name)
                    output.append(if (indent == null) ":" else ": ")
                    write(output, value, indent, newLine, depth + 1)
                }
                if (element.isNotEmpty()) line(depth)
                output.append('}')
            }
            is JsonArray -> {
                output.append('[')
                element.forEachIndexed { i, value ->
                    if (i > 0) output.append(',')
                    line(depth + 1)
                    write(output, value, indent, newLine, depth + 1)
                }
                if (element.isNotEmpty()) line(depth)
                output.append(']')
            }
            is JsonNull -> output.append("null")
            is JsonPrimitive -> if (element.isString) writeText(output, element.content) else output.append(element.content)
        }
    }

    private fun writeText(output: StringBuilder, text: String) {
        output.append('"')
        var i = 0
        while (i < text.length) {
            val c = text[i]
            when {
                c == '"' -> output.append("\\\"")
                c == '\\' -> output.append("\\\\")
                c == '\n' -> output.append("\\n")
                c == '\r' -> output.append("\\r")
                c == '\t' -> output.append("\\t")
                c == '\b' -> output.append("\\b")
                c == '\u000C' -> output.append("\\f")
                c in ' '..'~' -> output.append(c)
                c.isHighSurrogate() && i + 1 < text.length && text[i + 1].isLowSurrogate() -> {
                    writeCode(output, c)
                    writeCode(output, text[++i])
                }
                c.isSurrogate() -> writeCode(output, '\uFFFD')
                isPlain(c) -> output.append(c)
                else -> writeCode(output, c)
            }
            i++
        }
        output.append('"')
    }

    private fun writeCode(output: StringBuilder, c: Char) {
        output.append("\\u")
        for (shift in 12 downTo 0 step 4) output.append(HEX[c.code shr shift and 15])
    }

    /** Characters without a glyph are written as code. An older Android does not know the newest characters and writes them as code, too, which is the same text. */
    private fun isPlain(c: Char): Boolean = c != BYTE_ORDER_MARK && when (c.category) {
        CharCategory.UNASSIGNED, CharCategory.PRIVATE_USE, CharCategory.CONTROL, CharCategory.LINE_SEPARATOR, CharCategory.PARAGRAPH_SEPARATOR, CharCategory.SPACE_SEPARATOR -> false
        else -> true
    }

    private class Reader(private val text: String, private val name: String) {
        private var position = 0

        fun read(): JsonElement {
            val value = value(0)
            if (next() != END) fail()
            return value
        }

        private fun value(depth: Int): JsonElement = when (next()) {
            '{' -> group(depth + 1)
            '[' -> list(depth + 1)
            '"' -> JsonPrimitive(string())
            else -> word()
        }

        private fun group(depth: Int): JsonObject {
            if (depth > MAX_DEPTH) fail()
            position++
            val values = LinkedHashMap<String, JsonElement>()
            while (next() != '}') {
                val key = if (next() == '"') string() else fail()
                if (next() != ':') fail()
                position++
                // Nobody knows which one of two values with the same name counts for the console.
                if (values.put(key, value(depth)) != null) fail()
                if (next() == ',') position++ else if (next() != '}') fail()
            }
            position++
            return JsonObject(values)
        }

        private fun list(depth: Int): JsonArray {
            if (depth > MAX_DEPTH) fail()
            position++
            val values = ArrayList<JsonElement>()
            while (next() != ']') {
                values += value(depth)
                if (next() == ',') position++ else if (next() != ']') fail()
            }
            position++
            return JsonArray(values)
        }

        private fun string(): String {
            val result = StringBuilder()
            position++
            while (true) {
                when (val c = text.getOrElse(position) { fail() }) {
                    '"' -> {
                        position++
                        return result.toString()
                    }
                    '\\' -> {
                        position++
                        result.append(escaped())
                    }
                    else -> if (c < ' ') fail() else result.append(c)
                }
                position++
            }
        }

        private fun escaped(): Char = when (val c = text.getOrElse(position) { fail() }) {
            '"', '\\', '/' -> c
            'b' -> '\b'
            'f' -> '\u000C'
            'n' -> '\n'
            'r' -> '\r'
            't' -> '\t'
            'u' -> {
                var code = 0
                repeat(4) {
                    val digit = text.getOrElse(++position) { fail() }
                    code = code * 16 + if (digit < '\u0080') Character.digit(digit, 16).also { value -> if (value < 0) fail() } else fail()
                }
                code.toChar()
            }
            else -> fail()
        }

        @OptIn(ExperimentalSerializationApi::class)
        private fun word(): JsonElement {
            val start = position
            while (position < text.length && (text[position].let { it in 'a'..'z' || it in 'A'..'Z' || it in '0'..'9' || it == '-' || it == '+' || it == '.' })) position++
            val word = text.substring(start, position)
            return when {
                word == "null" -> JsonNull
                word == "true" || word == "false" || number.matches(word) -> JsonUnquotedLiteral(word)
                else -> {
                    position = start
                    fail()
                }
            }
        }

        /** The next character that belongs to a value. */
        private fun next(): Char {
            while (position < text.length) {
                when (text[position]) {
                    ' ', '\t', '\r', '\n' -> position++
                    '/' -> skipComment()
                    END -> fail()
                    else -> return text[position]
                }
            }
            return END
        }

        private fun skipComment() {
            position = when {
                text.startsWith("//", position) -> text.indexOf('\n', position).let { if (it < 0) text.length else it }
                text.startsWith("/*", position) -> text.indexOf("*/", position + 2).let { if (it < 0) fail() else it + 2 }
                else -> fail()
            }
        }

        private fun fail(): Nothing {
            val line = text.asSequence().take(position).count { it == '\n' } + 1
            throw FormatException(Texts.sentences(t("The data in {0} cannot be read.", name), t("Check line {0}.", line)))
        }
    }

    private const val END = '\u0000'
    private const val BYTE_ORDER_MARK = '\uFEFF'
    private val number = Regex("""-?(0|[1-9][0-9]*)(\.[0-9]+)?([eE][+-]?[0-9]+)?""")
}
