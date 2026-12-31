import Foundation

/// A placeholder for a pattern. `token` is what stands in the pattern, for example "{Title}".
struct PatternField: Hashable {
    let name: String
    fileprivate let about: String

    var token: String { "{" + name + "}" }

    /// What it is replaced with.
    var description: String { t(about) }

    /// True when it needs the table with the Redump names.
    var needsTable: Bool { name == NamePattern.redump }
}

/// A pattern to choose from.
struct PatternPreset: Hashable {
    fileprivate let text: String
    let pattern: String

    var name: String { t(text) }

    /// True when it needs the table with the Redump names.
    var needsTable: Bool { pattern.contains("{" + NamePattern.redump + "}") }
}

/// The new name of a backup without extension, or the reason why there is none.
struct PatternResult {
    let name: String?
    let problem: String?
}

/// A pattern for file names such as "{Title} [{Id}]". The words of version 16 (GAMETITLE, GAMEID, REGION, EXTENSION) work too.
/// The extension always stays.
enum NamePattern {
    /// A pattern in its pieces: text that stays, and fields.
    private enum Piece {
        case text(String)
        case field(PatternField)
    }

    static let redump = "Redump"
    private static let version = "Version"
    private static let openSigns = "([{-_."
    private static let separators = "-_.,"
    private static let brackets: Set<String> = ["()", "[]", "{}"]
    private static let maxLength = 180

    /// File systems keep up to 255 bytes for a name. The rest is for endings such as " (Track 01).bin".
    private static let maxBytes = 220

    private static let token = Pattern("\\{([\\p{L}\\p{Mn}\\p{Nd}\\p{Pc}]+)\\}")
    private static let oldWord = Pattern("(?<!\\{)(GAMETITLE|GAMEID|REGION)(?!\\})")
    private static let oldExtension = Pattern("\\.?EXTENSION")
    private static let colon = Pattern("[\(blanks)]*:[\(blanks)]+")
    private static let emptyBrackets = Pattern("[\(blanks)]*(\\([\(blanks)]*v?[\(blanks)]*\\)|\\[[\(blanks)]*v?[\(blanks)]*\\])[\(blanks)]*")

    /// The pieces of the last pattern. A list uses the same pattern for all of its entries.
    private static let last = Atomic<(pattern: String, pieces: [Piece])>(("", []))

    static let fields: [PatternField] = [
        PatternField(name: "Title", about: mark("Title of the game")),
        PatternField(name: "Id", about: mark("Title ID, for example BLES01234")),
        PatternField(name: "Region", about: mark("Europe, USA, Japan, Asia, Korea or China")),
        PatternField(name: version, about: mark("Version of the game")),
        PatternField(name: "Type", about: mark("Game, Update or Add-on")),
        PatternField(name: "Console", about: "PS3, PS4, ..."),
        PatternField(name: "ContentId", about: mark("Content ID of a package")),
        PatternField(name: "Firmware", about: mark("Lowest firmware")),
        PatternField(name: redump, about: mark("PS3 discs: title, region and languages from the Redump database")),
        PatternField(name: "Name", about: mark("Current name without extension")),
    ]

    /// Patterns to choose from. The first five are those of version 16.
    static let presets: [PatternPreset] = [
        PatternPreset(text: mark("Title"), pattern: "{Title}"),
        PatternPreset(text: mark("Title [ID]"), pattern: "{Title} [{Id}]"),
        PatternPreset(text: mark("Title (ID)"), pattern: "{Title} ({Id})"),
        PatternPreset(text: mark("ID-[Title]"), pattern: "{Id}-[{Title}]"),
        PatternPreset(text: mark("Redump name"), pattern: "{Redump}"),
        PatternPreset(text: mark("Title (Region) [ID]"), pattern: "{Title} ({Region}) [{Id}]"),
        PatternPreset(text: mark("Title [ID] [Type] [Version]"), pattern: "{Title} [{Id}] [{Type}] [v{Version}]"),
    ]

