package com.psmultitools.core.net

import java.io.ByteArrayOutputStream
import java.net.IDN
import java.net.MalformedURLException
import java.net.URI
import java.net.URISyntaxException

/** Web addresses as lists, servers and people write them. */
object WebAddress {
    private const val ALLOWED = "-._~:/?@!$&'()*+,;="

    /** Encodes the characters that a request must not have, for example blanks and square brackets. What is encoded already stays as it is. */
    fun encode(address: String): String {
        if (address.indices.all { isAllowed(address, it) }) return address
        val result = StringBuilder(address.length + 16)
        var i = 0
        while (i < address.length) {
            if (isAllowed(address, i)) {
                result.append(address[i++])
                continue
            }
            // Two characters can stand for one letter, so they are encoded together.
            val end = if (address[i].isHighSurrogate() && i + 1 < address.length) i + 2 else i + 1
            for (byte in address.substring(i, end).toByteArray()) result.append('%').append(HEX[byte.toInt() shr 4 and 15]).append(HEX[byte.toInt() and 15])
            i = end
        }
        return result.toString()
    }

    /** The address in the form that a request needs, or null when the text is no complete address with http or https. */
    fun clean(text: String): String? {
        val address = text.trim()
        val start = address.indexOf("://")
        if (start < 0 || address.substring(0, start).lowercase() !in setOf("http", "https")) return null
        val end = address.indexOfAny(charArrayOf('/', '?', '#'), start + 3).let { if (it < 0) address.length else it }
        var server = address.substring(start + 3, end)
        try {
            if (server.any { it > '\u007F' }) server = IDN.toASCII(server)
            // The part behind # is only for browsers.
            val clean = address.substring(0, start).lowercase() + "://" + server + encode(address.substring(end).substringBefore('#'))
            return clean.takeIf { URI(it).toURL().host.isNotEmpty() }
        } catch (_: IllegalArgumentException) {
            return null
        } catch (_: URISyntaxException) {
            return null
        } catch (_: MalformedURLException) {
            return null
        }
    }

    /** The server of an address in lower case, null when the text is no address with http or https. */
    fun hostOf(text: String): String? = clean(text)?.let { URI(it).toURL().host.lowercase() }

    /** The last part of the path, "" when the address has none. */
    fun fileNameOf(address: String): String {
        val path = (clean(address) ?: return "").substringAfter("://").substringBefore('?')
        return if ('/' in path) decode(path.trimEnd('/').substringAfterLast('/', "")) else ""
    }

    /** Replaces %20 and the like by their characters. Wrong codes stay as they are. */
    fun decode(text: String): String {
        if ('%' !in text) return text
        val result = StringBuilder(text.length)
        val bytes = ByteArrayOutputStream()
        var i = 0
        while (i < text.length) {
            if (isCode(text, i)) {
                bytes.write(text.substring(i + 1, i + 3).toInt(16))
                i += 3
                continue
            }
            result.append(bytes.toString("UTF-8")).append(text[i++])
            bytes.reset()
        }
        return result.append(bytes.toString("UTF-8")).toString()
    }

    private const val HEX = "0123456789ABCDEF"

    private fun isAllowed(text: String, index: Int): Boolean = when (val c = text[index]) {
        in 'a'..'z', in 'A'..'Z', in '0'..'9' -> true
        '%' -> isCode(text, index)
        else -> c in ALLOWED
    }

    private fun isCode(text: String, index: Int): Boolean = text[index] == '%' && index + 2 < text.length && isHex(text[index + 1]) && isHex(text[index + 2])

    private fun isHex(c: Char): Boolean = c in '0'..'9' || c in 'a'..'f' || c in 'A'..'F'
}
