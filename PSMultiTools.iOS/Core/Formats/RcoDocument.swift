import Foundation

/// Kinds of values in a binary XML document with their numbers.
enum RcoValue: Int, CaseIterable, Sendable {
    case number = 1
    case fraction
    case text
    case wideText
    case hash
    case numbers
    case fractions
    case file
    case id
    case idLink
    case hashId
    case hashIdLink
}

/// A value of a node. Files have a position in the file area and an empty text.
struct RcoAttribute {
    let name: String
    /// Nil when it is unknown.
    let type: RcoValue?
    let text: String
    var offset = 0
    var size = 0
}

/// A node with its values.
final class RcoNode {
    let name: String
    let attributes: [RcoAttribute]
    fileprivate(set) var children: [RcoNode] = []

    init(name: String, attributes: [RcoAttribute]) {
        self.name = name
        self.attributes = attributes
    }

    /// Text of a value, "" when the node does not have it.
    subscript(_ attribute: String) -> String { attributes.first { $0.name == attribute }?.text ?? "" }
}

/// The binary form of XML that PS Vita, PS4 and PS5 use for resource containers ("RCOF") and string tables ("RCSF").
/// The header has nine pairs of position and size: tree, ids, hashed ids, text, wide text, hashes, whole numbers, fractions and files.
final class RcoDocument {
    fileprivate static let headerSize = 0x50
    fileprivate static let maxTables = 128 << 20

    /// Start of the area with files.
    let filesStart: Int
    let filesSize: Int
    let root: RcoNode

    private init(_ source: RandomSource) throws {
        let header = try source.readAt(0, Self.headerSize)
        var places: [(start: Int, size: Int)] = []
        for i in 0..<9 {
            let start = header.u32le(8 + i * 8)
            let size = header.u32le(12 + i * 8)
            if start > source.size || size > source.size - start { throw Self.damaged() }
            places.append((start, size))
        }
        let files = places.removeLast()
        if places.reduce(0, { $0 + $1.size }) > Self.maxTables { throw FormatException(t("The file is too large.")) }
        filesStart = files.start
        filesSize = files.size
        // The files themselves stay on the drive, because they can be large.
        var reader = NodeReader(try places.map { try source.readAt($0.start, $0.size) }, files.size)
        root = try reader.read()
    }

    static func isDocument(_ data: [UInt8]) -> Bool { data.count >= headerSize && (data.hasAt(0, "RCOF") || data.hasAt(0, "RCSF")) }

    static func parse(_ data: [UInt8]) throws -> RcoDocument { try parse(MemorySource(data)) }

    static func parse(_ source: RandomSource) throws -> RcoDocument {
        if try !isDocument(source.readUpTo(0, headerSize)) { throw FormatException(t("This is not a PS Vita, PS4 or PS5 resource file.")) }
        return try RcoDocument(source)
    }

    fileprivate static func damaged() -> FormatException { FormatException(t("The resource file is damaged. It points outside of the file.")) }

    /// The document as normal XML.
    /// - Parameter nameOfFile: Text for values that are files.
    func toXml(nameOfFile: (RcoAttribute) -> String = { "\($0.offset)+\($0.size)" }) -> String {
        var text = ""
        func indent(_ depth: Int) {
            text += "\n"
            for _ in 0..<depth { text += "  " }
        }
        // The depth of the tree is limited, so the calls inside of calls cannot become too many.
        func write(_ node: RcoNode, _ depth: Int) {
            let name = XmlNames.encode(node.name)
            if depth > 0 { indent(depth) }
            text += "<" + name
            var used = Set<String>()
            for item in node.attributes {
                let name = XmlNames.encode(item.name)
                if !used.insert(name).inserted { continue }
                text += " " + name + "=\""
                XmlNames.appendValue(&text, item.type == .file ? nameOfFile(item) : item.text)
                text += "\""
            }
            if node.children.isEmpty {
                text += " />"
                return
            }
            text += ">"
            for child in node.children { write(child, depth + 1) }
            indent(depth)
            text += "</" + name + ">"
        }
        write(root, 0)
        return text
    }

