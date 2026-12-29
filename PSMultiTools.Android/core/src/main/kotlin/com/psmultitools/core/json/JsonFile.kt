package com.psmultitools.core.json

import com.psmultitools.core.io.FormatException
import com.psmultitools.core.io.StorageFile
import com.psmultitools.core.io.readAll
import com.psmultitools.core.text.t
import java.nio.ByteBuffer
import java.nio.charset.CharacterCodingException
import java.nio.charset.Charset

/** What came out of reading a text: the file, or the first problem. */
class JsonResult internal constructor(val file: JsonFile?, val problem: JsonProblem?)

/**
 * A JSON file that is edited in place: unknown keys, the order of the keys, the way numbers are written, indentation and line ends stay.
 * An unchanged file with an even layout is written back byte for byte.
 *
 * [root] is the content, changes made there end up in the saved file. [hasExtras] is true when the text has comments or a comma behind a last value.
 * Both are no valid JSON and are gone after saving.
 */
class JsonFile private constructor(val root: JsonGroup, private val style: JsonStyle, val hasExtras: Boolean) {
    fun toText(): String = style.write(root)

    /** UTF-8 without byte order mark, as the console writes it. */
    fun toBytes(): ByteArray = toText().toByteArray()

    fun save(file: StorageFile) = file.replace(toBytes())

    companion object {
        private const val MAX_SIZE = 8 shl 20

        fun load(file: StorageFile): JsonFile = read(bytesOf(file), file.name)

        /** The bytes of a file that is small enough for this type. */
        fun bytesOf(file: StorageFile): ByteArray = file.open().use {
            if (it.size > MAX_SIZE) throw FormatException(t("{0} is too large for this file type.", file.name))
            it.readAll()
        }

        /** Reads the bytes of a file. [name] is shown in error messages. */
        fun read(data: ByteArray, name: String): JsonFile {
            if (data.size > MAX_SIZE) throw FormatException(t("{0} is too large for this file type.", name))
            val result = tryParse(decode(data, name))
            return result.file ?: throw FormatException(t("{0} cannot be read. {1}", name, result.problem))
        }

        /** Reads a text and stops with a message when it is not a JSON object. */
        fun parse(text: String): JsonFile {
            val result = tryParse(text)
            return result.file ?: throw FormatException(t("The text is not valid JSON. {0}", result.problem))
        }

        /** Reads a text. Returns the first problem when it is not a JSON object. */
        fun tryParse(text: String): JsonResult {
            if (text.isBlank()) return JsonResult(null, JsonProblem(t("The file is empty.")))
            var hasExtras = false
            val parsed = try {
                JsonParser(text).read()
            } catch (_: JsonException) {
                hasExtras = true
                try {
                    JsonParser(text, JsonTolerance.All).read()
                } catch (_: JsonException) {
                    return JsonResult(null, problemOf(text))
                }
            }
            val root = parsed.root as? JsonGroup ?: return JsonResult(null, JsonProblem(t("The file has to start with { and end with }."), 1, 1))
            return JsonResult(JsonFile(root, parsed.style, hasExtras), null)
        }

        /**
         * The first error that is more than a comment. A comma before a bracket counts, because it often names the right place:
         * the bracket is the mistake then.
         */
        private fun problemOf(text: String): JsonProblem = try {
            JsonParser(text, JsonTolerance.Comments).read()
            JsonProblem(t(JsonReader.NOT_VALID))
        } catch (error: JsonException) {
            error.problem
        }

        /** The text of a file. Understands UTF-8 and UTF-16 with byte order mark and leaves out zero bytes at the end. */
        fun decode(data: ByteArray, name: String): String {
            fun startsWith(vararg mark: Int) = data.size >= mark.size && mark.indices.all { data[it] == mark[it].toByte() }
            val (charset, start) = when {
                startsWith(0xFF, 0xFE) -> Charsets.UTF_16LE to 2
                startsWith(0xFE, 0xFF) -> Charsets.UTF_16BE to 2
                startsWith(0xEF, 0xBB, 0xBF) -> Charsets.UTF_8 to 3
                else -> Charsets.UTF_8 to 0
            }
            return try {
                decode(data, start, charset).trimEnd('\u0000')
            } catch (error: CharacterCodingException) {
                throw FormatException(t("{0} is not a text file.", name), error)
            }
        }

        /** A new decoder stops at bytes that are no text, unlike the functions of String. */
        private fun decode(data: ByteArray, start: Int, charset: Charset): String = charset.newDecoder().decode(ByteBuffer.wrap(data, start, data.size - start)).toString()
    }
}
