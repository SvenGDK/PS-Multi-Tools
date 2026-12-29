package com.psmultitools.core.text

import java.nio.ByteBuffer
import java.nio.charset.CharacterCodingException
import java.nio.charset.Charset

/** Encoding and line ends of a text file, so an editor can write it back in the same form. */
class TextFormat private constructor(private val charset: Charset, private val mark: ByteArray, private val hasReturns: Boolean) {
    val name: String get() = if (charset == Charsets.ISO_8859_1) "ISO 8859-1" else charset.name()

    /** The first character that this form of text does not have, null when there is none. */
    fun missingIn(text: String): String? {
        val at = if (charset == Charsets.ISO_8859_1) text.indexOfFirst { it > '\u00FF' } else -1
        return if (at < 0) null else String(Character.toChars(text.codePointAt(at)))
    }

    fun toUtf8(): TextFormat = TextFormat(Charsets.UTF_8, ByteArray(0), hasReturns)

    fun write(text: String): ByteArray = mark + (if (hasReturns) text.replace("\n", "\r\n") else text).toByteArray(charset)

    companion object {
        /** The text of a file and its form, null when the file is no text. */
        fun read(data: ByteArray): Pair<String, TextFormat>? {
            val (charset, mark) = when {
                data.startsWith(0xEF, 0xBB, 0xBF) -> Charsets.UTF_8 to 3
                data.startsWith(0xFF, 0xFE) -> Charsets.UTF_16LE to 2
                data.startsWith(0xFE, 0xFF) -> Charsets.UTF_16BE to 2
                data.any { it == 0.toByte() } -> return null
                isUtf8(data) -> Charsets.UTF_8 to 0
                else -> Charsets.ISO_8859_1 to 0
            }
            val text = String(data, mark, data.size - mark, charset)
            // Files with both kinds of line ends keep them, because all characters stay in the text then.
            val hasReturns = "\r\n" in text && text.indices.none { (text[it] == '\n') != (it > 0 && text[it - 1] == '\r') || (text[it] == '\r' && it == text.lastIndex) }
            return (if (hasReturns) text.replace("\r\n", "\n") else text) to TextFormat(charset, data.copyOf(mark), hasReturns)
        }

        private fun ByteArray.startsWith(vararg values: Int): Boolean = size >= values.size && values.indices.all { this[it] == values[it].toByte() }

        private fun isUtf8(data: ByteArray): Boolean = try {
            Charsets.UTF_8.newDecoder().decode(ByteBuffer.wrap(data))
            true
        } catch (_: CharacterCodingException) {
            false
        }
    }
}
