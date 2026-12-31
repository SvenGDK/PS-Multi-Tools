import Foundation

/// A value of a JSON text. Objects keep the order of their names and numbers their digits.
indirect enum Json: Equatable {
    case object(JsonObject)
    case list([Json])
    case text(String)
    /// A number, true or false, as it is written.
    case word(String)
    case null

    /// The object, nil for every other value.
    var object: JsonObject? { if case let .object(value) = self { value } else { nil } }

    var list: [Json]? { if case let .list(value) = self { value } else { nil } }

    var isText: Bool { if case .text = self { true } else { false } }

    var isNull: Bool { self == .null }

    /// The text of a value, nil for null, objects and lists.
    var asText: String? {
        switch self {
        case let .text(value), let .word(value): value
        default: nil
        }
    }

    /// A whole number, written as number or text, decimal or with 0x in front.
    var asInt: Int? {
        guard let text = asText?.trim() else { return nil }
        if text.hasPrefixIgnoreCase("0x") { return UInt(text.dropFirst(2), radix: 16).map { Int(bitPattern: $0) } }
        if let value = Int(text) { return value }
        guard let value = Double(text), value.isFinite else { return nil }
        return value >= 9.2e18 ? Int.max : value <= -9.2e18 ? Int.min : Int(value)
    }

    var asBool: Bool? {
        switch asText?.lowercased() {
        case "true": true
        case "false": false
        default: nil
        }
    }

    static func number(_ value: Int) -> Json { .word(String(value)) }

    static func bool(_ value: Bool) -> Json { .word(value ? "true" : "false") }

    /// The value of a name in an object. Nil for other values and missing names.
    subscript(_ name: String) -> Json? { object?[name] }

    /// Without blanks and line breaks.
    var written: String { ExactJson.write(self) }
}

/// Names and values of a JSON object in their order.
struct JsonObject: Equatable, Sequence, ExpressibleByDictionaryLiteral {
    private(set) var names: [String] = []
    private var values: [String: Json] = [:]

    init() {}

    init(dictionaryLiteral elements: (String, Json)...) { elements.forEach { self[$0.0] = $0.1 } }

    init(_ entries: [(String, Json)]) { entries.forEach { self[$0.0] = $0.1 } }

    /// A new name goes to the end. Nil removes it.
    subscript(_ name: String) -> Json? {
        get { values[name] }
        set {
            if let newValue {
                if values.updateValue(newValue, forKey: name) == nil { names.append(name) }
            } else if values.removeValue(forKey: name) != nil {
                names.removeAll { $0 == name }
            }
        }
    }

    var count: Int { names.count }

    var isEmpty: Bool { names.isEmpty }

    var entries: [(name: String, value: Json)] { names.map { ($0, values[$0]!) } }

    func makeIterator() -> IndexingIterator<[(name: String, value: Json)]> { entries.makeIterator() }

    /// The text of a value, "" when it is missing or has another type.
    func text(_ name: String) -> String { values[name]?.asText ?? "" }

    func int(_ name: String) -> Int? { values[name]?.asInt }

    func obj(_ name: String) -> JsonObject? { values[name]?.object }

    func list(_ name: String) -> [Json] { values[name]?.list ?? [] }

    static func == (a: JsonObject, b: JsonObject) -> Bool { a.names == b.names && a.values == b.values }
}

/// Damaged JSON.
final class JsonException: IOException, @unchecked Sendable {}

/// Reads JSON as consoles and servers send it: comments, commas at the end and words or numbers such as 0x80990015 without quotes are fine.
enum JsonText {
    /// Fails with a ``JsonException`` for damaged JSON.
    static func parse(_ text: String) throws -> Json {
        var reader = JsonParser(text.trimmingCharacters(in: CharacterSet(charactersIn: "\u{FEFF}\u{0} \r\n\t")), isStrict: false)
        return try reader.read()
    }

    static func parse(_ data: [UInt8]) throws -> Json { try parse(String(decoding: data, as: UTF8.self)) }

    /// The object of a text, or nil when the text is no JSON object.
    static func objectOf(_ text: String) -> JsonObject? { (try? parse(text))?.object }