    /// The pattern for the first start.
    static var `default`: PatternPreset { presets[1] }

    /// The pattern with a field in place of the signs from `start` to `end`, and the position behind it. A space keeps it apart from the text in front of it.
    /// Positions count UTF-16 units, like the ones of a text field. Without them the field comes last.
    static func add(_ pattern: String, _ field: PatternField, start: Int? = nil, end: Int? = nil) -> (text: String, position: Int) {
        let text = pattern as NSString
        let start = start ?? text.length
        let before = text.substring(to: start).last
        let isFree = before.map { $0.isWhitespace || openSigns.contains($0) } ?? true
        let added = isFree ? field.token : " " + field.token
        return (text.replacingCharacters(in: NSRange(location: start, length: (end ?? start) - start), with: added), start + added.utf16.count)
    }

    /// The pattern without a field. Brackets around the field and separators that would stand alone disappear, too.
    static func remove(_ pattern: String, _ field: PatternField) -> String {
        var text = pattern
        while let place = text.range(of: field.token, options: .literal) {
            var start = place.lowerBound
            var end = place.upperBound
            if field.name == version, start > text.startIndex, text[text.index(before: start)] == "v" { start = text.index(before: start) }
            while start > text.startIndex, end < text.endIndex, brackets.contains(String(text[text.index(before: start)]) + String(text[end])) {
                start = text.index(before: start)
                end = text.index(after: end)
            }
            let front = text[..<start]
            let before = String(front).trimEnd()
            let after = String(text[end...])
            if before.isEmpty {
                text = String(after.drop(while: isGap))
            } else if after.isBlank {
                text = before
                while let last = text.last, isGap(last) { text.removeLast() }
            } else if let last = before.last, separators.contains(last), after.trimStart().first == last {
                text = String(before.dropLast()).trimEnd() + after
            } else {
                // A blank in front of the field still keeps its neighbours apart.
                let needsBlank = before.count < front.count && after.first?.isWhitespace == false
                text = before + (needsBlank ? " " : "") + after
            }
        }
        return text
    }

    private static func isGap(_ sign: Character) -> Bool { sign.isWhitespace || separators.contains(sign) }

    /// Says what is wrong with a pattern, or nil.
    static func check(_ pattern: String, hasTable: Bool = RedumpTitles.current != nil) -> String? {
        let modern = modern(pattern)
        if modern.isBlank { return t("Enter a pattern, for example {Title} [{Id}].") }
        let used = token.findAll(modern)
        if let unknown = used.first(where: { fieldOf($0[1]) == nil }) { return t("There is no field {0}.", unknown.value) }
        if token.replace(modern, with: "").unicodeScalars.contains(where: { "{}/\\".unicodeScalars.contains($0) }) {
            return t("Use { and } only for fields. The characters / and \\ are not allowed.")
        }
        if used.isEmpty { return t("The pattern needs at least one field, for example {Title}. Otherwise all names would be the same.") }
        if hasTable || !used.contains(where: { fieldOf($0[1])?.needsTable == true }) { return nil }
        return t("The table with the Redump names is missing. Choose the file {0} first.", RedumpTitles.fileName)
    }

