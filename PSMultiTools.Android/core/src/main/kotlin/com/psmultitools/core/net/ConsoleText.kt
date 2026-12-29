package com.psmultitools.core.net

import java.io.ByteArrayOutputStream
import java.nio.ByteBuffer
import java.nio.charset.CharacterCodingException

/** Texts from consoles and servers: UTF-8, or the Western code page of older Windows programs. */
object ConsoleText {
    fun decode(bytes: ByteArray, offset: Int = 0, count: Int = bytes.size - offset): String = try {
        Charsets.UTF_8.newDecoder().decode(ByteBuffer.wrap(bytes, offset, count)).toString()
    } catch (_: CharacterCodingException) {
        String(bytes, offset, count, Charsets.ISO_8859_1)
    }

    /** The bytes behind an escaped path: "%20" and "+" stand for a space. */
    fun unescape(path: String): ByteArray {
        val source = path.toByteArray()
        val result = ByteArrayOutputStream(source.size)
        var i = 0
        while (i < source.size) {
            val c = source[i].toInt().toChar()
            if (c == '%' && i + 2 < source.size) {
                val high = Character.digit(source[i + 1].toInt().toChar(), 16)
                val low = Character.digit(source[i + 2].toInt().toChar(), 16)
                if (high >= 0 && low >= 0) {
                    result.write(high * 16 + low)
                    i += 3
                    continue
                }
            }
            result.write(if (c == '+') ' '.code else source[i].toInt())
            i++
        }
        return result.toByteArray()
    }

    /** Replaces the names and numbers of characters in a web page: "&amp;" and "&#38;" become "&". Unknown ones stay. */
    fun decodeHtml(text: String): String {
        if ('&' !in text) return text
        val result = StringBuilder(text.length)
        var i = 0
        while (i < text.length) {
            if (text[i] == '&') {
                // Another "&" before the semicolon means that this one is a normal character.
                val end = text.indexOfAny(charArrayOf(';', '&'), i + 1)
                if (end > i && text[end] == ';') {
                    val code = codeOf(text.substring(i + 1, end))
                    if (code != null) {
                        result.appendCodePoint(code)
                        i = end + 1
                        continue
                    }
                }
            }
            result.append(text[i++])
        }
        return result.toString()
    }

    private fun codeOf(name: String): Int? {
        if (name.length < 2 || name[0] != '#') return entities[name]
        val number = if (name[1] == 'x' || name[1] == 'X') name.substring(2).toLongOrNull(16) else name.substring(1).toLongOrNull()
        return number?.takeIf { it in 0..0xD7FF || it in 0xE000..0x10FFFF }?.toInt()
    }

    /** The names of HTML 4. The first group has one name for each character from 160 to 255. */
    private val entities: Map<String, Int> by lazy {
        val names = HashMap<String, Int>(512)
        fun add(first: Int, text: String) = text.split(' ').forEachIndexed { i, name -> if (name != "-") names[name] = first + i }
        add(
            160,
            "nbsp iexcl cent pound curren yen brvbar sect uml copy ordf laquo not shy reg macr deg plusmn sup2 sup3 acute micro para middot cedil sup1 ordm raquo frac14 frac12 frac34 iquest " +
                "Agrave Aacute Acirc Atilde Auml Aring AElig Ccedil Egrave Eacute Ecirc Euml Igrave Iacute Icirc Iuml ETH Ntilde Ograve Oacute Ocirc Otilde Ouml times Oslash Ugrave Uacute Ucirc Uuml " +
                "Yacute THORN szlig agrave aacute acirc atilde auml aring aelig ccedil egrave eacute ecirc euml igrave iacute icirc iuml eth ntilde ograve oacute ocirc otilde ouml divide oslash ugrave " +
                "uacute ucirc uuml yacute thorn yuml",
        )
        add(913, "Alpha Beta Gamma Delta Epsilon Zeta Eta Theta Iota Kappa Lambda Mu Nu Xi Omicron Pi Rho - Sigma Tau Upsilon Phi Chi Psi Omega")
        add(945, "alpha beta gamma delta epsilon zeta eta theta iota kappa lambda mu nu xi omicron pi rho sigmaf sigma tau upsilon phi chi psi omega")
        names += mapOf(
            "quot" to 34, "amp" to 38, "apos" to 39, "lt" to 60, "gt" to 62, "OElig" to 338, "oelig" to 339, "Scaron" to 352, "scaron" to 353, "Yuml" to 376, "fnof" to 402, "circ" to 710, "tilde" to 732,
            "thetasym" to 977, "upsih" to 978, "piv" to 982, "ensp" to 8194, "emsp" to 8195, "thinsp" to 8201, "zwnj" to 8204, "zwj" to 8205, "lrm" to 8206, "rlm" to 8207, "ndash" to 8211, "mdash" to 8212,
            "lsquo" to 8216, "rsquo" to 8217, "sbquo" to 8218, "ldquo" to 8220, "rdquo" to 8221, "bdquo" to 8222, "dagger" to 8224, "Dagger" to 8225, "bull" to 8226, "hellip" to 8230, "permil" to 8240,
            "prime" to 8242, "Prime" to 8243, "lsaquo" to 8249, "rsaquo" to 8250, "oline" to 8254, "frasl" to 8260, "euro" to 8364, "image" to 8465, "weierp" to 8472, "real" to 8476, "trade" to 8482,
            "alefsym" to 8501, "larr" to 8592, "uarr" to 8593, "rarr" to 8594, "darr" to 8595, "harr" to 8596, "crarr" to 8629, "lArr" to 8656, "uArr" to 8657, "rArr" to 8658, "dArr" to 8659, "hArr" to 8660,
            "forall" to 8704, "part" to 8706, "exist" to 8707, "empty" to 8709, "nabla" to 8711, "isin" to 8712, "notin" to 8713, "ni" to 8715, "prod" to 8719, "sum" to 8721, "minus" to 8722, "lowast" to 8727,
            "radic" to 8730, "prop" to 8733, "infin" to 8734, "ang" to 8736, "and" to 8743, "or" to 8744, "cap" to 8745, "cup" to 8746, "int" to 8747, "there4" to 8756, "sim" to 8764, "cong" to 8773,
            "asymp" to 8776, "ne" to 8800, "equiv" to 8801, "le" to 8804, "ge" to 8805, "sub" to 8834, "sup" to 8835, "nsub" to 8836, "sube" to 8838, "supe" to 8839, "oplus" to 8853, "otimes" to 8855,
            "perp" to 8869, "sdot" to 8901, "lceil" to 8968, "rceil" to 8969, "lfloor" to 8970, "rfloor" to 8971, "lang" to 9001, "rang" to 9002, "loz" to 9674, "spades" to 9824, "clubs" to 9827,
            "hearts" to 9829, "diams" to 9830,
        )
        names
    }
}
