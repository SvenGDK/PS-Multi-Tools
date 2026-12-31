import Foundation

/// Letters of the codes.
enum CodeLetters: CaseIterable {
    case unchanged
    case lower
    case upper

    var label: String {
        switch self {
        case .unchanged: return t("Letters as they are")
        case .lower: return t("Lowercase letters")
        case .upper: return t("Uppercase letters")
        }
    }
}

/// Converts cheats between PNACH files of PCSX2 and RAW codes for Open PS2 Loader and cheat devices.
enum CheatCodes {
    private static let maxFileSize = 4 << 20

    /// Turns a PNACH file into RAW codes, line by line. Titles and descriptions become comments.
    /// Lines that have no RAW form, such as patches for the I/O processor, stay as they are.
    static func toRaw(_ pnach: String, skipTitle: Bool = false, skipBlankLines: Bool = false, letters: CodeLetters = .unchanged) -> String {
        var result = ""
        for line in lines(pnach) {
            let raw = toRawLine(line, skipTitle, letters)
            if !skipBlankLines || !raw.unicodeScalars.allSatisfy({ isSpace($0) }) { result += raw + "\n" }
        }
        return result
    }

    /// Turns RAW codes into a PNACH file. Comments stay comments, other texts between the codes are taken as names of the cheats that follow.
    /// - Parameters:
    ///   - raw: Lines with two numbers of eight digits.
    ///   - title: Title of the game, written as "gametitle". Empty for none.
    ///   - namesAsGroups: Writes a name as "[Name]", so PCSX2 2.x shows a switch for each cheat. Otherwise it becomes a comment.
    ///   - skipBlankLines: Leaves out empty lines.
    ///   - letters: Letters of the codes.
    static func toPnach(_ raw: String, title: String = "", namesAsGroups: Bool = true, skipBlankLines: Bool = false, letters: CodeLetters = .upper) -> String {
        var titles: [String] = []
        var result: [String] = []
        let name = title.trimSpaces()
        if !name.isEmpty { titles.append("gametitle=" + name) }
        for line in lines(raw) {
            let text = line.trimmed
            if text.signs.isEmpty {
                if !skipBlankLines { result.append("") }
            } else if let code = line.rawCode {
                let note = code.note.trimmed
                let comment = note.signs.isEmpty ? "" : (note.begins(with: "//") ? " " : " // ") + note.text
                let patch = "patch=1,EE,\(change(code.address, letters)),extended,\(change(code.value, letters))" + comment
                // Codes that start with 9 or F switch a cheat device on. PCSX2 needs none and would report an error.
                result.append("9Ff".contains(code.address.prefix(1)) ? "// " + patch : patch)
            } else if text.begins(with: "//[") && text.signs.last == "]" {
                result.append(namesAsGroups ? text.part(2, text.signs.count) : text.text)
            } else if text.begins(with: "//") {
                result.append(text.text)
            } else if text.signs[0] == "#" || text.signs[0] == ";" {
                result.append("//" + text.part(1, text.signs.count))
            } else if let game = text.gameName {
                if name.isEmpty { titles.insert("gametitle=" + game, at: 0) }
            } else if text.isKnown {
                result.append(text.text)
            } else {
                result.append(namesAsGroups ? "[" + text.text.trim { $0 == "[" || $0 == "]" } + "]" : "// " + text.text)
            }
        }
        removeEmptyGroups(&result)
        return (titles + result).map { $0 + "\n" }.joined()
    }

    /// Number of codes in a text of either form.
    static func count(_ text: String) -> Int { lines(text).filter { $0.patch() != nil || $0.rawCode != nil }.count }

    /// True when a text contains PNACH patches, false when it contains RAW codes.
    static func isPnach(_ text: String) -> Bool { lines(text).contains { $0.patch() != nil } }

    /// True when more than one letter was added at once. Such a text comes from the clipboard, so its content knows the direction.
    static func isPasted(_ before: String, _ after: String) -> Bool {
        let old = Array(before.unicodeScalars)
        let new = Array(after.unicodeScalars)
        let most = min(old.count, new.count)
        var start = 0
        while start < most && old[start] == new[start] { start += 1 }
        var end = 0
        while end < most - start && old[old.count - 1 - end] == new[new.count - 1 - end] { end += 1 }
        return new.count - start - end > 1
    }

    /// File name that PCSX2 looks for: "SLUS-20062_1A2B3C4D.pnach".
    static func pnachName(_ id: String, _ crc: Int) -> String { (id.isEmpty ? "" : id + "_") + hex(crc, digits: 8) + ".pnach" }

    /// Name for a file with converted cheats. The programs find their cheats by the id of the game, PCSX2 also needs the CRC of its program.
    /// - Parameters:
    ///   - source: Name of the file that the cheats come from, "" for typed text.
    ///   - game: Id and CRC from the disc image of the game, see ``Ps2Elf/ofDisc``.
    static func fileName(_ isPnach: Bool, source: String = "", game: Ps2Program? = nil) -> String {
        let stem = FileNames.stem(source).nilIfEmpty ?? "cheats"
        if isPnach { return game.map { pnachName($0.id, $0.crc) } ?? stem + ".pnach" }
        let id = game?.id ?? DiscIds.normalize(stem) ?? ""
        return (id.isEmpty ? stem : DiscIds.toBootName(id)) + ".cht"
    }