    /// Makes the new name of a backup.
    /// - Parameters:
    ///   - pattern: A pattern without mistakes, see ``check(_:hasTable:)``.
    ///   - presentName: The present name without extension.
    ///   - redumpName: Looks into the table with the Redump names.
    static func apply(_ pattern: String, _ info: BackupInfo, _ presentName: String, _ redumpName: () -> String?) -> PatternResult {
        var missing: String?
        var hasValue = false
        var name = ""
        for piece in piecesOf(pattern) {
            guard case let .field(field) = piece else {
                if case let .text(text) = piece { name += text }
                continue
            }
            let value = switch field.name {
            case "Title": info.title
            case "Id": info.id
            case "Region": info.region
            case version: info.version
            case "Type": info.type
            case "Console": nameOf(info.console)
            case "ContentId": info.contentId
            case "Firmware": info.firmware
            case redump: redumpName().orEmpty
            default: presentName
            }
            // A name without its main part makes no sense. Other missing values only leave a gap.
            if value.isEmpty && missing == nil && ["Title", "Id", "ContentId", redump].contains(field.name) { missing = field.name }
            hasValue = hasValue || !value.isEmpty
            name += cleanValue(value)
        }
        if let problem = problemOf(missing, hasValue, info) { return PatternResult(name: nil, problem: problem) }

        // Brackets around missing values disappear.
        var before = ""
        while name != before && (name.contains("(") || name.contains("[")) {
            before = name
            name = emptyBrackets.replace(name, with: " ")
        }
        name = joinBlanks(name).trimStart(" -_.").trimEnd(" -_.")
        if name.utf16.count > maxLength { name = cut(name, maxLength) }
        if name.isEmpty { return PatternResult(name: nil, problem: t("The new name would be empty.")) }
        name = FileNames.clean(name, fallback: presentName)
        while name.utf8.count > maxBytes { name = cut(name, name.utf16.count - 1) }
        return PatternResult(name: name, problem: nil)
    }

    private static func problemOf(_ missing: String?, _ hasValue: Bool, _ info: BackupInfo) -> String? {
        switch missing {
        case "Title": info.titleProblem ?? t("It has no title.")
        case "Id": t("It has no title ID.")
        case "ContentId": t("It has no content ID.")
        case redump: info.console != .ps3 ? t("Redump names are only available for PS3 discs.") : t("The Redump table has no name for {0}.", info.id)
        default: hasValue ? nil : t("None of the fields has a value.")
        }
    }

    private static func piecesOf(_ pattern: String) -> [Piece] {
        let known = last.value
        if known.pattern == pattern { return known.pieces }
        let text = modern(pattern) as NSString
        var pieces: [Piece] = []
        var at = 0
        for match in token.findAll(text as String) {
            guard let field = fieldOf(match[1]) else { continue }
            pieces.append(.text(text.substring(with: NSRange(location: at, length: match.range.location - at))))
            pieces.append(.field(field))
            at = match.range.location + match.range.length
        }
        pieces.append(.text(text.substring(from: at)))
        last.value = (pattern, pieces)
        return pieces
    }

    /// Translates the words of version 16 into fields.
    static func modern(_ pattern: String) -> String {
        oldWord.replace(oldExtension.replace(pattern, with: "")) {
            switch $0.value {
            case "GAMETITLE": "{Title}"
            case "GAMEID": "{Id}"
            default: "{Region}"
            }
        }
    }

    /// The console in file names.
    static func nameOf(_ console: ConsoleId) -> String { console.label }

    private static func fieldOf(_ name: String) -> PatternField? { fields.first { $0.name.equalsIgnoreCase(name) } }

    /// Characters that are not allowed in file names, replaced so that the text stays readable: "A: B" becomes "A - B".
    private static func cleanValue(_ value: String) -> String {
        let text = value.contains(":") ? colon.replace(value, with: " - ") : value
        var result = String.UnicodeScalarView()
        for sign in text.unicodeScalars {
            switch sign {
            case ":", "/", "\\", "|": result.append("-")
            case "\"": result.append("'")
            case "?", "*", "<", ">": break
            default: result.append(sign)
            }
        }
        return String(result)
    }

    /// Every group of blanks becomes one space.
    private static func joinBlanks(_ text: String) -> String {
        var result = String.UnicodeScalarView()
        for sign in text.unicodeScalars {
            if !sign.properties.isWhitespace { result.append(sign) } else if result.last != " " { result.append(" ") }
        }
        return String(result)
    }

    /// The first letters of a name, counted in UTF-16 units. Characters of two units, for example emoji, are not cut in half.
    private static func cut(_ name: String, _ length: Int) -> String {
        let units = Array(name.utf16)
        return String(decoding: units[..<(UTF16.isLeadSurrogate(units[length - 1]) ? length - 1 : length)], as: UTF16.self).trimEnd()
    }
}
