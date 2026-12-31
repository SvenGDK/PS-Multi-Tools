import Foundation

/// The words of a search. Most languages change the endings of words, for example "trophy" and "trophies", so a word only has to begin like
/// a word of the text. Names such as PARAM.SFO, and languages that write without spaces, are compared completely.
final class SearchWords {
    private static let leastLetters = 3
    private static let mostTries = 3

    private let words: [[UInt8]]
    private let beginnings: [[UInt8]]

    private init(_ text: String, _ less: Int) {
        let typed = Self.wordsOf(text)
        words = typed.map { Array(simpleFormOf($0).utf8) }
        beginnings = typed.map { Array(simpleFormOf(Self.beginningOf($0, less)).utf8) }
    }

    /// True when the text has all words.
    func fitIn(_ text: String) -> Bool {
        let simple = Array(simpleFormOf(text).utf8)
        return beginnings.allSatisfy { Self.isIn(simple, $0) }
    }

    /// Compares two texts that both fit. A complete word counts more than its beginning.
    func hitsIn(_ text: String) -> Int {
        let simple = Array(simpleFormOf(text).utf8)
        return words.filter { Self.isIn(simple, $0) }.count + beginnings.filter { Self.isIn(simple, $0) }.count
    }

    private static func isIn(_ text: [UInt8], _ word: [UInt8]) -> Bool { word.isEmpty || memmem(text, text.count, word, word.count) != nil }

    /// Searches with shorter and shorter beginnings until something is found. Nothing is found for an empty text.
    static func find<T>(_ text: String, _ search: (SearchWords) throws -> [T]) rethrows -> [T] {
        if text.isBlank { return [] }
        for less in 0..<mostTries {
            let found = try search(SearchWords(text, less))
            if !found.isEmpty { return found }
        }
        return []
    }

    private static func wordsOf(_ text: String) -> [String] { text.unicodeScalars.split { $0.properties.isWhitespace }.map { String($0) } }

    private static func beginningOf(_ word: String, _ less: Int) -> String {
        let letters = Array(word.unicodeScalars)
        if !letters.allSatisfy({ $0.properties.generalCategory.isLetter && !isEastAsian($0.value) }) { return word }
        let ending: Int
        switch letters.count {
        case 8...: ending = 3
        case 7: ending = 2
        case 5, 6: ending = 1
        case 4: ending = (0x0400...0x04FF).contains(letters[3].value) ? 1 : 0
        default: ending = 0
        }
        return String(String.UnicodeScalarView(letters.prefix(max(leastLetters, letters.count - ending - less))))
    }

    private static func isEastAsian(_ letter: UInt32) -> Bool {
        switch letter {
        case 0x1100...0x11FF, 0x2E80...0xD7FF, 0xF900...0xFAFF, 0xFF00...: true
        default: false
        }
    }
}

private extension Unicode.GeneralCategory {
    var isLetter: Bool {
        switch self {
        case .uppercaseLetter, .lowercaseLetter, .titlecaseLetter, .modifierLetter, .otherLetter: true
        default: false
        }
    }
}

/// Letters with a sign that belongs to them. Without it they would be another letter.
private let keptLetters: [UInt32] = [0x0439, 0x0419, 0x0622, 0x0623, 0x0624, 0x0625, 0x0626]

/// The first of the signs that stand for the kept letters while accents are removed. No text uses them.
private let placeholder: UInt32 = 0xE000

/// The form of a text for the search. Upper and lower case, accents, digits of other scripts and the different forms of a Japanese letter make no difference.
func simpleFormOf(_ text: String) -> String {
    if text.utf8.allSatisfy({ $0 < 0x80 }) { return text.lowercased() }
    var whole = text.precomposedStringWithCompatibilityMapping
    if whole.unicodeScalars.contains(where: { keptLetters.contains($0.value) }) {
        let signs = whole.unicodeScalars.map { letter in keptLetters.firstIndex(of: letter.value).map { Unicode.Scalar(placeholder + UInt32($0))! } ?? letter }
        whole = String(String.UnicodeScalarView(signs))
    }
    var result = String.UnicodeScalarView()
    let language = Texts.current.code
    var hasKorean = false
    for letter in whole.decomposedStringWithCompatibilityMapping.unicodeScalars {
        // Most letters of most languages. The tables with the properties of all others are slow.
        if letter.value < 0x80 {
            result.append((65...90).contains(letter.value) ? Unicode.Scalar(UInt8(letter.value) + 32) : letter)
            continue
        }
        switch letter.properties.generalCategory {
        case .nonspacingMark, .format: continue
        case .decimalNumber: result.append(Unicode.Scalar(48 + UInt8(letter.properties.numericValue ?? 0)))
        default:
            hasKorean = hasKorean || (0x1100...0x11FF).contains(letter.value)
            appendSimple(&result, letter, language)
        }
    }
    // The parts of a Korean syllable become one letter again. Otherwise a syllable would be found inside of a longer one.
    return hasKorean ? String(result).precomposedStringWithCanonicalMapping : String(result)
}

private func appendSimple(_ result: inout String.UnicodeScalarView, _ letter: Unicode.Scalar, _ language: String) {
    let small = smallForm(letter)
    switch small.value {
    case 0x00E6: result.append(contentsOf: "ae".unicodeScalars)
    case 0x0153: result.append(contentsOf: "oe".unicodeScalars)
    case 0x00DF: result.append(contentsOf: "ss".unicodeScalars)
    case 0x00F0, 0x0111: result.append("d")
    case 0x0127: result.append("h")
    case 0x0131: result.append("i")
    case 0x0142: result.append("l")
    case 0x00F8: result.append("o")
    case placeholder..<placeholder + UInt32(keptLetters.count): result.append(arabicForm(smallForm(Unicode.Scalar(keptLetters[Int(small.value - placeholder)])!), language))
    case 0x30A1...0x30F6: result.append(largeKana(small.value - 0x60))
    case 0x3041...0x3096: result.append(largeKana(small.value))
    case 0x0621...0x06CC: result.append(arabicForm(small, language))
    default: result.append(small)
    }
}

/// The small letter. Only one letter of Turkish would become two signs. It lost its point before.
private func smallForm(_ letter: Unicode.Scalar) -> Unicode.Scalar {
    if !letter.properties.changesWhenLowercased { return letter }
    let small = letter.properties.lowercaseMapping.unicodeScalars
    return small.count == 1 ? small.first! : letter
}

/// Arabic and Persian each write some letters in several ways and do not agree on them.
private func arabicForm(_ letter: Unicode.Scalar, _ language: String) -> Unicode.Scalar {
    switch (language, letter.value) {
    case ("ar", 0x0621), ("ar", 0x0623...0x0626): "\u{0627}"
    case ("ar", 0x0629): "\u{062A}"
    case ("ar", 0x0649), ("ar", 0x06CC): "\u{064A}"
    case ("fa", 0x0623...0x0626): "\u{0621}"
    case ("fa", 0x0629): "\u{0647}"
    case ("fa", 0x0643): "\u{06A9}"
    case ("fa", 0x0649), ("fa", 0x064A): "\u{06CC}"
    default: letter
    }
}

/// Japanese has small forms of some letters, for example for double consonants.
private func largeKana(_ letter: UInt32) -> Unicode.Scalar {
    switch letter {
    case 0x3041, 0x3043, 0x3045, 0x3047, 0x3049, 0x3063, 0x3083, 0x3085, 0x3087, 0x308E: Unicode.Scalar(letter + 1)!
    case 0x3095: "\u{304B}"
    case 0x3096: "\u{3051}"
    default: Unicode.Scalar(letter)!
    }
}