    /// Text for the number of codes in a converted text: "12 codes".
    static func countText(_ text: String) -> String {
        let count = count(text)
        return count == 0 ? t("No codes found") : t(count, "{0} code", "{0} codes", count)
    }

    /// Text of a file in UTF-8 or in the old Windows code page. Files that are no texts with cheats are refused.
    static func read(_ file: StorageFile) throws -> String {
        if file.size > maxFileSize { throw UserException(t("{0} is too large for a file with cheats.", file.name)) }
        let data = try file.readAll(maxSize: maxFileSize)
        if data.contains(0) { throw UserException(t("{0} is not a text file.", file.name)) }
        return decodeUtf8(data)?.trimStart("\u{FEFF}") ?? LegacyText.windows(1252)?.decode(data) ?? data.text(encoding: .isoLatin1)
    }

    /// A group without a patch, such as the mastercode, would be a switch without function.
    private static func removeEmptyGroups(_ lines: inout [String]) {
        var hasPatch = false
        for i in lines.indices.reversed() {
            if lines[i].utf8.first == 0x5B {
                if !hasPatch { lines[i] = "// " + String(lines[i].unicodeScalars.dropFirst().dropLast()) }
                hasPatch = false
            } else if lines[i].utf8.prefix(6).elementsEqual("patch=".utf8, by: { $0 == $1 || (65...90).contains($0) && $0 + 32 == $1 }) {
                hasPatch = true
            }
        }
    }

    private static func toRawLine(_ line: Line, _ skipTitle: Bool, _ letters: CodeLetters) -> String {
        if let tag = line.tag {
            switch tag.name {
            case "gametitle": return skipTitle ? "" : "//" + tag.value
            case "author": return "// author: " + tag.value
            default: return "//" + tag.value
            }
        }
        if line.setsPicture { return "" }
        if line.signs.first == "[" { return "//" + line.text }
        var result = ""
        var done = 0
        while let patch = line.patch(from: done) {
            // The first digit of a RAW code tells how many bytes it changes.
            let kind: String
            switch patch.size {
            case "word": kind = "2"
            case "half", "short": kind = "1"
            case "byte": kind = "0"
            default: kind = String(patch.address.prefix(1))
            }
            result += line.part(done, patch.start) + change(kind + patch.address.dropFirst(), letters) + " " + change(patch.value.padStart(8, "0"), letters)
            done = patch.end
        }
        return done == 0 ? line.text : result + line.part(done, line.signs.count)
    }

    private static func change(_ code: String, _ letters: CodeLetters) -> String {
        switch letters {
        case .lower: return code.lowercased()
        case .upper: return code.uppercased()
        case .unchanged: return code
        }
    }

    /// The lines of a text. The end of the last line does not start another one.
    private static func lines(_ text: String) -> [Line] {
        var lines: [Line] = []
        var signs: [Unicode.Scalar] = []
        var isAfterReturn = false
        for sign in text.unicodeScalars {
            let isSecondHalf = isAfterReturn && sign == "\n"
            isAfterReturn = sign == "\r"
            if isSecondHalf { continue }
            if sign != "\n" && sign != "\r" {
                signs.append(sign)
                continue
            }
            lines.append(Line(signs))
            signs.removeAll()
        }
        if !signs.isEmpty { lines.append(Line(signs)) }
        return lines
    }
}

