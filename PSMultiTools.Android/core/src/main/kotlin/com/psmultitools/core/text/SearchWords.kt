package com.psmultitools.core.text

import java.text.Normalizer

/**
 * The words of a search. Most languages change the endings of words, for example "trophy" and "trophies", so a word only has to begin like
 * a word of the text. Names such as PARAM.SFO, and languages that write without spaces, are compared completely.
 */
class SearchWords private constructor(text: String, less: Int) {
    private val words: List<String>
    private val beginnings: List<String>

    init {
        val typed = wordsOf(text)
        words = typed.map(::simpleFormOf)
        beginnings = typed.map { simpleFormOf(beginningOf(it, less)) }
    }

    /** True when the text has all words. */
    fun fitIn(text: String): Boolean {
        val simple = simpleFormOf(text)
        return beginnings.all { it in simple }
    }

    /** Compares two texts that both fit. A complete word counts more than its beginning. */
    fun hitsIn(text: String): Int {
        val simple = simpleFormOf(text)
        return words.count { it in simple } + beginnings.count { it in simple }
    }

    companion object {
        private const val LEAST_LETTERS = 3
        private const val MOST_TRIES = 3

        /** Searches with shorter and shorter beginnings until something is found. Nothing is found for an empty text. */
        fun <T> find(text: String, search: (SearchWords) -> List<T>): List<T> {
            if (text.isBlank()) return emptyList()
            for (less in 0 until MOST_TRIES) search(SearchWords(text, less)).let { if (it.isNotEmpty()) return it }
            return emptyList()
        }

        private fun wordsOf(text: String): List<String> {
            val words = ArrayList<String>()
            var start = 0
            for (i in 0..text.length) {
                if (i < text.length && !text[i].isWhitespace()) continue
                if (i > start) words += text.substring(start, i)
                start = i + 1
            }
            return words
        }

        private fun beginningOf(word: String, less: Int): String {
            if (!word.all { it.isLetter() } || word.any(::isEastAsian)) return word
            val ending = when {
                word.length > 7 -> 3
                word.length == 7 -> 2
                word.length > 4 || (word.length == 4 && word.last() in '\u0400'..'\u04FF') -> 1
                else -> 0
            }
            return word.take(maxOf(LEAST_LETTERS, word.length - ending - less))
        }

        private fun isEastAsian(letter: Char): Boolean = letter in '\u1100'..'\u11FF' || letter in '\u2E80'..'\uD7FF' || letter in '\uF900'..'\uFAFF' || letter >= '\uFF00'
    }
}

/** Letters with a sign that belongs to them. Without it they would be another letter. */
private const val KEPT_LETTERS = "\u0439\u0419\u0622\u0623\u0624\u0625\u0626"

/** The first of the signs that stand for the kept letters while accents are removed. No text uses them. */
private const val PLACEHOLDER = '\uE000'

/**
 * The form of a text for the search. Upper and lower case, accents, digits of other scripts and the different forms of a Japanese letter make no difference.
 */
internal fun simpleFormOf(text: String): String {
    if (text.all { it < '\u0080' }) return text.lowercase()
    var whole = Normalizer.normalize(text, Normalizer.Form.NFKC)
    if (whole.any { it in KEPT_LETTERS }) whole = String(CharArray(whole.length) { i -> KEPT_LETTERS.indexOf(whole[i]).let { if (it < 0) whole[i] else PLACEHOLDER + it } })
    val result = StringBuilder(whole.length + 8)
    val language = Texts.current.code
    var hasKorean = false
    for (letter in Normalizer.normalize(whole, Normalizer.Form.NFKD)) {
        when (Character.getType(letter).toByte()) {
            Character.NON_SPACING_MARK, Character.FORMAT -> continue
            Character.DECIMAL_DIGIT_NUMBER -> result.append('0' + Character.digit(letter, 10))
            else -> {
                hasKorean = hasKorean || letter in '\u1100'..'\u11FF'
                appendSimple(result, letter, language)
            }
        }
    }
    // The parts of a Korean syllable become one letter again. Otherwise a syllable would be found inside of a longer one.
    return if (hasKorean) Normalizer.normalize(result, Normalizer.Form.NFC) else result.toString()
}

private fun appendSimple(result: StringBuilder, letter: Char, language: String) {
    when (val small = Character.toLowerCase(letter)) {
        '\u00E6' -> result.append("ae")
        '\u0153' -> result.append("oe")
        '\u00DF' -> result.append("ss")
        '\u00F0', '\u0111' -> result.append('d')
        '\u0127' -> result.append('h')
        '\u0131' -> result.append('i')
        '\u0142' -> result.append('l')
        '\u00F8' -> result.append('o')
        in PLACEHOLDER until PLACEHOLDER + KEPT_LETTERS.length -> result.append(arabicForm(Character.toLowerCase(KEPT_LETTERS[small - PLACEHOLDER]), language))
        in '\u30A1'..'\u30F6' -> result.append(largeKana(small - 0x60))
        in '\u3041'..'\u3096' -> result.append(largeKana(small))
        in '\u0621'..'\u06CC' -> result.append(arabicForm(small, language))
        else -> result.append(small)
    }
}

/** Arabic and Persian each write some letters in several ways and do not agree on them. */
private fun arabicForm(letter: Char, language: String): Char = when (language) {
    "ar" -> when (letter) {
        '\u0621', '\u0623', '\u0624', '\u0625', '\u0626' -> '\u0627'
        '\u0629' -> '\u062A'
        '\u0649', '\u06CC' -> '\u064A'
        else -> letter
    }
    "fa" -> when (letter) {
        '\u0623', '\u0624', '\u0625', '\u0626' -> '\u0621'
        '\u0629' -> '\u0647'
        '\u0643' -> '\u06A9'
        '\u0649', '\u064A' -> '\u06CC'
        else -> letter
    }
    else -> letter
}

/** Japanese has small forms of some letters, for example for double consonants. */
private fun largeKana(letter: Char): Char = when (letter) {
    '\u3041', '\u3043', '\u3045', '\u3047', '\u3049', '\u3063', '\u3083', '\u3085', '\u3087', '\u308E' -> letter + 1
    '\u3095' -> '\u304B'
    '\u3096' -> '\u3051'
    else -> letter
}
