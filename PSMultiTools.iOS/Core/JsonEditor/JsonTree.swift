import Foundation

/// A value of a JSON text: ``JsonGroup``, ``JsonList`` or ``JsonValue``. The tree can be changed. Values from a file remember how they were written there, for
/// example 1.0 or "\u00e9".
class JsonNode {
    /// A text or number as text, "" for lists, groups and null.
    var asText: String { "" }

    fileprivate init() {}

    /// Reads one value. Comments and commas at the end are refused. Fails with a ``FormatException`` that names the place.
    static func parse(_ text: String) throws -> JsonNode { try JsonTreeReader(text).parse().root }

    /// The value as JSON on several lines, for a field that shows it.
    final func toReadableText() -> String {
        var text = ""
        Self.writeReadable(&text, self, 0)
        return text
    }

    private static func writeReadable(_ text: inout String, _ node: JsonNode, _ depth: Int) {
        switch node {
        case let node as JsonValue: text += node.json
        case let node as JsonGroup:
            text += "{"
            for (i, entry) in node.entries.enumerated() {
                startLine(&text, i, depth + 1)
                JsonValue.quote(&text, entry.name)
                text += ": "
                writeReadable(&text, entry.value, depth + 1)
            }
            endGroup(&text, node.size, depth, "}")
        case let node as JsonList:
            text += "["
            for (i, item) in node.items.enumerated() {
                startLine(&text, i, depth + 1)
                writeReadable(&text, item, depth + 1)
            }
            endGroup(&text, node.items.count, depth, "]")
        default: break
        }
    }

    private static func startLine(_ text: inout String, _ index: Int, _ depth: Int) {
        text += index > 0 ? ",\n" : "\n"
        for _ in 0..<depth { text += "  " }
    }

    private static func endGroup(_ text: inout String, _ count: Int, _ depth: Int, _ end: String) {
        if count > 0 {
            text += "\n"
            for _ in 0..<depth { text += "  " }
        }
        text += end
    }
}

/// A text, a number, true, false or null.
final class JsonValue: JsonNode, CustomStringConvertible {
    enum Kind: Sendable {
        case text
        case number
        case `switch`
        case null
    }

    /// The value as it stands in the file.
    let json: String
    let kind: Kind

    /// A value whose text is valid JSON.
    init(json: String, kind: Kind) {
        self.json = json
        self.kind = kind
        super.init()
    }

    static func of(_ text: String) -> JsonValue {
        var json = ""
        quote(&json, text)
        return JsonValue(json: json, kind: .text)
    }

    static func of(_ number: Int) -> JsonValue { JsonValue(json: String(number), kind: .number) }

    static func of(_ isOn: Bool) -> JsonValue { JsonValue(json: isOn ? "true" : "false", kind: .switch) }

    /// The value null.
    static func ofNothing() -> JsonValue { JsonValue(json: "null", kind: .null) }

    override var asText: String {
        switch kind {
        case .text:
            let signs = Array(json.utf16)
            let letters = Self.decode(signs, 1, signs.count - 1)
            // Half a character cannot be shown, so the text stays as it is written.
            return Self.hasHalfCharacter(letters) ? String(decoding: signs[1..<signs.count - 1], as: UTF16.self) : String(decoding: letters, as: UTF16.self)
        case .null: return ""
        case .number, .switch: return json
        }
    }

    /// The value when it is a whole number.
    var asNumber: Int? { kind == .number ? Int(json) : nil }

    var isOn: Bool { json == "true" }

    /// Compares two values by their content: "a" and "\u0061" are the same text.
    func isSameAs(_ other: JsonValue) -> Bool { kind == other.kind && (json.isExactly(other.json) || (kind == .text && asText.isExactly(other.asText))) }

    var description: String { json }

    /// Adds a text with quotes. Letters of all languages stay as they are.
    static func quote(_ target: inout String, _ value: String) {
        target += "\""
        for sign in value.unicodeScalars {
            switch sign {
            case "\"": target += "\\\""
            case "\\": target += "\\\\"
            case "\n": target += "\\n"
            case "\r": target += "\\r"
            case "\t": target += "\\t"
            case "\0"..."\u{1F}", "\u{7F}"..."\u{9F}": target += "\\u" + hex(Int(sign.value), digits: 4).lowercased()
            default: target.unicodeScalars.append(sign)
            }
        }
        target += "\""
    }

    /// The letters between two places of a JSON text, whose escapes are valid. The places count UTF-16 units.
    static func decode(_ json: String, _ start: Int, _ end: Int) -> String { String(decoding: decode(Array(json.utf16), start, end), as: UTF16.self) }

