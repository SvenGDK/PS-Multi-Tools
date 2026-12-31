import Foundation

/// Short forms for texts. Swift counts positions of a text in whole characters, which is slow for long texts. Code that goes through a text sign by sign
/// takes `Array(text.unicodeScalars)` or `Array(text.utf16)` instead.
extension String {
    /// One byte for each character. Characters that need more become a question mark.
    var latin1: [UInt8] { unicodeScalars.map { $0.value < 256 ? UInt8($0.value) : 63 } }

    var utf8Bytes: [UInt8] { Array(utf8) }

    /// The bytes in an encoding. Characters that it does not have become a question mark.
    func bytes(_ encoding: String.Encoding) -> [UInt8] {
        encoding == .utf8 ? Array(utf8) : encoding == .isoLatin1 ? latin1 : Array(data(using: encoding, allowLossyConversion: true) ?? Data())
    }

    /// The part in front of the first sign or text. Everything when it does not occur, or `missing`.
    func substringBefore(_ sign: String, _ missing: String? = nil) -> String { range(of: sign, options: .literal).map { String(self[..<$0.lowerBound]) } ?? missing ?? self }

    func substringAfter(_ sign: String, _ missing: String? = nil) -> String { range(of: sign, options: .literal).map { String(self[$0.upperBound...]) } ?? missing ?? self }

    func substringBeforeLast(_ sign: String, _ missing: String? = nil) -> String { range(of: sign, options: [.literal, .backwards]).map { String(self[..<$0.lowerBound]) } ?? missing ?? self }

    func substringAfterLast(_ sign: String, _ missing: String? = nil) -> String { range(of: sign, options: [.literal, .backwards]).map { String(self[$0.upperBound...]) } ?? missing ?? self }

    /// Without blanks, tabs and line breaks at both ends.
    func trim() -> String { trimmingCharacters(in: .whitespacesAndNewlines) }

    func trimStart() -> String { String(drop { $0.isWhitespace }) }

    func trimEnd() -> String { trimEnd { $0.isWhitespace } }

    /// Without the signs at the end.
    func trimEnd(_ signs: String) -> String { trimEnd { signs.contains($0) } }

    func trimStart(_ signs: String) -> String { String(drop { signs.contains($0) }) }

    private func trimEnd(_ isTrimmed: (Character) -> Bool) -> String {
        var end = endIndex
        while end > startIndex, isTrimmed(self[index(before: end)]) { end = index(before: end) }
        return String(self[..<end])
    }

    /// Without this beginning, when it has it.
    func removePrefix(_ prefix: String) -> String { hasPrefix(prefix) ? String(dropFirst(prefix.count)) : self }

    func removeSuffix(_ suffix: String) -> String { hasSuffix(suffix) ? String(dropLast(suffix.count)) : self }

    /// Fills up with a sign in front until the text has this length.
    func padStart(_ length: Int, _ sign: Character = " ") -> String { count >= length ? self : String(repeating: sign, count: length - count) + self }

    func padEnd(_ length: Int, _ sign: Character = " ") -> String { count >= length ? self : self + String(repeating: sign, count: length - count) }

    /// Compares without looking at capital letters. The language of the device does not matter.
    func equalsIgnoreCase(_ other: String?) -> Bool { other != nil && lowercased() == other!.lowercased() }

    func containsIgnoreCase(_ other: String) -> Bool { other.isEmpty || lowercased().contains(other.lowercased()) }

    func hasPrefixIgnoreCase(_ other: String) -> Bool { lowercased().hasPrefix(other.lowercased()) }

    func hasSuffixIgnoreCase(_ other: String) -> Bool { lowercased().hasSuffix(other.lowercased()) }

    var isBlank: Bool { allSatisfy(\.isWhitespace) }

    var isNotBlank: Bool { !isBlank }

    /// Nil for an empty text.
    var nilIfEmpty: String? { isEmpty ? nil : self }

    var nilIfBlank: String? { isBlank ? nil : self }

    /// The lines of a text with any kind of line ends.
    func lines() -> [String] {
        var lines: [String] = []
        var line = UnicodeScalarView()
        var isAfterReturn = false
        // Single characters of Unicode, because a line end and an accent behind it would be one sign.
        for sign in unicodeScalars {
            let isSecondHalf = isAfterReturn && sign == "\n"
            isAfterReturn = sign == "\r"
            if isSecondHalf { continue }
            if sign == "\n" || sign == "\r" {
                lines.append(String(line))
                line = UnicodeScalarView()
            } else {
                line.append(sign)
            }
        }
        lines.append(String(line))
        return lines
    }

    /// Parts of the same length. The last one can be shorter.
    func chunked(_ size: Int) -> [String] {
        let signs = Array(self)
        return stride(from: 0, to: signs.count, by: size).map { String(signs[$0..<Swift.min($0 + size, signs.count)]) }
    }

    /// With a capital letter at the beginning.
    var capitalizedFirst: String { prefix(1).uppercased() + dropFirst() }

    /// A whole number, written only with the digits 0 to 9 and a sign.
    func toInt(radix: Int = 10) -> Int? { Int(self, radix: radix) }
}

extension Optional where Wrapped == String {
    /// An empty text for nil.
    var orEmpty: String { self ?? "" }

    var isNilOrBlank: Bool { self?.isBlank ?? true }
}

extension Character {
    /// One of the digits 0 to 9.
    var isAsciiDigit: Bool { ("0"..."9").contains(self) }
}

