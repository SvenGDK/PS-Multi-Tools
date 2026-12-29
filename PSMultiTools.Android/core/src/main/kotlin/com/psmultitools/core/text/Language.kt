package com.psmultitools.core.text

import java.util.Locale

/** A language of the user interface. Its texts are in the folder Translations of the repository, which the desktop program uses, too. */
class Language private constructor(
    /** Name of the file with the texts, for example "pt-BR". */
    val code: String,
    /** The language in its own words. */
    val name: String,
    region: String,
    /** Gives the form for a number. */
    internal val plural: (Long) -> Int,
    /** The language with the texts that are missing in this one, for example the ones that are the same in Spain and Latin America. */
    val parent: String? = null,
) {
    val isRightToLeft: Boolean get() = code == "ar" || code == "fa"

    /** Formats for numbers and dates. */
    val locale: Locale = Locale.forLanguageTag(region)

    internal val listSeparator: String
        get() = when (code) { "ar", "fa" -> "، "; "ja", "zh-Hans", "zh-Hant" -> "、"; else -> ", " }

    /** French has a space in front of the colon that does not begin a new line. */
    internal val titleSeparator: String
        get() = when (code) { "fr" -> "\u00A0: "; "zh-Hans", "zh-Hant" -> "："; else -> ": " }

    internal val sentenceSeparator: String
        get() = when (code) { "ja", "zh-Hans", "zh-Hant" -> ""; else -> " " }

    override fun toString(): String = code

    companion object {
        /** The language of the texts in the source code. */
        val English = Language("en", "English", "en-US", Plurals::one)

        /** All languages in the order of the list in the settings. */
        val all: List<Language> = listOf(
            Language("de", "Deutsch", "de-DE", Plurals::one),
            English,
            Language("es", "Español (España)", "es-ES", Plurals::one),
            Language("es-419", "Español (Latinoamérica)", "es-MX", Plurals::one, parent = "es"),
            Language("fr", "Français", "fr-FR", Plurals::zeroAndOne),
            Language("it", "Italiano", "it-IT", Plurals::one),
            Language("nl", "Nederlands", "nl-NL", Plurals::one),
            Language("pl", "Polski", "pl-PL", Plurals::polish),
            Language("pt-BR", "Português (Brasil)", "pt-BR", Plurals::zeroAndOne),
            Language("pt-PT", "Português (Portugal)", "pt-PT", Plurals::one, parent = "pt-BR"),
            Language("tr", "Türkçe", "tr-TR", Plurals::one),
            Language("ru", "Русский", "ru-RU", Plurals::russian),
            Language("ar", "العربية", "ar", Plurals::arabic),
            Language("fa", "فارسی", "fa-IR", Plurals::zeroAndOne),
            Language("ko", "한국어", "ko-KR", Plurals::none),
            Language("ja", "日本語", "ja-JP", Plurals::none),
            Language("zh-Hans", "简体中文", "zh-CN", Plurals::none),
            Language("zh-Hant", "繁體中文", "zh-TW", Plurals::none),
        )

        fun find(code: String?): Language? = all.firstOrNull { it.code.equals(code, ignoreCase = true) }

        /** The best language for one of the system, null when there is none. */
        fun forLocale(locale: Locale): Language? {
            val region = locale.country.uppercase(Locale.ROOT)
            return find(
                when (val language = locale.language.lowercase(Locale.ROOT)) {
                    "es" -> if (region in setOf("", "ES", "EA", "IC", "GQ", "AD", "GI")) "es" else "es-419"
                    "pt" -> if (region == "" || region == "BR") "pt-BR" else "pt-PT"
                    "zh" -> if (locale.script.equals("Hant", ignoreCase = true) || (locale.script.isEmpty() && region in setOf("TW", "HK", "MO"))) "zh-Hant" else "zh-Hans"
                    else -> language
                },
            )
        }
    }
}

/** Which form a word has behind a number. The rules and their order are the ones of the PO files. */
internal object Plurals {
    fun none(@Suppress("UNUSED_PARAMETER") n: Long): Int = 0

    fun one(n: Long): Int = if (n == 1L) 0 else 1

    fun zeroAndOne(n: Long): Int = if (n == 0L || n == 1L) 0 else 1

    fun polish(n: Long): Int = if (n == 1L) 0 else if (isFew(n)) 1 else 2

    fun russian(n: Long): Int = if (n % 10 == 1L && n % 100 != 11L) 0 else if (isFew(n)) 1 else 2

    fun arabic(n: Long): Int = when {
        n in 0..2 -> n.toInt()
        n % 100 in 3..10 -> 3
        n % 100 >= 11 -> 4
        else -> 5
    }

    private fun isFew(n: Long) = n % 10 in 2..4 && n % 100 !in 10..19
}
