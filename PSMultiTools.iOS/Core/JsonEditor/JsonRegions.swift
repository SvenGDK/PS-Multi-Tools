import Foundation

/// A language or country with the code used in the files.
struct JsonRegion: Hashable, CustomStringConvertible {
    let code: String
    private let text: String

    init(code: String, text: String) {
        self.code = code
        self.text = text
    }

    var name: String { t(text) }

    var description: String { "\(name) (\(code))" }
}

/// The languages and countries a PS5 knows.
enum JsonRegions {
    static let defaultLanguage = "defaultLanguage"
    static let defaultAge = "default"
    static let titleName = "titleName"

    private static func region(_ code: String, _ text: String) -> JsonRegion { JsonRegion(code: code, text: text) }

    /// Sorted by code, as in the files.
    static let languages: [JsonRegion] = [
        region("ar-AE", mark("Arabic")), region("cs-CZ", mark("Czech")), region("da-DK", mark("Danish")), region("de-DE", mark("German")),
        region("el-GR", mark("Greek")), region("en-GB", mark("English (UK)")), region("en-US", mark("English (US)")), region("es-419", mark("Spanish (Latin America)")),
        region("es-ES", mark("Spanish (Spain)")), region("fi-FI", mark("Finnish")), region("fr-CA", mark("French (Canada)")), region("fr-FR", mark("French (France)")),
        region("hu-HU", mark("Hungarian")), region("id-ID", mark("Indonesian")), region("it-IT", mark("Italian")), region("ja-JP", mark("Japanese")),
        region("ko-KR", mark("Korean")), region("nl-NL", mark("Dutch")), region("no-NO", mark("Norwegian")), region("pl-PL", mark("Polish")),
        region("pt-BR", mark("Portuguese (Brazil)")), region("pt-PT", mark("Portuguese (Portugal)")), region("ro-RO", mark("Romanian")),
        region("ru-RU", mark("Russian")), region("sv-SE", mark("Swedish")), region("th-TH", mark("Thai")), region("tr-TR", mark("Turkish")),
        region("vi-VN", mark("Vietnamese")), region("zh-Hans", mark("Chinese (simplified)")), region("zh-Hant", mark("Chinese (traditional)")),
    ]

    /// The countries with an own age limit, sorted by code.
    static let countries: [JsonRegion] = [
        region("AE", mark("United Arab Emirates")), region("AR", mark("Argentina")), region("AT", mark("Austria")), region("AU", mark("Australia")),
        region("BE", mark("Belgium")), region("BG", mark("Bulgaria")), region("BH", mark("Bahrain")), region("BO", mark("Bolivia")), region("BR", mark("Brazil")),
        region("CA", mark("Canada")), region("CH", mark("Switzerland")), region("CL", mark("Chile")), region("CN", mark("China")), region("CO", mark("Colombia")),
        region("CR", mark("Costa Rica")), region("CY", mark("Cyprus")), region("CZ", mark("Czechia")), region("DE", mark("Germany")), region("DK", mark("Denmark")),
        region("EC", mark("Ecuador")), region("ES", mark("Spain")), region("FI", mark("Finland")), region("FR", mark("France")), region("GB", mark("United Kingdom")),
        region("GR", mark("Greece")), region("GT", mark("Guatemala")), region("HK", mark("Hong Kong")), region("HN", mark("Honduras")), region("HR", mark("Croatia")),
        region("HU", mark("Hungary")), region("ID", mark("Indonesia")), region("IE", mark("Ireland")), region("IL", mark("Israel")), region("IN", mark("India")),
        region("IS", mark("Iceland")), region("IT", mark("Italy")), region("JP", mark("Japan")), region("KR", mark("South Korea")), region("KW", mark("Kuwait")),
        region("LB", mark("Lebanon")), region("LU", mark("Luxembourg")), region("MT", mark("Malta")), region("MX", mark("Mexico")), region("MY", mark("Malaysia")),
        region("NI", mark("Nicaragua")), region("NL", mark("Netherlands")), region("NO", mark("Norway")), region("NZ", mark("New Zealand")), region("OM", mark("Oman")),
        region("PA", mark("Panama")), region("PE", mark("Peru")), region("PL", mark("Poland")), region("PT", mark("Portugal")), region("PY", mark("Paraguay")),
        region("QA", mark("Qatar")), region("RO", mark("Romania")), region("RU", mark("Russia")), region("SA", mark("Saudi Arabia")), region("SE", mark("Sweden")),
        region("SG", mark("Singapore")), region("SI", mark("Slovenia")), region("SK", mark("Slovakia")), region("SV", mark("El Salvador")),
        region("TH", mark("Thailand")), region("TR", mark("Turkey")), region("TW", mark("Taiwan")), region("UA", mark("Ukraine")), region("US", mark("United States")),
        region("UY", mark("Uruguay")), region("ZA", mark("South Africa")),
    ]

    /// The entry of ``countries`` for all countries without an own age.
    static let otherCountries = region(defaultAge, mark("All other countries"))

    /// A language by its code. An unknown one has the code as name.
    static func language(_ code: String) -> JsonRegion { languages.first { $0.code == code } ?? region(code, code) }

    static func country(_ code: String) -> JsonRegion { code == defaultAge ? otherCountries : countries.first { $0.code == code } ?? region(code, code) }

    static func languageName(_ code: String) -> String { language(code).name }

    static func countryName(_ code: String) -> String { country(code).name }
}