    /// A fraction with as few digits as it needs, such as 0.5, 12 or 1E-05. The desktop version writes the same texts.
    static func fraction(_ value: Float) -> String {
        if value.isNaN { return "NaN" }
        if value.isInfinite { return value > 0 ? "Infinity" : "-Infinity" }
        let sign = value.sign == .minus ? "-" : ""
        if value == 0 { return sign + "0" }
        // Swift writes the same digits, but in another form: 12.0 or 1e-05.
        let parts = value.magnitude.description.components(separatedBy: "e")
        let whole = parts[0].substringBefore(".")
        let all = whole + parts[0].substringAfter(".", "")
        let digits = all.trimStart("0").trimEnd("0")
        // Place of the point, counted from the first digit.
        let point = whole.count - (all.count - all.trimStart("0").count) + (parts.count > 1 ? Int(parts[1])! : 0)
        if point > max(digits.count, 9) || point < -3 {
            let rest = digits.count > 1 ? "." + digits.dropFirst() : ""
            return sign + digits.prefix(1) + rest + "E" + (point > 0 ? "+" : "-") + String(abs(point - 1)).padStart(2, "0")
        }
        if point <= 0 { return sign + "0." + String(repeating: "0", count: -point) + digits }
        if point >= digits.count { return sign + digits.padEnd(point, "0") }
        return sign + digits.prefix(point) + "." + digits.dropFirst(point)
    }
}

/// Reads the tree of nodes.
private struct NodeReader {
    private static let nodeSize = 28
    private static let attributeSize = 16
    private static let maxDepth = 100
    private static let none = 0xFFFF_FFFF

    /// The areas in the order of the header.
    private enum Area: Int {
        case tree
        case ids
        case hashedIds
        case text
        case wideText
        case hashes
        case numbers
        case fractions
    }

    private struct Place {
        let node: RcoNode
        let next: Int
        let child: Int
    }

    private struct Level {
        let parent: RcoNode
        let first: Int
        let depth: Int
    }

    private let areas: [[UInt8]]
    private let filesSize: Int
    private var seen = Set<Int>()
    /// Many values can point to the same long text. No real file has so much of it that this gets used up.
    private var free = RcoDocument.maxTables

    init(_ areas: [[UInt8]], _ filesSize: Int) {
        self.areas = areas
        self.filesSize = filesSize
    }

    mutating func read() throws -> RcoNode {
        let root = try readNode(0)
        var open = [Level(parent: root.node, first: root.child, depth: 1)]
        while let level = open.popLast() {
            var position = level.first
            while position != Self.none {
                let place = try readNode(position)
                level.parent.children.append(place.node)
                if place.child != Self.none {
                    if level.depth >= Self.maxDepth { throw RcoDocument.damaged() }
                    open.append(Level(parent: place.node, first: place.child, depth: level.depth + 1))
                }
                position = place.next
            }
        }
        return root.node
    }

    private mutating func readNode(_ position: Int) throws -> Place {
        let tree = areas[Area.tree.rawValue]
        // A node that comes twice would be an endless list.
        if !seen.insert(position).inserted || position > tree.count - Self.nodeSize { throw RcoDocument.damaged() }
        let count = tree.u32le(position + 4)
        if count > (tree.count - position - Self.nodeSize) / Self.attributeSize { throw RcoDocument.damaged() }
        var attributes: [RcoAttribute] = []
        attributes.reserveCapacity(count)
        for i in 0..<count {
            let item = position + Self.nodeSize + i * Self.attributeSize
            let name = try textAt(.text, tree.u32le(item))
            attributes.append(try readAttribute(name, RcoValue(rawValue: tree.i32le(item + 4)), tree.u32le(item + 8), tree.u32le(item + 12)))
        }
        return Place(node: RcoNode(name: try textAt(.text, tree.u32le(position)), attributes: attributes), next: tree.u32le(position + 16), child: tree.u32le(position + 20))
    }

    private mutating func readAttribute(_ name: String, _ type: RcoValue?, _ start: Int, _ count: Int) throws -> RcoAttribute {
        let text: String
        switch type {
        case .number: text = String(Int32(truncatingIfNeeded: start))
        case .fraction: text = Self.fraction(start)
        case .text: text = try textAt(.text, start)
        case .wideText:
            let data = try part(.wideText, start * 2, count)
            let units = (0..<count / 2).map { UInt16(data.u16le(data.startIndex + $0 * 2)) }
            // Half a character at the end is no character.
            text = String(decoding: units, as: UTF16.self) + (count % 2 == 0 ? "" : "\u{FFFD}")
        case .hash: text = Array(try part(.hashes, start, count)).toHex()
        case .numbers:
            let data = try part(.numbers, start * 4, count * 4)
            text = (0..<count).map { String(Int32(truncatingIfNeeded: data.u32le(data.startIndex + $0 * 4))) }.joined(separator: ",")
        case .fractions:
            let data = try part(.fractions, start * 4, count * 4)
            text = (0..<count).map { Self.fraction(data.u32le(data.startIndex + $0 * 4)) }.joined(separator: ",")
        // Lists of ids start with the position of the node that has the id.
        case .id, .idLink: text = try textAt(.ids, start + 4)
        case .hashId, .hashIdLink:
            let data = try part(.hashedIds, start + 4, 4)
            text = hex32(data.u32le(data.startIndex))
        case .file:
            if start > filesSize || count > filesSize - start { throw RcoDocument.damaged() }
            return RcoAttribute(name: name, type: type, text: "", offset: start, size: count)
        case nil: text = ""
        }
        return RcoAttribute(name: name, type: type, text: text)
    }

