package com.psmultitools.core.text

/** Joins words that exclude each other: "a or b". */
fun Texts.anyOf(words: Collection<String>): String = if (words.isEmpty()) "" else words.reduce { a, b -> t("{0} or {1}", a, b) }

/** Makes a sentence of a list or a name: "a, b, c." */
fun Texts.sentence(words: String): String = words + when (current.code) {
    "ja", "zh-Hans", "zh-Hant" -> "。"
    else -> "."
}
