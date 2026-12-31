import Foundation

/// Where and why a JSON text cannot be read. Line and column start at 1, 0 means that the place is unknown.
struct JsonProblem: Error, Hashable, CustomStringConvertible {
    let message: String
    var line = 0
    var column = 0

    var description: String { line > 0 ? t("Line {0}, column {1}: {2}", line, column, message) : message }
}

/// ``JsonReader`` stops with this error at the first problem of a text.
extension JsonException {
    var problem: JsonProblem { cause as? JsonProblem ?? JsonProblem(message: message) }
}

enum JsonToken: Sendable {
    case none
    case groupStart
    case groupEnd
    case listStart
    case listEnd
    case name
    case text
    case number
    case `switch`
    case null
}

/// What a reader accepts although it is not valid JSON.
enum JsonTolerance: Sendable {
    case none
    case comments

    /// Comments and a comma behind the last value.
    case all
}

/// Reads a JSON text piece by piece. The places of errors are those of the desktop program. All positions count UTF-16 units.
final class JsonReader {
    static let maxDepth = 64

    static let lastComma = mark("There is a comma after the last value.")
    static let noComma = mark("Unexpected character. A comma may be missing before it.")
    static let noQuote = mark("A closing \" is missing before the end of the line.")
    static let tooShort = mark("The file ends too early. It is damaged or incomplete.")
    static let notValid = mark("The text is not valid.")
    static let noValue = mark("A value is missing here, or a text has no quotes.")
    static let noName = mark("The name of a key needs quotes.")
    static let noColon = mark("A colon is missing after the name of a key.")
    static let noNumber = mark("The number has a wrong format.")
    static let backslash = mark("Write \\\\ for a single \\ in a text.")
    static let controlSign = mark("A text must not contain tabs or other control characters.")
    static let wrongBracket = mark("The closing bracket does not match the opening one.")
    static let behindEnd = mark("There is more text after the last bracket.")
    static let tooDeep = mark("Too many brackets are inside each other.")

    private(set) var token = JsonToken.none

    /// First sign of the token.
    private(set) var start = 0

    /// The place behind the token. Behind a name it is the place of the colon or of a blank before it.
    private(set) var end = 0

    let signs: [UInt16]
    private let tolerance: JsonTolerance
    private var position = 0
    /// The open groups and lists, true for a group.
    private var open: [Bool] = []

    convenience init(text: String, tolerance: JsonTolerance) { self.init(signs: Array(text.utf16), tolerance: tolerance) }

    init(signs: [UInt16], tolerance: JsonTolerance) {
        self.signs = signs
        self.tolerance = tolerance
    }

    /// Goes to the next token. False at the end of the text. Fails with a ``JsonException``.
    func next() throws -> Bool {
        try skipBlanks()
        switch token {
        case .none, .name: try readValue()
        case .groupStart: if try peek() == 125 { try close() } else { try readName() }
        case .listStart: if try peek() == 93 { try close() } else { try readValue() }
        case .groupEnd, .listEnd, .text, .number, .switch, .null:
            if open.isEmpty {
                if position == signs.count { return false }
                throw fail(Self.behindEnd)
            }
            try readNext()
        }
        return true
    }

    /// The letters of a name.
    func name() -> String { text() }

    /// The letters of a name or text.
    func text() -> String { String(decoding: letters(), as: UTF16.self) }

    /// Like ``text()``. Half of a character that takes two units only exists in this form.
    func letters() -> [UInt16] { JsonValue.decode(signs, start + 1, end - 1) }

    /// The token as it is written in the text.
    func raw() -> String { String(decoding: signs[start..<end], as: UTF16.self) }

    /// What follows a value inside of a group or list.
    private func readNext() throws {
        let isGroup = open.last!
        switch try peek() {
        case 44:
            position += 1
            if position == signs.count { throw fail(Self.tooShort, position - 1) }
            try skipBlanks()
            if try peek() == (isGroup ? 125 : 93) {
                if tolerance != .all { throw fail(Self.lastComma) }
                try close()
            } else if isGroup {
                try readName()
            } else {
                try readValue()
            }
        case 125, 93: try close()
        default: throw fail(Self.noComma)
        }
    }