    private static func fraction(_ bits: Int) -> String { RcoDocument.fraction(Float(bitPattern: UInt32(truncatingIfNeeded: bits))) }

    /// The bytes of a part, which has to be inside of the area.
    private mutating func part(_ area: Area, _ offset: Int, _ size: Int) throws -> ArraySlice<UInt8> {
        let data = areas[area.rawValue]
        if offset + size > data.count { throw RcoDocument.damaged() }
        try take(size)
        return data[offset..<offset + size]
    }

    private mutating func textAt(_ area: Area, _ offset: Int) throws -> String {
        let data = areas[area.rawValue]
        if offset >= data.count { throw RcoDocument.damaged() }
        let text = data.zeroTerminated(offset, data.count - offset)
        try take(text.utf8.count)
        return text
    }

    private mutating func take(_ size: Int) throws {
        free -= size
        if free < 0 { throw FormatException(t("The file is too large.")) }
    }
}

private extension ArraySlice where Element == UInt8 {
    @inline(__always) func u16le(_ offset: Int) -> Int { Int(self[offset]) | Int(self[offset + 1]) << 8 }

    @inline(__always) func u32le(_ offset: Int) -> Int { u16le(offset) | u16le(offset + 2) << 16 }
}

/// Names and values in XML.
private enum XmlNames {
    private static let escaped = Pattern("_[xX]([0-9a-fA-F]{4}|[0-9a-fA-F]{8})_")

    /// A name that XML allows: every sign that is no Latin letter becomes its number, a space for example "_x0020_".
    static func encode(_ name: String) -> String {
        if name.isEmpty { return "_" }
        let signs = Array(name.unicodeScalars)
        if signs.indices.allSatisfy({ isNamePart(signs[$0], isFirst: $0 == 0) }) && !name.containsIgnoreCase("_x") { return name }
        // Names that look like an encoded sign are encoded, too.
        let starts = Set(escaped.findAll(name).map(\.range.location))
        var text = ""
        var place = 0
        for (i, sign) in signs.enumerated() {
            if isNamePart(sign, isFirst: i == 0) && !starts.contains(place) {
                text.unicodeScalars.append(sign)
            } else {
                text += "_x" + hex(Int(sign.value), digits: sign.value > 0xFFFF ? 8 : 4) + "_"
            }
            place += sign.value > 0xFFFF ? 2 : 1
        }
        return text
    }

    private static func isNamePart(_ sign: Unicode.Scalar, isFirst: Bool) -> Bool {
        switch sign {
        case "a"..."z", "A"..."Z", "_", "\u{C0}"..."\u{D6}", "\u{D8}"..."\u{F6}", "\u{F8}"..."\u{FF}": true
        case "0"..."9", "-", ".", "\u{B7}": !isFirst
        default: false
        }
    }

    /// Adds the value of an attribute. Signs that XML does not know become a question mark in a box.
    static func appendValue(_ text: inout String, _ value: String) {
        if value.utf8.allSatisfy({ (32..<127).contains($0) && $0 != 34 && $0 != 38 && $0 != 60 && $0 != 62 }) {
            text += value
            return
        }
        let hasUnknown = value.unicodeScalars.contains { !isKnown($0) }
        for sign in value.unicodeScalars {
            switch sign {
            case "&": text += "&amp;"
            case "<": text += "&lt;"
            case ">": text += "&gt;"
            case "\"": text += "&quot;"
            case "\t": text += "&#x9;"
            case "\n": text += "&#xA;"
            case "\r": text += "&#xD;"
            default:
                if !isKnown(sign) {
                    text += "\u{FFFD}"
                } else if hasUnknown && sign.value > 0xFFFF {
                    // The desktop version checks both halves of the sign on their own then.
                    text += "\u{FFFD}\u{FFFD}"
                } else {
                    text.unicodeScalars.append(sign)
                }
            }
        }
    }

    private static func isKnown(_ sign: Unicode.Scalar) -> Bool {
        switch sign {
        case "\t", "\n", "\r", " "..."\u{D7FF}", "\u{E000}"..."\u{FFFD}", "\u{10000}"..."\u{10FFFF}": true
        default: false
        }
    }
}
