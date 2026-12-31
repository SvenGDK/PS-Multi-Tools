import Foundation

/// The file homebrew.js that websrv reads for each homebrew. It is a small JavaScript program. The known values are found in the text and only these places
/// change, so code, comments and indentation stay as they are.
///
/// Paths are put together from the folder of the homebrew and a text. Both forms work: `window.workingDir + '/roms/'` and `` `${window.workingDir}/roms/` ``. The
/// text is the value here, and what stands in front of it stays in the script.
final class HomebrewScript {
    /// All signs with a meaning in JavaScript have one byte in UTF-8, so the text stays as it is in the file, also when parts of it are no UTF-8.
    private var text: [UInt8]
    private let mark: [UInt8]

    private init(_ data: [UInt8]) {
        mark = data.starts(with: byteOrderMark) ? byteOrderMark : []
        text = Array(data.dropFirst(mark.count))
    }

    static func parse(_ text: String) -> HomebrewScript { HomebrewScript(Array(text.utf8)) }

    static func parse(_ data: [UInt8]) -> HomebrewScript { HomebrewScript(data) }

    /// Name in the menu. Nil when the script calculates it.
    var name: String? {
        get { menuText("mainText").map(decode) }
        set { setText(menuText("mainText"), newValue) }
    }

    /// The second line in the menu. Nil when the script calculates it.
    var description: String? {
        get { menuText("secondaryText").map(decode) }
        set { setText(menuText("secondaryText"), newValue) }
    }

    /// Path of the program below the homebrew folder, for example "/emulator.elf".
    var payload: String? {
        get { pathText("PAYLOAD").map(decode) }
        set { setPath("PAYLOAD", newValue) }
    }

    /// True when nothing stands in front of the path of the program, for example "window.workingDir". See ``Homebrew/contentFolder(_:_:_:)``.
    var isPayloadComplete: Bool { isComplete("PAYLOAD") }

    /// Folder with the ROM files, normally below the homebrew folder.
    var romFolder: String? {
        get { pathText("ROMDIR").map(decode) }
        set { setPath("ROMDIR", newValue) }
    }

    var isRomFolderComplete: Bool { isComplete("ROMDIR") }

    var mediaFolder: String? {
        get { pathText("MEDIADIR").map(decode) }
        set { setPath("MEDIADIR", newValue) }
    }

    var isMediaFolderComplete: Bool { isComplete("MEDIADIR") }

    /// JavaScript list of the arguments without the outer brackets, for example "'-fullscreen', '-joy'".
    var arguments: String? {
        guard let place = constant("ARGS"), place.count > 1, text[place.lowerBound] == Sign.openBracket, text[place.upperBound - 1] == Sign.closeBracket else { return nil }
        return text.text(place.lowerBound + 1, place.count - 2).trim()
    }

    /// Fails when the new list would break the script.
    func setArguments(_ value: String?) throws {
        guard let value = value?.trim(), value != arguments, let place = constant("ARGS") else { return }
        let code = try checked(value, t("Arguments"))
        text.replaceSubrange(place, with: Array("[\(code)]".utf8))
    }

    /// JavaScript object with the environment variables, with its braces.
    var environment: String? { variables.map { text.text($0.lowerBound, $0.count) } }

    /// Fails when the new object would break the script.
    func setEnvironment(_ value: String?) throws {
        guard let trimmed = value?.trim(), trimmed != environment, let place = variables else { return }
        let object = trimmed.isEmpty ? "{}" : trimmed
        if !object.hasPrefix("{") || !object.hasSuffix("}") { throw UserException(t("The environment variables have to be in braces, for example {HOME: '/data'}.")) }
        let code = try checked(object, t("Environment variables"))
        text.replaceSubrange(place, with: Array(code.utf8))
    }

    /// The scripts of websrv use both names.
    private var variables: Range<Int>? { constant("ENVVARS") ?? constant("ENV") }