    /// Text with quotes and escapes for a JSON value.
    static func quote(_ text: String) -> String { ExactJson.write(.text(text)) }
}

/// Reads JSON. Strict reading takes comments and commas at the end, but every word has to be a valid one and no name may appear twice.
struct JsonParser {
    private static let deepest = 64
    private let signs: [UInt16]
    private let isStrict: Bool
    private let allowsExtras: Bool
    private(set) var position = 0

    /// - Parameter allowsExtras: False refuses comments and commas at the end, too, as the standard demands it.
    init(_ text: String, isStrict: Bool, allowsExtras: Bool = true) {
        signs = Array(text.utf16)
        self.isStrict = isStrict
        self.allowsExtras = allowsExtras
    }

    /// The line of the current position, from 1.
    var line: Int { signs.prefix(position).reduce(1) { $1 == 10 ? $0 + 1 : $0 } }

    mutating func read() throws -> Json {
        let value = try value(0)
        if try next() != 0 { throw fail() }
        return value
    }

    private func fail() -> JsonException { JsonException("Damaged JSON in line \(line)") }

    private mutating func value(_ depth: Int) throws -> Json {
        switch try next() {
        case 123: return .object(try group(depth + 1))
        case 91: return .list(try list(depth + 1))
        case 34: return .text(try string())
        default: return try word()
        }
    }

    private mutating func group(_ depth: Int) throws -> JsonObject {
        if depth > Self.deepest { throw fail() }
        position += 1
        var result = JsonObject()
        while true {
            let sign = try next()
            if sign == 125 { break }
            let name: String
            if sign == 34 { name = try string() } else if isStrict { throw fail() } else { name = try plainWord() }
            if try next() != 58 { throw fail() }
            position += 1
            // Nobody knows which one of two values with the same name counts for the console.
            if isStrict && result[name] != nil { throw fail() }
            result[name] = try value(depth)
            try passComma(125)
        }
        position += 1
        return result
    }

    private mutating func list(_ depth: Int) throws -> [Json] {
        if depth > Self.deepest { throw fail() }
        position += 1
        var result: [Json] = []
        while try next() != 93 {
            result.append(try value(depth))
            try passComma(93)
        }
        position += 1
        return result
    }

    /// Behind a value stands a comma or the end of the group.
    private mutating func passComma(_ end: UInt16) throws {
        let sign = try next()
        if sign == end { return }
        if sign != 44 { throw fail() }
        position += 1
        if !allowsExtras, try next() == end { throw fail() }
    }

    private mutating func string() throws -> String {
        var result: [UInt16] = []
        position += 1
        while position < signs.count {
            let sign = signs[position]
            switch sign {
            case 34:
                position += 1
                return String(decoding: result, as: UTF16.self)
            case 92:
                position += 1
                result.append(try escaped())
            default:
                if sign < 32 && isStrict { throw fail() }
                result.append(sign)
            }
            position += 1
        }
        throw fail()
    }

    private mutating func escaped() throws -> UInt16 {
        guard position < signs.count else { throw fail() }
        switch signs[position] {
        case 34, 92, 47: return signs[position]
        case 98: return 8
        case 102: return 12
        case 110: return 10
        case 114: return 13
        case 116: return 9
        case 117:
            var code = 0
            for _ in 0..<4 {
                position += 1
                guard position < signs.count, signs[position] < 128, let digit = hexDigit(UInt8(signs[position])) else { throw fail() }
                code = code * 16 + digit
            }
            return UInt16(code)
        default: throw fail()
        }
    }

    private static let number = Pattern("-?(0|[1-9][0-9]*)(\\.[0-9]+)?([eE][+-]?[0-9]+)?")

    private mutating func word() throws -> Json {
        let start = position
        let word = try plainWord()
        if word == "null" { return .null }
        if word == "true" || word == "false" || Self.number.matches(word) || !isStrict { return .word(word) }
        position = start
        throw fail()
    }

    private mutating func plainWord() throws -> String {
        let start = position
        while position < signs.count, isPartOfWord(signs[position]) { position += 1 }
        if start == position { throw fail() }
        return String(decoding: signs[start..<position], as: UTF16.self)
    }