extension CheatCodes {
    /// A line as a list of signs. Files with cheats can have a hundred thousand lines, and regular expressions would take many seconds for them.
    fileprivate struct Line {
        /// A patch such as "patch=1,EE,2012ABCD,word,00000001".
        struct Patch {
            /// Its first sign and the first one behind it.
            let start: Int
            let end: Int
            let address: String
            /// The word for the number of bytes, in small letters.
            let size: String
            let value: String
        }

        private static let tags = ["gametitle", "author", "comment", "description"].map(Word.init)
        private static let pictureSettings = ["gsaspectratio", "gsinterlacemode"].map(Word.init)
        private static let sizes = ["extended", "extends", "byte", "half", "short", "word"].map(Word.init)
        private static let patch = Word("patch")
        private static let processor = Word("ee")

        /// A word in small letters.
        private struct Word {
            let text: String
            let letters: [UInt32]

            init(_ text: String) {
                self.text = text
                letters = text.unicodeScalars.map(\.value)
            }
        }

        let signs: [Unicode.Scalar]

        init(_ signs: [Unicode.Scalar]) { self.signs = signs }

        var text: String { part(0, signs.count) }

        func part(_ start: Int, _ end: Int) -> String { String(String.UnicodeScalarView(signs[start..<end])) }

        /// Without spaces at both ends.
        var trimmed: Line {
            guard let first = signs.firstIndex(where: { !isSpace($0) }), let last = signs.lastIndex(where: { !isSpace($0) }) else { return Line([]) }
            return last - first == signs.count - 1 ? self : Line(Array(signs[first...last]))
        }

        func begins(with text: String) -> Bool { signs.starts(with: text.unicodeScalars) }

        /// A title or a description such as "gametitle = Name".
        var tag: (name: String, value: String)? {
            let start = skipSpaces(0)
            guard let name = Self.tags.first(where: { has($0, start) }), let value = skip("=", start + name.letters.count) else { return nil }
            return (name.text, Line(Array(signs[value...])).trimmed.text)
        }

        /// True for a setting of the picture. RAW codes have none.
        var setsPicture: Bool { signs.indices.contains { at in Self.pictureSettings.contains { hasSetting($0, at) } } }

        /// True for a line of a PNACH file, also when its patch has another form.
        var isKnown: Bool { hasSetting(Self.patch, 0) || Self.tags.contains { hasSetting($0, 0) } || Self.pictureSettings.contains { hasSetting($0, 0) } }

        /// The name in the first line of a CHT file of Open PS2 Loader, for example "Name /ID SLUS_200.62" with quotation marks around it.
        var gameName: String? {
            if signs.count < 3 || signs[0] != "\"" || signs[signs.count - 1] != "\"" { return nil }
            let inside = signs[1..<signs.count - 1]
            // The last word is the id, and "/ID" stands in front of it.
            var end = inside.lastIndex { isSpace($0) } ?? inside.startIndex
            while end > inside.startIndex && isSpace(inside[end - 1]) { end -= 1 }
            let hasId = !isSpace(inside[inside.endIndex - 1]) && end - inside.startIndex > 3 && inside[..<end].suffix(3).elementsEqual(["/", "I", "D"])
            return Line(Array(hasId ? inside[..<(end - 3)] : inside)).trimmed.text
        }

        /// A RAW code such as "2012ABCD 00000001" and what stands behind it.
        var rawCode: (address: String, value: String, note: Line)? {
            let address = skipSpaces(0)
            if hexDigits(address) != 8 { return nil }
            var value = address + 8
            while value < signs.count && (signs[value] == " " || signs[value] == "\t" || signs[value] == ":") { value += 1 }
            if value == address + 8 || hexDigits(value) != 8 { return nil }
            return (part(address, address + 8), part(value, value + 8), Line(Array(signs[(value + 8)...])))
        }

        /// The first patch from a place on.
        func patch(from first: Int = 0) -> Patch? {
            var start = first
            while start < signs.count {
                if let found = patch(at: start) { return found }
                start += 1
            }
            return nil
        }

        private func patch(at start: Int) -> Patch? {
            guard has(Self.patch, start), let number = skip("=", start + Self.patch.letters.count), number < signs.count, (48...57).contains(signs[number].value),
                  let processor = skip(",", number + 1), has(Self.processor, processor), let address = skip(",", processor + Self.processor.letters.count),
                  hexDigits(address) == 8, let size = skip(",", address + 8), let word = Self.sizes.first(where: { has($0, size) }),
                  let value = skip(",", size + word.letters.count) else { return nil }
            let end = value + hexDigits(value)
            if end == value || end > value + 8 || (end < signs.count && Self.isPartOfWord(signs[end])) { return nil }
            return Patch(start: start, end: end, address: part(address, address + 8), size: word.text, value: part(value, end))
        }

        /// True when a word stands at a place, in small or capital letters.
        private func has(_ word: Word, _ at: Int) -> Bool {
            if at + word.letters.count > signs.count { return false }
            for (i, letter) in word.letters.enumerated() {
                let value = signs[at + i].value
                if value != letter && ((65...90).contains(value) ? value + 32 : value) != letter { return false }
            }
            return true
        }

        /// True for a word with "=" directly behind it.
        private func hasSetting(_ word: Word, _ at: Int) -> Bool { has(word, at) && at + word.letters.count < signs.count && signs[at + word.letters.count] == "=" }

        private func skipSpaces(_ from: Int) -> Int {
            var at = from
            while at < signs.count && isSpace(signs[at]) { at += 1 }
            return at
        }

        /// The place behind a sign and the spaces around it. Nil when it does not stand there.
        private func skip(_ sign: Unicode.Scalar, _ from: Int) -> Int? {
            let at = skipSpaces(from)
            return at < signs.count && signs[at] == sign ? skipSpaces(at + 1) : nil
        }

        /// The number of hex digits from a place on.
        private func hexDigits(_ from: Int) -> Int {
            var at = from
            while at < signs.count, let digit = UInt8(exactly: signs[at].value), hexDigit(digit) != nil { at += 1 }
            return at - from
        }

        private static func isPartOfWord(_ sign: Unicode.Scalar) -> Bool {
            switch sign.properties.generalCategory {
            case .uppercaseLetter, .lowercaseLetter, .titlecaseLetter, .modifierLetter, .otherLetter, .nonspacingMark, .decimalNumber, .connectorPunctuation: return true
            default: return false
            }
        }
    }
}
