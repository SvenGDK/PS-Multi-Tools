import Foundation

/// Translates the texts of the app. The source code has the English ones: t("Open folder"), t("The console has the new version of {0}.", name) or, with a number,
/// t(count, "{0} file is saved.", "{0} files are saved.", count). A text without translation stays English.
/// The desktop program uses the same texts and files, see Docs/Translations.md.
enum Texts {
    private static let valueStart: Unicode.Scalar = "\u{2068}"
    private static let valueEnd: Unicode.Scalar = "\u{2069}"
    private static let leftToRight: Unicode.Scalar = "\u{2066}"
    private static let leftToRightMark: Unicode.Scalar = "\u{200E}"

    /// The first character of ".bak" or "/data" in a sentence, but not the one of "game.iso" or "BIN/CUE".
    private static let wordStart = Pattern("(?<![\\p{L}\\p{N}./\\u200E\\u2066-\\u2069])[./](?=[A-Za-z0-9])")

    /// Stands between the explanation of a text and the text itself, as in the files with the translations.
    static let explanationEnd = "\u{4}"

    private struct State {
        var language = Language.english
        var translations: [String: [String]] = [:]
        /// The English words of the last translated texts, and the order in which they came.
        var known: [String: () -> String] = [:]
        var order: [String] = []
    }

    private static let state = Atomic(State())

    /// The language of all texts.
    static var current: Language { state.run { $0.language } }

    /// Switches the texts. The translations have the English text as key and one entry for each plural form.
    static func use(_ language: Language, _ translations: [String: [String]]) {
        state.value = State(language: language, translations: translations)
    }

    fileprivate static func translate(_ text: String, _ values: [Any?]) -> String {
        let (language, forms) = state.run { ($0.language, $0.translations[text]) }
        let english = text.contains(explanationEnd) ? text.substringAfter(explanationEnd) : text
        guard let translation = forms?.first else { return values.isEmpty ? english : fill(english, false, values) }
        return remember(values.isEmpty ? translation : fill(translation, language.isRightToLeft, values)) { fillInEnglish(english, values) }
    }

    fileprivate static func translate(_ count: Int, _ one: String, _ other: String, _ values: [Any?]) -> String {
        let (language, forms) = state.run { ($0.language, $0.translations[one]) }
        let english = count == 1 ? one : other
        // The number itself is a quantity, so it gets separators between its thousands.
        let shown: [Any?] = count < 1000 ? values : values.map { ($0 as? Int) == count ? number(count) : $0 }
        guard let forms else { return fill(english, false, shown) }
        return remember(fill(forms[min(language.plural(abs(count)), forms.count - 1)], language.isRightToLeft, shown)) { fillInEnglish(english, shown) }
    }

    /// The English words of a text that was translated a short time ago. The log file is for the people who look for a fault.
    static func inEnglish(_ text: String) -> String { state.run { $0.known[text] }?() ?? text }

    private static func fillInEnglish(_ text: String, _ values: [Any?]) -> String { values.isEmpty ? text : fill(text, false, values.map { ($0 as? String).map(inEnglish) ?? $0 }) }

    private static func remember(_ translated: String, _ english: @escaping () -> String) -> String {
        if translated.isEmpty { return translated }
        state.run {
            if $0.known[translated] != nil { return }
            $0.known[translated] = english
            $0.order.append(translated)
            if $0.order.count > 600 {
                for old in $0.order.prefix(100) { $0.known[old] = nil }
                $0.order.removeFirst(100)
            }
        }
        return translated
    }

    private static func join(_ separator: String, _ englishSeparator: String, _ parts: [String]) -> String {
        if parts.count < 2 { return parts.first ?? "" }
        // Next to words of a language that runs from right to left, "5.00 MB" would lose its order.
        let text = parts.map(inOrder).joined(separator: separator)
        return current == Language.english ? text : remember(text) { parts.map(inEnglish).joined(separator: englishSeparator) }
    }

    private static func fill(_ text: String, _ isRightToLeft: Bool, _ values: [Any?]) -> String {
        let signs = Array(text.unicodeScalars)
        var result = String.UnicodeScalarView()
        var i = 0
        while i < signs.count {
            let sign = signs[i]
            if sign == "{" {
                var end = i + 1
                var index = 0
                while end < signs.count, (48...57).contains(signs[end].value) {
                    index = index * 10 + Int(signs[end].value) - 48
                    end += 1
                }
                if end > i + 1 && end < signs.count && signs[end] == "}" && index < values.count {
                    let value = values[index].map { String(describing: $0) } ?? ""
                    // The two marks keep the order of a value, for example a path, inside of a text that runs from right to left.
                    if isRightToLeft && !value.isEmpty { result.append(valueStart) }
                    result.append(contentsOf: value.unicodeScalars)
                    if isRightToLeft && !value.isEmpty { result.append(valueEnd) }
                    i = end + 1
                    continue
                }
            }
            result.append(sign)
            // Two braces stand for one.
            if (sign == "{" || sign == "}") && i + 1 < signs.count && signs[i + 1] == sign { i += 1 }
            i += 1
        }
        return String(result)
    }