extension Array {
    /// Parts of the same length. The last one can be shorter.
    func chunked(_ size: Int) -> [[Element]] { stride(from: 0, to: count, by: size).map { Array(self[$0..<Swift.min($0 + size, count)]) } }

    /// The element, or nil when the position does not exist.
    func at(_ index: Int) -> Element? { index >= 0 && index < count ? self[index] : nil }

    /// Without later elements that have the same key as an earlier one.
    func distinctBy<K: Hashable>(_ key: (Element) -> K) -> [Element] {
        var seen = Set<K>()
        return filter { seen.insert(key($0)).inserted }
    }

    /// Groups in the order of their first element.
    func groupedBy<K: Hashable>(_ key: (Element) -> K) -> [(key: K, values: [Element])] {
        var order: [K] = []
        var groups: [K: [Element]] = [:]
        for element in self {
            let key = key(element)
            if groups[key] == nil { order.append(key) }
            groups[key, default: []].append(element)
        }
        return order.map { ($0, groups[$0]!) }
    }

    /// Sorted by a key. Elements with the same key keep their order.
    func sortedBy<K: Comparable>(_ key: (Element) -> K) -> [Element] {
        let keys: [K] = map(key)
        let order: [Int] = indices.sorted { (a: Int, b: Int) -> Bool in
            if keys[a] == keys[b] { return a < b }
            return keys[a] < keys[b]
        }
        return order.map { self[$0] }
    }
}

extension Array where Element: Hashable {
    /// Without later elements that are equal to an earlier one.
    func distinct() -> [Element] { distinctBy { $0 } }
}

/// A search pattern in the syntax of regular expressions, as Java and Kotlin have it.
final class Pattern: @unchecked Sendable {
    /// A place in a text that fits the pattern.
    struct Match {
        /// Position of the first UTF-16 unit and the number of units.
        let range: NSRange
        /// The whole text at 0 and then the groups in brackets. A group that takes no part is empty.
        let groups: [String]
        /// False for a group that takes no part.
        let hasGroup: [Bool]

        var value: String { groups[0] }

        subscript(_ group: Int) -> String { groups[group] }
    }

    private let expression: NSRegularExpression

    init(_ pattern: String, ignoreCase: Bool = false, multiline: Bool = false, dotAll: Bool = false) {
        var options: NSRegularExpression.Options = []
        if ignoreCase { options.insert(.caseInsensitive) }
        if multiline { options.insert(.anchorsMatchLines) }
        if dotAll { options.insert(.dotMatchesLineSeparators) }
        do {
            expression = try NSRegularExpression(pattern: pattern, options: options)
        } catch {
            preconditionFailure("The pattern \(pattern) is wrong: \(error)")
        }
    }

    private func matchOf(_ result: NSTextCheckingResult, _ text: NSString) -> Match {
        let ranges = (0..<result.numberOfRanges).map { result.range(at: $0) }
        return Match(range: result.range, groups: ranges.map { $0.location == NSNotFound ? "" : text.substring(with: $0) }, hasGroup: ranges.map { $0.location != NSNotFound })
    }

    /// The first place that fits.
    func find(_ text: String, from: Int = 0) -> Match? {
        let whole = text as NSString
        if from > whole.length { return nil }
        return expression.firstMatch(in: text, options: [.withTransparentBounds, .withoutAnchoringBounds], range: NSRange(location: from, length: whole.length - from)).map { matchOf($0, whole) }
    }

    func findAll(_ text: String) -> [Match] {
        let whole = text as NSString
        return expression.matches(in: text, range: NSRange(location: 0, length: whole.length)).map { matchOf($0, whole) }
    }

    func isIn(_ text: String) -> Bool { find(text) != nil }

    /// Fits only when the whole text matches.
    func matchEntire(_ text: String) -> Match? {
        let whole = text as NSString
        let all = NSRange(location: 0, length: whole.length)
        var found: Match?
        // The first try can stop too early, for example with a|ab, so the end is part of the pattern.
        if let result = Self.entire(expression).firstMatch(in: text, options: .anchored, range: all), result.range.length == all.length { found = matchOf(result, whole) }
        return found
    }

    func matches(_ text: String) -> Bool { matchEntire(text) != nil }

    /// Replaces every place that fits with the result of the block.
    func replace(_ text: String, _ block: (Match) -> String) -> String {
        let whole = text as NSString
        let result = NSMutableString()
        var at = 0
        for match in findAll(text) {
            result.append(whole.substring(with: NSRange(location: at, length: match.range.location - at)))
            result.append(block(match))
            at = match.range.location + match.range.length
        }
        result.append(whole.substring(from: at))
        return result as String
    }

    func replace(_ text: String, with replacement: String) -> String { replace(text) { _ in replacement } }

    func split(_ text: String) -> [String] {
        let whole = text as NSString
        var parts: [String] = []
        var at = 0
        for match in findAll(text) where match.range.length > 0 {
            parts.append(whole.substring(with: NSRange(location: at, length: match.range.location - at)))
            at = match.range.location + match.range.length
        }
        parts.append(whole.substring(from: at))
        return parts
    }

    private static let entireForms = NSCache<NSRegularExpression, NSRegularExpression>()

    private static func entire(_ expression: NSRegularExpression) -> NSRegularExpression {
        if let known = entireForms.object(forKey: expression) { return known }
        let form = try! NSRegularExpression(pattern: "(?:" + expression.pattern + ")\\z", options: expression.options)
        entireForms.setObject(form, forKey: expression)
        return form
    }
}