    private func isPartOfWord(_ sign: UInt16) -> Bool {
        switch sign {
        case 48...57, 65...90, 97...122, 43, 45, 46: true
        case 0...32, 34, 44, 58, 91, 93, 123, 125, 47, 92: false
        default: !isStrict
        }
    }

    /// The next sign that belongs to a value, 0 at the end.
    private mutating func next() throws -> UInt16 {
        while position < signs.count {
            switch signs[position] {
            case 32, 9, 13, 10: position += 1
            case 47 where allowsExtras: try skipComment()
            case 0: throw fail()
            default: return signs[position]
            }
        }
        return 0
    }

    private mutating func skipComment() throws {
        guard position + 1 < signs.count else { throw fail() }
        if signs[position + 1] == 47 {
            while position < signs.count && signs[position] != 10 { position += 1 }
        } else if signs[position + 1] == 42 {
            position += 2
            while position + 1 < signs.count && !(signs[position] == 42 && signs[position + 1] == 47) { position += 1 }
            if position + 1 >= signs.count { throw fail() }
            position += 2
        } else {
            throw fail()
        }
    }
}

/// JSON of a console that is changed and written back. Names keep their order and numbers their digits, and the output is the same as the one of the
/// desktop program.
enum ExactJson {
    /// Reads a text. Comments and commas at the end are fine, everything else must be valid JSON. `name` is the file for the error message.
    static func parse(_ text: String, _ name: String) throws -> Json {
        var parser = JsonParser(text, isStrict: true)
        do {
            return try parser.read()
        } catch is JsonException {
            throw FormatException(Texts.sentences(t("The data in {0} cannot be read.", name), t("Check line {0}.", parser.line)))
        }
    }

    /// With one value per line and `indent` once for each level, or without blanks and line breaks when it is nil.
    static func write(_ value: Json, indent: String? = nil, newLine: String = "\n") -> String {
        var output = ""
        write(&output, value, indent, newLine, 0)
        return output
    }

    private static func write(_ output: inout String, _ value: Json, _ indent: String?, _ newLine: String, _ depth: Int) {
        func line(_ depth: Int) {
            guard let indent else { return }
            output += newLine
            for _ in 0..<depth { output += indent }
        }
        switch value {
        case let .object(object):
            output += "{"
            for (i, entry) in object.entries.enumerated() {
                if i > 0 { output += "," }
                line(depth + 1)
                writeText(&output, entry.name)
                output += indent == nil ? ":" : ": "
                write(&output, entry.value, indent, newLine, depth + 1)
            }
            if !object.isEmpty { line(depth) }
            output += "}"
        case let .list(list):
            output += "["
            for (i, item) in list.enumerated() {
                if i > 0 { output += "," }
                line(depth + 1)
                write(&output, item, indent, newLine, depth + 1)
            }
            if !list.isEmpty { line(depth) }
            output += "]"
        case let .text(text): writeText(&output, text)
        case let .word(word): output += word
        case .null: output += "null"
        }
    }

    private static func writeText(_ output: inout String, _ text: String) {
        output += "\""
        for sign in text.unicodeScalars {
            switch sign.value {
            case 34: output += "\\\""
            case 92: output += "\\\\"
            case 10: output += "\\n"
            case 13: output += "\\r"
            case 9: output += "\\t"
            case 8: output += "\\b"
            case 12: output += "\\f"
            case 32...126: output.unicodeScalars.append(sign)
            // The desktop program writes both halves of such a character as code, too.
            case 0x10000...: for unit in String(sign).utf16 { writeCode(&output, unit) }
            default: if isPlain(sign) { output.unicodeScalars.append(sign) } else { writeCode(&output, UInt16(sign.value)) }
            }
        }
        output += "\""
    }

    private static func writeCode(_ output: inout String, _ code: UInt16) { output += "\\u" + hex(Int(code), digits: 4) }

    /// Characters without a glyph are written as code.
    private static func isPlain(_ sign: Unicode.Scalar) -> Bool {
        if sign.value == 0xFEFF { return false }
        switch sign.properties.generalCategory {
        case .unassigned, .privateUse, .control, .lineSeparator, .paragraphSeparator, .spaceSeparator: return false
        default: return true
        }
    }
}
