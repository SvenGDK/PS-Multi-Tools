package com.psmultitools.core.json

import com.psmultitools.core.text.mark
import com.psmultitools.core.text.t

/** A language or country with the code used in the files. */
data class JsonRegion(val code: String, private val text: String) {
    val name: String get() = t(text)

    override fun toString(): String = "$name ($code)"
}

/** The languages and countries a PS5 knows. */
object JsonRegions {
    const val DEFAULT_LANGUAGE = "defaultLanguage"
    const val DEFAULT_AGE = "default"
    const val TITLE_NAME = "titleName"

    /** Sorted by code, as in the files. */
    val languages: List<JsonRegion> = listOf(
        JsonRegion("ar-AE", mark("Arabic")), JsonRegion("cs-CZ", mark("Czech")), JsonRegion("da-DK", mark("Danish")), JsonRegion("de-DE", mark("German")),
        JsonRegion("el-GR", mark("Greek")), JsonRegion("en-GB", mark("English (UK)")), JsonRegion("en-US", mark("English (US)")), JsonRegion("es-419", mark("Spanish (Latin America)")),
        JsonRegion("es-ES", mark("Spanish (Spain)")), JsonRegion("fi-FI", mark("Finnish")), JsonRegion("fr-CA", mark("French (Canada)")), JsonRegion("fr-FR", mark("French (France)")),
        JsonRegion("hu-HU", mark("Hungarian")), JsonRegion("id-ID", mark("Indonesian")), JsonRegion("it-IT", mark("Italian")), JsonRegion("ja-JP", mark("Japanese")),
        JsonRegion("ko-KR", mark("Korean")), JsonRegion("nl-NL", mark("Dutch")), JsonRegion("no-NO", mark("Norwegian")), JsonRegion("pl-PL", mark("Polish")),
        JsonRegion("pt-BR", mark("Portuguese (Brazil)")), JsonRegion("pt-PT", mark("Portuguese (Portugal)")), JsonRegion("ro-RO", mark("Romanian")), JsonRegion("ru-RU", mark("Russian")),
        JsonRegion("sv-SE", mark("Swedish")), JsonRegion("th-TH", mark("Thai")), JsonRegion("tr-TR", mark("Turkish")), JsonRegion("vi-VN", mark("Vietnamese")),
        JsonRegion("zh-Hans", mark("Chinese (simplified)")), JsonRegion("zh-Hant", mark("Chinese (traditional)")),
    )

    /** The countries with an own age limit, sorted by code. */
    val countries: List<JsonRegion> = listOf(
        JsonRegion("AE", mark("United Arab Emirates")), JsonRegion("AR", mark("Argentina")), JsonRegion("AT", mark("Austria")), JsonRegion("AU", mark("Australia")),
        JsonRegion("BE", mark("Belgium")), JsonRegion("BG", mark("Bulgaria")), JsonRegion("BH", mark("Bahrain")), JsonRegion("BO", mark("Bolivia")), JsonRegion("BR", mark("Brazil")),
        JsonRegion("CA", mark("Canada")), JsonRegion("CH", mark("Switzerland")), JsonRegion("CL", mark("Chile")), JsonRegion("CN", mark("China")), JsonRegion("CO", mark("Colombia")),
        JsonRegion("CR", mark("Costa Rica")), JsonRegion("CY", mark("Cyprus")), JsonRegion("CZ", mark("Czechia")), JsonRegion("DE", mark("Germany")), JsonRegion("DK", mark("Denmark")),
        JsonRegion("EC", mark("Ecuador")), JsonRegion("ES", mark("Spain")), JsonRegion("FI", mark("Finland")), JsonRegion("FR", mark("France")), JsonRegion("GB", mark("United Kingdom")),
        JsonRegion("GR", mark("Greece")), JsonRegion("GT", mark("Guatemala")), JsonRegion("HK", mark("Hong Kong")), JsonRegion("HN", mark("Honduras")), JsonRegion("HR", mark("Croatia")),
        JsonRegion("HU", mark("Hungary")), JsonRegion("ID", mark("Indonesia")), JsonRegion("IE", mark("Ireland")), JsonRegion("IL", mark("Israel")), JsonRegion("IN", mark("India")),
        JsonRegion("IS", mark("Iceland")), JsonRegion("IT", mark("Italy")), JsonRegion("JP", mark("Japan")), JsonRegion("KR", mark("South Korea")), JsonRegion("KW", mark("Kuwait")),
        JsonRegion("LB", mark("Lebanon")), JsonRegion("LU", mark("Luxembourg")), JsonRegion("MT", mark("Malta")), JsonRegion("MX", mark("Mexico")), JsonRegion("MY", mark("Malaysia")),
        JsonRegion("NI", mark("Nicaragua")), JsonRegion("NL", mark("Netherlands")), JsonRegion("NO", mark("Norway")), JsonRegion("NZ", mark("New Zealand")), JsonRegion("OM", mark("Oman")),
        JsonRegion("PA", mark("Panama")), JsonRegion("PE", mark("Peru")), JsonRegion("PL", mark("Poland")), JsonRegion("PT", mark("Portugal")), JsonRegion("PY", mark("Paraguay")),
        JsonRegion("QA", mark("Qatar")), JsonRegion("RO", mark("Romania")), JsonRegion("RU", mark("Russia")), JsonRegion("SA", mark("Saudi Arabia")), JsonRegion("SE", mark("Sweden")),
        JsonRegion("SG", mark("Singapore")), JsonRegion("SI", mark("Slovenia")), JsonRegion("SK", mark("Slovakia")), JsonRegion("SV", mark("El Salvador")), JsonRegion("TH", mark("Thailand")),
        JsonRegion("TR", mark("Turkey")), JsonRegion("TW", mark("Taiwan")), JsonRegion("UA", mark("Ukraine")), JsonRegion("US", mark("United States")), JsonRegion("UY", mark("Uruguay")),
        JsonRegion("ZA", mark("South Africa")),
    )

    /** The entry of [countries] for all countries without an own age. */
    val otherCountries = JsonRegion(DEFAULT_AGE, mark("All other countries"))

    /** A language by its code. An unknown one has the code as name. */
    fun language(code: String): JsonRegion = languages.firstOrNull { it.code == code } ?: JsonRegion(code, code)

    fun country(code: String): JsonRegion = if (code == DEFAULT_AGE) otherCountries else countries.firstOrNull { it.code == code } ?: JsonRegion(code, code)

    fun languageName(code: String): String = language(code).name

    fun countryName(code: String): String = country(code).name
}
