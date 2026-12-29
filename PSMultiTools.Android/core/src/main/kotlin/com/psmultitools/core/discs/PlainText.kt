package com.psmultitools.core.discs

import java.nio.ByteBuffer
import java.nio.charset.CharacterCodingException
import java.nio.charset.Charset
import java.util.Locale

/** Every kind of space and line break. The separators 1C to 1F are none, they belong to the text. */
internal fun isSpace(c: Char): Boolean = (c.isWhitespace() && c !in '\u001C'..'\u001F') || c == '\u0085'

internal fun String.trimSpaces(): String = trim(::isSpace)

/** The text of UTF-8 data, null when the bytes are something else. */
internal fun decodeUtf8(data: ByteArray, start: Int = 0): String? = try {
    Charsets.UTF_8.newDecoder().decode(ByteBuffer.wrap(data, start, data.size - start)).toString()
} catch (_: CharacterCodingException) {
    null
}

/** The encodings of text files from old Windows programs. */
internal object LegacyText {
    /** The encoding of a Windows code page, null when the system does not know it. */
    fun windows(page: Int): Charset? {
        val name = when (page) {
            932 -> "windows-31j"
            936 -> "GBK"
            949 -> "EUC-KR"
            950 -> "Big5"
            else -> "windows-$page"
        }
        return try {
            Charset.forName(name)
        } catch (_: IllegalArgumentException) {
            null
        }
    }

    /** The code page that Windows uses for the language of the system. */
    fun ofSystem(locale: Locale = Locale.getDefault()): Charset? = windows(
        when (locale.language) {
            "ja" -> 932
            "zh" -> if (locale.script == "Hant" || (locale.script.isEmpty() && locale.country in setOf("TW", "HK", "MO"))) 950 else 936
            "ko" -> 949
            "th" -> 874
            "pl", "cs", "sk", "hu", "sl", "hr", "ro", "sq", "bs" -> 1250
            "ru", "uk", "be", "bg", "mk", "sr", "kk", "ky", "tt", "mn" -> 1251
            "el" -> 1253
            "tr", "az" -> 1254
            "he", "iw" -> 1255
            "ar", "fa", "ur" -> 1256
            "et", "lv", "lt" -> 1257
            "vi" -> 1258
            else -> 1252
        },
    )
}