    /// File extension of the ROM pictures this script looks for.
    var pictureExtension: String {
        let lower = text.map { (65...90).contains($0) ? $0 + 32 : $0 }
        return [".png'", ".png\"", ".png`"].contains { lower.indexOf(Array($0.utf8)) >= 0 } ? ".png" : ".jpg"
    }

    func toString() -> String { String(decoding: text, as: UTF8.self) }

    /// The content of the file. A script without changes is the same as before, byte for byte.
    func toBytes() -> [UInt8] { mark + text }

    // MARK: Finding and changing values

    /// A text in the script without its quotation marks, or a part of one.
    private struct Place {
        let range: Range<Int>
        let quote: UInt8
    }

    /// The value of "const NAME = value;". Values can go over several lines.
    private func constant(_ name: String) -> Range<Int>? {
        let name = Array(name.utf8)
        var found: Range<Int>?
        visitWords { word in
            guard declarations.contains(where: { word.range.count == $0.count && text.hasAt(word.range.lowerBound, $0) }) else { return true }
            var i = skipSpace(word.range.upperBound)
            guard text.hasAt(i, name), !isWord(i + name.count) else { return true }
            i = skipSpace(i + name.count)
            guard i < text.count, text[i] == Sign.equals else { return true }
            i = skipSpace(i + 1)
            let end = endOfValue(i)
            if end > i { found = i..<end }
            return found == nil
        }
        return found
    }

    /// The text behind "mainText:" or "secondaryText:". Scripts can have more menu entries inside of functions, so the one with the lowest nesting counts. The result
    /// is nil when the script calculates it, because it cannot be edited as text then.
    private func menuText(_ name: String) -> Place? {
        let name = Array(name.utf8)
        var best: Place?
        var bestDepth = Int.max
        visitWords { word in
            let isBetter = word.depth < bestDepth || (word.depth == bestDepth && best == nil)
            guard word.isName, isBetter, word.range.count == name.count, text.hasAt(word.range.lowerBound, name) else { return true }
            var i = skipSpace(word.range.upperBound)
            guard i < text.count, text[i] == Sign.colon else { return true }
            i = skipSpace(i + 1)
            bestDepth = word.depth
            best = nil
            guard i < text.count, isQuote(text[i]) else { return true }
            let (end, parts) = readText(i)
            // "text" + variable is calculated, too.
            let next = skipSpace(end)
            if parts.count == 1 && (next >= text.count || text[next] == Sign.comma || text[next] == Sign.closeBrace) { best = parts[0] }
            return true
        }
        return best
    }

    /// The last text of a path, such as '/roms/' in "window.workingDir + '/roms/'". An empty one only counts when there is no other.
    private func pathText(_ name: String) -> Place? {
        guard let value = constant(name) else { return nil }
        var parts: [Place] = []
        var i = value.lowerBound
        while i < value.upperBound {
            let next = skipComment(i)
            if next > i {
                i = next
            } else if isQuote(text[i]) {
                let (end, more) = readText(i)
                parts += more
                i = end
            } else {
                i += 1
            }
        }
        return parts.last { !$0.range.isEmpty } ?? parts.last
    }

    /// True when a path starts with its text. Only the quotation mark stands in front of it then.
    private func isComplete(_ name: String) -> Bool {
        guard let value = constant(name), let place = pathText(name) else { return false }
        return place.range.lowerBound == value.lowerBound + 1
    }

    /// The folder of the homebrew already stands in front of the text, also when the user writes it once more.
    private func setPath(_ name: String, _ value: String?) { setText(pathText(name), value?.removePrefix("${window.workingDir}")) }

    private func setText(_ place: Place?, _ value: String?) {
        guard let place, let value, Array(value.utf8) != decoded(place) else { return }
        var code: [UInt8] = []
        for sign in value.utf8 {
            // A dollar sign can start a calculated part.
            if sign == place.quote || sign == Sign.backslash || (place.quote == Sign.backtick && sign == Sign.dollar) {
                code += [Sign.backslash, sign]
            } else if sign == Sign.newLine {
                code += [Sign.backslash, UInt8(ascii: "n")]
            } else if sign >= Sign.space {
                code.append(sign)
            }
        }
        text.replaceSubrange(place.range, with: code)
    }