    static func decode(_ json: [UInt16], _ start: Int, _ end: Int) -> [UInt16] {
        let part = json[start..<end]
        if !part.contains(92) { return Array(part) }
        var letters: [UInt16] = []
        letters.reserveCapacity(part.count)
        var i = start
        while i < end {
            if json[i] != 92 {
                letters.append(json[i])
                i += 1
                continue
            }
            switch json[i + 1] {
            case 98: letters.append(8)
            case 102: letters.append(12)
            case 110: letters.append(10)
            case 114: letters.append(13)
            case 116: letters.append(9)
            case 117:
                letters.append(json[i + 2..<i + 6].reduce(0) { $0 << 4 | UInt16(hexDigit(UInt8(truncatingIfNeeded: $1)) ?? 0) })
                i += 4
            case let sign: letters.append(sign)
            }
            i += 2
        }
        return letters
    }

    /// Half of a pair such as "\ud83d" is valid JSON, but no valid text.
    static func hasHalfCharacter(_ letters: [UInt16]) -> Bool {
        var isOpen = false
        for sign in letters {
            let isSecond = (0xDC00..<0xE000).contains(sign)
            if isSecond != isOpen { return true }
            isOpen = (0xD800..<0xDC00).contains(sign)
        }
        return isOpen
    }
}

/// A list.
final class JsonList: JsonNode {
    var items: [JsonNode]

    init(_ items: [JsonNode] = []) {
        self.items = items
        super.init()
    }
}

/// Values with names in a fixed order. The functions with a path take one name after the other, for example "pubtools", "toolVersion".
final class JsonGroup: JsonNode {
    /// Two names are only the same when all of their signs are.
    private struct Name: Hashable {
        let text: String

        init(_ text: String) { self.text = text }

        static func == (a: Name, b: Name) -> Bool { a.text.isExactly(b.text) }

        func hash(into hasher: inout Hasher) { hasher.combine(text) }
    }

    private(set) var names: [String] = []
    private var values: [Name: JsonNode] = [:]

    override init() { super.init() }

    var size: Int { names.count }

    /// A copy of names and values, so the group can be changed while it is read.
    var entries: [(name: String, value: JsonNode)] { names.map { ($0, values[Name($0)]!) } }

    /// An existing name keeps its place, a new one comes last. Nil removes it.
    subscript(_ name: String) -> JsonNode? {
        get { values[Name(name)] }
        set {
            guard let newValue else {
                remove(name)
                return
            }
            if values.updateValue(newValue, forKey: Name(name)) == nil { names.append(name) }
        }
    }

    func contains(_ name: String) -> Bool { values[Name(name)] != nil }

    @discardableResult
    func remove(_ name: String) -> Bool {
        if values.removeValue(forKey: Name(name)) == nil { return false }
        names.removeAll { $0.isExactly(name) }
        return true
    }

    func find(_ path: [String]) -> JsonNode? {
        var node: JsonNode = self
        for part in path {
            guard let next = (node as? JsonGroup)?[part] else { return nil }
            node = next
        }
        return node
    }

    func find(_ path: String...) -> JsonNode? { find(path) }

    /// True when the name exists, also when its value is null.
    func has(_ path: [String]) -> Bool { find(path) != nil }

    func has(_ path: String...) -> Bool { has(path) }

    /// The text of a value, "" when it is missing or no text or number.
    func text(_ path: [String]) -> String { find(path)?.asText ?? "" }

    func text(_ path: String...) -> String { text(path) }

    /// The value of a whole number, nil when it is missing or something else.
    func number(_ path: String...) -> Int? { (find(path) as? JsonValue)?.asNumber }

    /// Sets a value. An existing name keeps its place. A new one is sorted in when the other names are sorted, as in the files of the PS5, else it comes last.
    func put(_ path: [String], _ value: JsonNode) throws {
        guard let last = path.last else { return }
        var group = self
        for (i, name) in path.dropLast().enumerated() {
            if let child = group[name] {
                guard let child = child as? JsonGroup else { throw Self.holdsSingleValue(Array(path[...i])) }
                group = child
            } else {
                let child = JsonGroup()
                group.insert(name, child)
                group = child
            }
        }
        if group.contains(last) { group[last] = value } else { group.insert(last, value) }
    }

    /// Removes a value and the groups around it that are empty then.
    @discardableResult
    func take(_ path: [String]) -> Bool {
        let parent = Array(path.dropLast())
        guard let last = path.last, let group = find(parent) as? JsonGroup, group.remove(last) else { return false }
        if group.size == 0 && !parent.isEmpty { take(parent) }
        return true
    }

    private func insert(_ name: String, _ value: JsonNode) {
        let isSorted = names.indices.dropFirst().allSatisfy { !Self.isBefore(names[$0], names[$0 - 1]) }
        let place = isSorted ? names.firstIndex { !Self.isBefore($0, name) } : nil
        names.insert(name, at: place ?? names.count)
        values[Name(name)] = value
    }

    /// The order of the files does not depend on a language.
    private static func isBefore(_ a: String, _ b: String) -> Bool { a.utf16.lexicographicallyPrecedes(b.utf16) }

    static func holdsSingleValue(_ path: [String]) -> UserException {
        UserException(t("\"{0}\" holds a single value in this file. Remove it first.", path.joined(separator: ".")))
    }
}
