import Foundation

/// Writes XML with an indentation of two blanks, element by element, so a long list does not have to be in memory.
final class XmlOutput {
    /// Names and values in their order. A value is a number or a text.
    typealias Attributes = [(name: String, value: CustomStringConvertible)]

    private static let bufferSize = 1 << 16
    private let stream: ByteOutput
    private var buffer: [UInt8] = []
    private var depth = 0

    init(stream: ByteOutput) {
        self.stream = stream
        buffer.reserveCapacity(Self.bufferSize + 4096)
        put("<?xml version=\"1.0\" encoding=\"utf-8\"?>\n")
    }

    /// An element with a text.
    func text(_ name: String, _ value: CustomStringConvertible, _ attributes: Attributes = []) throws {
        start(name, attributes)
        put(">")
        putText(value.description, false)
        put("</" + name + ">\n")
        try passOn()
    }

    /// An element without content.
    func empty(_ name: String, _ attributes: Attributes) throws {
        start(name, attributes)
        put("/>\n")
        try passOn()
    }

    /// An element with other elements. It has at least one.
    func group(_ name: String, _ attributes: Attributes = [], _ content: () throws -> Void) throws {
        start(name, attributes)
        put(">\n")
        depth += 1
        try content()
        depth -= 1
        indent()
        put("</" + name + ">\n")
        try passOn()
    }

    /// Writes everything that is still in memory. The stream stays open.
    func finish() throws {
        try stream.write(buffer)
        buffer.removeAll(keepingCapacity: true)
    }

    private func passOn() throws { if buffer.count >= Self.bufferSize { try finish() } }

    private func start(_ name: String, _ attributes: Attributes) {
        indent()
        put("<" + name)
        for (name, value) in attributes {
            put(" " + name + "=\"")
            putText(value.description, true)
            put("\"")
        }
    }

    private func indent() { buffer.append(contentsOf: repeatElement(UInt8(ascii: " "), count: 2 * depth)) }

    private func put(_ text: String) { buffer.append(contentsOf: text.utf8) }

    /// Characters that XML does not allow are left out.
    private func putText(_ text: String, _ isAttribute: Bool) {
        // Nearly all texts are names and numbers.
        if text.unicodeScalars.allSatisfy({ $0.isASCII && $0 >= " " && $0 != "&" && $0 != "<" && $0 != ">" && $0 != "\"" }) {
            put(text)
            return
        }
        let signs = Array(text.unicodeScalars)
        for (i, sign) in signs.enumerated() {
            switch sign {
            case "&": put("&amp;")
            case "<": put("&lt;")
            case ">": put("&gt;")
            case "\"" where isAttribute: put("&quot;")
            case "\t": put(isAttribute ? "&#x9;" : "\t")
            case "\n": put(isAttribute ? "&#xA;" : "\n")
            // Both signs together are one line break.
            case "\r": put(isAttribute ? "&#xD;" : signs.at(i + 1) == "\n" ? "" : "\n")
            case "\u{0}"..<" ", "\u{FFFE}", "\u{FFFF}": break
            default: put(String(sign))
            }
        }
    }
}