    /// Keeps the order of a value on a page that runs from right to left: "5.00 MB" would become "MB 5.00" there, "Game [SLES-01234]" would lose its last bracket,
    /// and ".bak" in a sentence would become "bak.".
    /// Texts that look right without help stay as they are, so copied names and IDs have no hidden characters.
    static func inOrder(_ text: String) -> String {
        if !current.isRightToLeft || text.isEmpty { return text }
        return text.contains("\n") ? text.components(separatedBy: "\n").map(lineInOrder).joined(separator: "\n") : lineInOrder(text)
    }

    private static func lineInOrder(_ line: String) -> String {
        let signs = line.unicodeScalars
        guard let first = signs.first, let last = signs.last, !(first == leftToRight && last == valueEnd) else { return line }
        if signs.contains(where: isRightToLeft) { return wordStart.replace(line) { "\u{200E}" + $0.value } }
        let hasLetters = signs.contains { $0.properties.isAlphabetic }
        if !hasLetters || (first.properties.isAlphabetic && (last.properties.isAlphabetic || last.properties.numericType != nil)) { return line }
        return "\u{2066}" + line + "\u{2069}"
    }

    /// Letters of Hebrew, Arabic, Persian and the scripts next to them.
    private static func isRightToLeft(_ sign: Unicode.Scalar) -> Bool {
        switch sign.value {
        case 0x0590...0x08FF, 0xFB1D...0xFDFF, 0xFE70...0xFEFC, 0x10800...0x10FFF, 0x1E800...0x1EFFF: sign.properties.isAlphabetic
        default: false
        }
    }

    /// Takes out the hidden marks that keep the order of values. Texts from the clipboard can have them.
    static func withoutMarks(_ text: String) -> String { text.unicodeScalars.contains(where: isMark) ? String(String.UnicodeScalarView(text.unicodeScalars.filter { !isMark($0) })) : text }

    private static func isMark(_ sign: Unicode.Scalar) -> Bool { (0x2066...0x2069).contains(sign.value) || sign == leftToRightMark }

    /// Joins words to a list and leaves out empty ones: "a, b, c".
    static func listOf(_ words: [String?]) -> String { join(current.listSeparator, ", ", words.compactMap { $0?.nilIfEmpty }) }

    /// The first words of a long list: "a, b, c and 5 more".
    static func firstOf(_ words: [String], most: Int = 4) -> String {
        words.count <= most ? listOf(words) : t("{0} and {1} more", listOf(Array(words.prefix(most - 1))), words.count - most + 1)
    }

    /// Joins complete sentences and leaves out empty ones.
    static func sentences(_ sentences: String?...) -> String { Self.sentences(sentences) }

    static func sentences(_ sentences: [String?]) -> String { join(current.sentenceSeparator, " ", sentences.compactMap { $0?.nilIfEmpty }) }

    /// Puts a title in front of a text: "Title: text".
    static func titled(_ title: String, _ text: String) -> String { join(current.titleSeparator, ": ", [title, text]) }

    /// Joins words that exclude each other: "a or b".
    static func anyOf(_ words: [String]) -> String { words.dropFirst().reduce(words.first ?? "") { t("{0} or {1}", $0, $1) } }

    /// Makes a sentence of a list or a name: "a, b, c."
    static func sentence(_ words: String) -> String { words + (["ja", "zh-Hans", "zh-Hant"].contains(current.code) ? "。" : ".") }

    /// A number with separators between thousands. Arabic and Persian use the digits 0 to 9, too, like the desktop program.
    static func number(_ value: Int) -> String {
        let format = NumberFormatter()
        format.numberStyle = .decimal
        format.locale = current.isRightToLeft ? Locale(identifier: "en_US") : current.locale
        return format.string(from: NSNumber(value: value)) ?? String(value)
    }

    /// True when the first name stands in front of the second one, as people sort them.
    static func isBefore(_ a: String, _ b: String) -> Bool { compare(a, b) == .orderedAscending }

    static func compare(_ a: String, _ b: String) -> ComparisonResult { a.compare(b, options: [], range: nil, locale: current.locale) }
}

/// Translates a text. {0}, {1} and so on stand for the values.
func t(_ text: String, _ values: Any?...) -> String { text.isEmpty ? text : Texts.translate(text, values) }

/// Translates a text that depends on a number. Both texts need the same values in the same order.
func t(_ count: Int, _ one: String, _ other: String, _ values: Any?...) -> String { Texts.translate(count, one, other, values) }

/// Marks a text that is translated later, where it is shown: t(variable).
func mark(_ text: String) -> String { text }

/// Marks a word that has more than one meaning. The explanation tells the translators which one is meant. The result is only good for t(variable).
func mark(_ explanation: String, _ text: String) -> String { explanation + Texts.explanationEnd + text }