    private func decode(_ place: Place) -> String { String(decoding: decoded(place), as: UTF8.self) }

    /// The text of a place with the characters behind its codes.
    private func decoded(_ place: Place) -> [UInt8] {
        var result: [UInt8] = []
        let end = place.range.upperBound
        var i = place.range.lowerBound
        while i < end {
            let sign = text[i]
            i += 1
            if sign != Sign.backslash || i >= end {
                result.append(sign)
                continue
            }
            let escaped = text[i]
            i += 1
            switch escaped {
            case UInt8(ascii: "n"): result.append(Sign.newLine)
            case UInt8(ascii: "t"): result.append(9)
            case UInt8(ascii: "r"): break
            case UInt8(ascii: "u"), UInt8(ascii: "x"):
                if let (code, next) = readCode(i, end, escaped == UInt8(ascii: "u")) {
                    result += Array(String(code).utf8)
                    i = next
                } else {
                    result.append(escaped)
                }
            default: result.append(escaped)
            }
        }
        return result
    }

    /// The character of a code such as 00e4, {1F3AE} or, with two digits, e4, and the position behind it.
    private func readCode(_ start: Int, _ end: Int, _ isLong: Bool) -> (Unicode.Scalar, Int)? {
        if isLong && start < end && text[start] == Sign.openBrace {
            guard let close = text[start..<end].firstIndex(of: Sign.closeBrace), let code = number(start + 1, close) else { return nil }
            return Unicode.Scalar(UInt32(code)).map { ($0, close + 1) }
        }
        let next = start + (isLong ? 4 : 2)
        guard next <= end, let code = number(start, next) else { return nil }
        // Two codes can stand for one character.
        if isLong, UTF16.isLeadSurrogate(UInt16(code)), next + 6 <= end, text.hasAt(next, "\\u"), let second = number(next + 2, next + 6), UTF16.isTrailSurrogate(UInt16(second)) {
            return Unicode.Scalar(UInt32(0x10000 + (code - 0xD800) << 10 + second - 0xDC00)).map { ($0, next + 6) }
        }
        return (Unicode.Scalar(UInt32(code)) ?? "\u{FFFD}", next)
    }

    private func number(_ start: Int, _ end: Int) -> Int? {
        if start >= end || end - start > 6 { return nil }
        var value = 0
        for sign in text[start..<end] {
            guard let digit = hexDigit(sign) else { return nil }
            value = value * 16 + digit
        }
        return value
    }

    // MARK: Reading the code

    private struct Word {
        let range: Range<Int>
        let depth: Int
        /// True at the places where an object has the names of its values.
        let isName: Bool
    }

    /// Goes through all words of the code. Comments and texts are left out. The block returns false to stop.
    private func visitWords(_ block: (Word) -> Bool) {
        var depth = 0
        var before = Sign.comma
        var i = 0
        while i < text.count {
            let next = skipComment(i)
            if next > i {
                i = next
                continue
            }
            let sign = text[i]
            if isQuote(sign) {
                i = readText(i).end
            } else if isWord(i) {
                let start = i
                while isWord(i) { i += 1 }
                if !block(Word(range: start..<i, depth: depth, isName: before == Sign.comma || before == Sign.openBrace)) { return }
            } else {
                let space = spaceAt(i)
                if space > 0 {
                    i += space
                    continue
                }
                if isOpening(sign) { depth += 1 } else if isClosing(sign) { depth -= 1 }
                i += 1
            }
            before = sign
        }
    }