    private func readName() throws {
        if try peek() != 34 { throw fail(Self.noName) }
        try readText()
        // No comment is possible between a name and its colon.
        skipSpaces()
        if try peek() != 58 { throw fail(Self.noColon) }
        position += 1
        token = .name
    }

    private func readValue() throws {
        let sign = try peek()
        switch sign {
        case 34: try readText()
        case 123, 91:
            if open.count == Self.maxDepth { throw fail(Self.tooDeep) }
            open.append(sign == 123)
            take(sign == 123 ? .groupStart : .listStart, 1)
        case 45, 48...57: try readNumber()
        case 116: try readWord([116, 114, 117, 101], .switch)
        case 102: try readWord([102, 97, 108, 115, 101], .switch)
        case 110: try readWord([110, 117, 108, 108], .null)
        default: throw fail(Self.noValue)
        }
    }

    private func close() throws {
        let isGroup = try peek() == 125
        if open.last != isGroup { throw fail(Self.wrongBracket) }
        open.removeLast()
        take(isGroup ? .groupEnd : .listEnd, 1)
    }

    private func readWord(_ word: [UInt16], _ kind: JsonToken) throws {
        for (i, sign) in word.enumerated() where at(position + i) != sign { throw fail(Self.noValue, position + i) }
        take(kind, word.count)
    }

    /// The sign at a place, 0 behind the end of the text. A real 0 is wrong everywhere.
    private func at(_ place: Int) -> UInt16 { place < signs.count ? signs[place] : 0 }

    private func readText() throws {
        var i = position + 1
        func next() throws -> UInt16 {
            i += 1
            if i >= signs.count { throw fail(Self.noQuote, i) }
            return signs[i]
        }
        i -= 1
        while true {
            let sign = try next()
            switch sign {
            case 34: return take(.text, i + 1 - position)
            case 10, 13: throw fail(Self.noQuote, i)
            case 0..<32: throw fail(Self.controlSign, i)
            case 92:
                switch try next() {
                case 34, 92, 47, 98, 102, 110, 114, 116: break
                case 117:
                    for _ in 0..<4 {
                        let digit = try next()
                        if digit > 127 || hexDigit(UInt8(digit)) == nil { throw fail(Self.backslash, i) }
                    }
                default: throw fail(Self.backslash, i)
                }
            case 0xD800..<0xDC00:
                // Both halves of a character.
                if !(0xDC00..<0xE000).contains(at(i + 1)) { throw fail(Self.notValid, i) }
                i += 1
            case 0xDC00..<0xE000: throw fail(Self.notValid, i)
            default: break
            }
        }
    }

    private func readNumber() throws {
        var i = position
        func digits() throws {
            let first = i
            while (48...57).contains(at(i)) { i += 1 }
            if i == first { throw fail(Self.noNumber, i) }
        }
        if signs[i] == 45 { i += 1 }
        if at(i) == 48 { i += 1 } else { try digits() }
        if at(i) == 46 {
            i += 1
            try digits()
        }
        if at(i) == 101 || at(i) == 69 {
            i += 1
            if at(i) == 43 || at(i) == 45 { i += 1 }
            try digits()
        }
        // The end of the text is only fine for a single number.
        let isComplete = i < signs.count ? [44, 125, 93, 32, 10, 13, 9, 47].contains(signs[i]) : open.isEmpty
        if !isComplete { throw fail(Self.noNumber, i) }
        take(.number, i - position)
    }

    private func take(_ kind: JsonToken, _ length: Int) {
        token = kind
        start = position
        position += length
        end = position
    }

    /// The next sign. Fails at the end of the text.
    private func peek() throws -> UInt16 {
        if position == signs.count { throw fail(Self.tooShort) }
        return signs[position]
    }

    private func skipSpaces() {
        while position < signs.count, [32, 10, 13, 9].contains(signs[position]) { position += 1 }
    }

