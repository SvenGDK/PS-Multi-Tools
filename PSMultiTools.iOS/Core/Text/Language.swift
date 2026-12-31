import Foundation

/// A language of the user interface. Its texts are in the folder Translations of the repository, which the desktop program uses, too.
final class Language: Hashable, CustomStringConvertible, @unchecked Sendable {
    /// Name of the file with the texts, for example "pt-BR".
    let code: String
    /// The language in its own words.
    let name: String
    /// Formats for numbers and dates.
    let locale: Locale
    /// Gives the form for a number.
    let plural: (Int) -> Int
    /// The language with the texts that are missing in this one, for example the ones that are the same in Spain and Latin America.
    let parent: String?

    private init(_ code: String, _ name: String, _ region: String, _ plural: @escaping (Int) -> Int, parent: String? = nil) {
        self.code = code
        self.name = name
        locale = Locale(identifier: region)
        self.plural = plural
        self.parent = parent
    }

    var isRightToLeft: Bool { code == "ar" || code == "fa" }

    var listSeparator: String {
        switch code {
        case "ar", "fa": "، "
        case "ja", "zh-Hans", "zh-Hant": "、"
        default: ", "
        }
    }

    /// French has a space in front of the colon that does not begin a new line.
    var titleSeparator: String {
        switch code {
        case "fr": "\u{A0}: "
        case "zh-Hans", "zh-Hant": "："
        default: ": "
        }
    }

    var sentenceSeparator: String { ["ja", "zh-Hans", "zh-Hant"].contains(code) ? "" : " " }

    var description: String { code }

    static func == (a: Language, b: Language) -> Bool { a.code == b.code }

    func hash(into hasher: inout Hasher) { hasher.combine(code) }

    /// The language of the texts in the source code.
    static let english = Language("en", "English", "en-US", Plurals.one)

    /// All languages in the order of the list in the settings.
    static let all: [Language] = [
        Language("de", "Deutsch", "de-DE", Plurals.one),
        english,
        Language("es", "Español (España)", "es-ES", Plurals.one),
        Language("es-419", "Español (Latinoamérica)", "es-MX", Plurals.one, parent: "es"),
        Language("fr", "Français", "fr-FR", Plurals.zeroAndOne),
        Language("it", "Italiano", "it-IT", Plurals.one),
        Language("nl", "Nederlands", "nl-NL", Plurals.one),
        Language("pl", "Polski", "pl-PL", Plurals.polish),
        Language("pt-BR", "Português (Brasil)", "pt-BR", Plurals.zeroAndOne),
        Language("pt-PT", "Português (Portugal)", "pt-PT", Plurals.one, parent: "pt-BR"),
        Language("tr", "Türkçe", "tr-TR", Plurals.one),
        Language("ru", "Русский", "ru-RU", Plurals.russian),
        Language("ar", "العربية", "ar", Plurals.arabic),
        Language("fa", "فارسی", "fa-IR", Plurals.zeroAndOne),
        Language("ko", "한국어", "ko-KR", Plurals.none),
        Language("ja", "日本語", "ja-JP", Plurals.none),
        Language("zh-Hans", "简体中文", "zh-CN", Plurals.none),
        Language("zh-Hant", "繁體中文", "zh-TW", Plurals.none),
    ]

    static func find(_ code: String?) -> Language? { all.first { $0.code.equalsIgnoreCase(code) } }

    /// The best language for one of the system such as "de-AT" or "zh-Hant-HK", nil when there is none.
    static func forTag(_ tag: String) -> Language? {
        let language = Locale.Language(identifier: tag)
        let region = language.region?.identifier.uppercased() ?? ""
        switch language.languageCode?.identifier.lowercased() ?? "" {
        case "es": return find(["", "ES", "EA", "IC", "GQ", "AD", "GI"].contains(region) ? "es" : "es-419")
        case "pt": return find(region == "" || region == "BR" ? "pt-BR" : "pt-PT")
        case "zh": return find(language.script?.identifier == "Hant" || (language.script == nil && ["TW", "HK", "MO"].contains(region)) ? "zh-Hant" : "zh-Hans")
        case let code: return find(code)
        }
    }
}

/// Which form a word has behind a number. The rules and their order are the ones of the PO files.
enum Plurals {
    static func none(_ n: Int) -> Int { 0 }

    static func one(_ n: Int) -> Int { n == 1 ? 0 : 1 }

    static func zeroAndOne(_ n: Int) -> Int { n == 0 || n == 1 ? 0 : 1 }

    static func polish(_ n: Int) -> Int { n == 1 ? 0 : isFew(n) ? 1 : 2 }

    static func russian(_ n: Int) -> Int { n % 10 == 1 && n % 100 != 11 ? 0 : isFew(n) ? 1 : 2 }

    static func arabic(_ n: Int) -> Int { n <= 2 ? n : (3...10).contains(n % 100) ? 3 : n % 100 >= 11 ? 4 : 5 }

    private static func isFew(_ n: Int) -> Bool { (2...4).contains(n % 10) && !(10...19).contains(n % 100) }
}

/// Dates and times for the user, in the language of the app.
enum Dates {
    /// "29/12/2026, 15:14"
    static func dateTime(_ time: Date) -> String { format(time, true) }

    /// - Parameter time: Milliseconds since 1970.
    static func dateTime(_ time: Int) -> String { dateTime(Date(timeIntervalSince1970: Double(time) / 1000)) }

    /// "15:14"
    static func time(_ time: Date = Date()) -> String { format(time, false) }

    private static func format(_ time: Date, _ hasDate: Bool) -> String {
        let format = DateFormatter()
        format.dateStyle = hasDate ? .short : .none
        format.timeStyle = .short
        format.locale = localeOfUser(Texts.current)
        return format.string(from: time)
    }

    /// The language of the app with the clock and the calendar of the device. Arabic and Persian use the digits 0 to 9, like everywhere in the app.
    private static func localeOfUser(_ language: Language) -> Locale {
        var parts = Locale.Components(locale: language.locale)
        if let region = Locale.current.region, language.locale.language.languageCode == Locale.current.language.languageCode { parts.region = region }
        parts.hourCycle = Locale.current.hourCycle
        if language.isRightToLeft { parts.numberingSystem = Locale.NumberingSystem("latn") }
        return Locale(components: parts)
    }
}