    /// End of an expression: a semicolon or comma on the same level, or a line end where the expression is complete.
    private func endOfValue(_ start: Int) -> Int {
        var depth = 0
        var end = start
        var i = start
        while i < text.count {
            let next = skipComment(i)
            if next > i {
                i = next
                continue
            }
            let sign = text[i]
            if isQuote(sign) {
                i = readText(i).end
                end = i
                continue
            }
            if isOpening(sign) {
                depth += 1
            } else if isClosing(sign) {
                if depth == 0 { return end }
                depth -= 1
            } else if depth == 0 && (sign == Sign.semicolon || sign == Sign.comma) {
                return end
            } else if depth == 0 && sign == Sign.newLine && end > start {
                let before = text[end - 1]
                let following = skipSpace(i)
                let after = following < text.count ? text[following] : 0
                if before != Sign.plus && before != Sign.equals && after != Sign.plus && after != Sign.point { return end }
            }
            let space = spaceAt(i)
            i += max(space, 1)
            if space == 0 { end = i }
        }
        return depth == 0 ? end : start
    }

    private func skipSpace(_ start: Int) -> Int {
        var i = start
        while i < text.count {
            let next = max(skipComment(i), i + spaceAt(i))
            if next == i { break }
            i = next
        }
        return i
    }

    /// The position behind a comment, or the same position when there is none.
    private func skipComment(_ i: Int) -> Int {
        guard text[i] == Sign.slash, i + 1 < text.count else { return i }
        if text[i + 1] == Sign.slash { return text[i...].firstIndex(of: Sign.newLine) ?? text.count }
        if text[i + 1] != Sign.star { return i }
        let end = text.indexOf([Sign.star, Sign.slash], from: i + 2)
        return end < 0 ? text.count : end + 2
    }

    /// Reads the text that starts at a quotation mark. Texts in backticks can have calculated parts, "${...}", and these can have such texts again.
    /// - Returns: The position behind the text and its parts: one, or with calculated parts the texts around them. There are none when the text has no end.
    private func readText(_ start: Int) -> (end: Int, parts: [Place]) {
        // The open texts with their quotation mark and the number of open braces in the calculated part they are in.
        var open: [(quote: UInt8, braces: Int)] = [(text[start], 0)]
        var parts: [Place] = []
        var first = start + 1
        var i = start + 1
        while i < text.count {
            let sign = text[i]
            let last = open.count - 1
            let quote = open[last].quote
            if open[last].braces > 0 {
                let next = skipComment(i)
                if next > i {
                    i = next
                    continue
                }
                i += 1
                if isQuote(sign) {
                    open.append((sign, 0))
                } else if sign == Sign.openBrace {
                    open[last].braces += 1
                } else if sign == Sign.closeBrace {
                    open[last].braces -= 1
                    if last == 0 && open[0].braces == 0 { first = i }
                }
            } else if sign == Sign.backslash {
                i += 2
            } else if sign == quote {
                if last == 0 { return (i + 1, parts + [Place(range: first..<i, quote: quote)]) }
                open.removeLast()
                i += 1
            } else if sign == Sign.newLine && quote != Sign.backtick {
                if last == 0 { return (i + 1, []) }
                open.removeLast()
                i += 1
            } else if quote == Sign.backtick && sign == Sign.dollar && i + 1 < text.count && text[i + 1] == Sign.openBrace {
                if last == 0 { parts.append(Place(range: first..<i, quote: quote)) }
                open[last].braces = 1
                i += 2
            } else {
                i += 1
            }
        }
        return (text.count, [])
    }

    /// True for a letter, digit, underscore or dollar sign. Other alphabets need more than one byte for a letter.
    private func isWord(_ i: Int) -> Bool {
        guard i < text.count else { return false }
        switch text[i] {
        case 48...57, 65...90, 97...122, UInt8(ascii: "_"), Sign.dollar: return true
        case 128...: return spaceAt(i) == 0
        default: return false
        }
    }

    /// The number of bytes of the blank or line break at a position, 0 when there is none.
    private func spaceAt(_ i: Int) -> Int {
        let sign = text[i]
        if sign < 128 { return sign == Sign.space || (9...13).contains(sign) ? 1 : 0 }
        return wideSpaces.first { text.hasAt(i, $0) }?.count ?? 0
    }
}