    private func skipBlanks() throws {
        skipSpaces()
        while tolerance != .none, at(position) == 47 {
            if at(position + 1) == 42 {
                var i = position + 2
                while i + 1 < signs.count, signs[i] != 42 || signs[i + 1] != 47 { i += 1 }
                if i + 1 >= signs.count { throw fail(Self.tooShort, signs.count) }
                position = i + 2
            } else if at(position + 1) == 47 {
                while position < signs.count, signs[position] != 10, signs[position] != 13 { position += 1 }
            } else {
                return
            }
            skipSpaces()
        }
    }

    private func fail(_ message: String, _ place: Int? = nil) -> JsonException { Self.errorAt(signs, place ?? position, t(message)) }

    static func errorAt(_ signs: [UInt16], _ place: Int, _ message: String) -> JsonException {
        var line = 1
        var column = 1
        for sign in signs.prefix(place) {
            column += 1
            if sign == 10 {
                line += 1
                column = 1
            }
        }
        return JsonException(message, cause: JsonProblem(message: message, line: line, column: column))
    }
}

/// A text as tree with its layout.
struct ParsedJson {
    let root: JsonNode
    let style: JsonStyle
}

/// Builds the tree of a text and learns its layout.
struct JsonTreeReader {
    /// A group or list whose end was not read yet, with the first name that it has twice.
    private struct OpenNode {
        let node: JsonNode
        var repeated: String?
    }

    private let signs: [UInt16]
    private let tolerance: JsonTolerance

    init(_ text: String, tolerance: JsonTolerance = .none) {
        signs = Array(text.utf16)
        self.tolerance = tolerance
    }

    /// Fails with a ``FormatException`` that names the place of the error.
    func parse() throws -> ParsedJson {
        do {
            return try read()
        } catch let error as JsonException {
            throw FormatException(t("The text is not valid JSON. {0}", error.problem), cause: error)
        }
    }

    /// Fails with a ``JsonException``.
    func read() throws -> ParsedJson {
        let reader = JsonReader(signs: signs, tolerance: tolerance)
        let style = JsonStyle.Learner(signs)
        var open: [OpenNode] = []
        // The second place of every name that is used twice.
        var places: [String: Int] = [:]
        var repeated: String?
        var root: JsonNode?
        var name = ""
        while try reader.next() {
            style.read(reader)
            let node: JsonNode
            switch reader.token {
            case .name:
                let letters = reader.letters()
                if JsonValue.hasHalfCharacter(letters) { throw JsonReader.errorAt(signs, reader.start, t("The name of a key contains an incomplete character.")) }
                name = String(decoding: letters, as: UTF16.self)
                if let group = open.last?.node as? JsonGroup, group.contains(name) {
                    if places[name] == nil { places[name] = reader.start }
                    if open[open.count - 1].repeated == nil { open[open.count - 1].repeated = name }
                }
                continue
            case .groupEnd, .listEnd:
                let closed = open.removeLast()
                if repeated == nil { repeated = closed.repeated }
                continue
            case .groupStart: node = JsonGroup()
            case .listStart: node = JsonList()
            case .text: node = JsonValue(json: reader.raw(), kind: .text)
            case .number: node = JsonValue(json: reader.raw(), kind: .number)
            case .switch: node = JsonValue(json: reader.raw(), kind: .switch)
            case .null, .none: node = JsonValue.ofNothing()
            }
            switch open.last?.node {
            case let parent as JsonGroup: parent[name] = node
            case let parent as JsonList: parent.items.append(node)
            default: root = node
            }
            if !(node is JsonValue) {
                open.append(OpenNode(node: node))
                style.open(node)
            }
        }
        // Errors of the form come first, because they can be the reason for a name that seems to be there twice.
        if let repeated { throw JsonReader.errorAt(signs, places[repeated] ?? 0, t("The key \"{0}\" is used twice.", repeated)) }
        guard let root else { throw JsonReader.errorAt(signs, 0, t(JsonReader.notValid)) }
        return ParsedJson(root: root, style: style.finish())
    }
}