/// Signs of the code that have a meaning.
private enum Sign {
    static let newLine = UInt8(ascii: "\n")
    static let space = UInt8(ascii: " ")
    static let quote = UInt8(ascii: "\"")
    static let dollar = UInt8(ascii: "$")
    static let apostrophe = UInt8(ascii: "'")
    static let star = UInt8(ascii: "*")
    static let plus = UInt8(ascii: "+")
    static let comma = UInt8(ascii: ",")
    static let point = UInt8(ascii: ".")
    static let slash = UInt8(ascii: "/")
    static let colon = UInt8(ascii: ":")
    static let semicolon = UInt8(ascii: ";")
    static let equals = UInt8(ascii: "=")
    static let openBracket = UInt8(ascii: "[")
    static let backslash = UInt8(ascii: "\\")
    static let closeBracket = UInt8(ascii: "]")
    static let backtick = UInt8(ascii: "`")
    static let openBrace = UInt8(ascii: "{")
    static let closeBrace = UInt8(ascii: "}")
}

private let byteOrderMark: [UInt8] = [0xEF, 0xBB, 0xBF]
private let declarations = ["const", "let", "var"].map { Array($0.utf8) }
private let openings: [UInt8] = Array("([{".utf8)
private let closings: [UInt8] = Array(")]}".utf8)

/// Blanks outside of ASCII. Text from web pages often has the first one.
private let wideSpaces: [[UInt8]] = {
    let first = "\u{A0}\u{1680}\u{2000}\u{2001}\u{2002}\u{2003}\u{2004}\u{2005}\u{2006}\u{2007}\u{2008}\u{2009}"
    let others = "\u{200A}\u{2028}\u{2029}\u{202F}\u{205F}\u{3000}\u{FEFF}"
    return (first + others).unicodeScalars.map { Array(String($0).utf8) }
}()

private func isQuote(_ sign: UInt8) -> Bool { sign == Sign.apostrophe || sign == Sign.quote || sign == Sign.backtick }

private func isOpening(_ sign: UInt8) -> Bool { openings.contains(sign) }

private func isClosing(_ sign: UInt8) -> Bool { closings.contains(sign) }

/// Returns the code for the script. An open bracket or quotation mark would break the whole script.
private func checked(_ text: String, _ what: String) throws -> String {
    let code = Array(text.utf8)
    var open: [UInt8] = []
    var isLineComment = false
    var isLongComment = false
    var i = 0
    while i < code.count {
        let sign = code[i]
        let next = i + 1 < code.count ? code[i + 1] : 0
        if sign == Sign.semicolon { throw UserException(t("{0}: There is a semicolon outside of a text.", what)) }
        if isLineComment {
            isLineComment = sign != Sign.newLine
        } else if isLongComment {
            if sign == Sign.star && next == Sign.slash {
                isLongComment = false
                i += 1
            }
        } else if sign == Sign.slash && next == Sign.slash {
            isLineComment = true
        } else if sign == Sign.slash && next == Sign.star {
            isLongComment = true
            i += 1
        } else if isQuote(sign) {
            i = try endOfText(code, i, what)
        } else if isOpening(sign) {
            open.append(sign)
        } else if let kind = closings.firstIndex(of: sign) {
            if open.popLast() != openings[kind] { throw UserException(t("{0}: The brackets do not match.", what)) }
        }
        i += 1
    }
    if !open.isEmpty || isLongComment { throw UserException(t("{0}: A bracket is not closed.", what)) }
    // Without a new line everything that follows would be a part of the comment.
    return isLineComment ? text + "\n" : text
}

/// The position of the quotation mark that ends a text.
private func endOfText(_ code: [UInt8], _ start: Int, _ what: String) throws -> Int {
    let quote = code[start]
    var i = start + 1
    while i < code.count && code[i] != quote {
        // Only texts in backticks can go over several lines.
        if code[i] == Sign.newLine && quote != Sign.backtick { break }
        i += code[i] == Sign.backslash ? 2 : 1
    }
    if i >= code.count || code[i] != quote { throw UserException(t("{0}: A quotation mark is not closed.", what)) }
    return i
}
