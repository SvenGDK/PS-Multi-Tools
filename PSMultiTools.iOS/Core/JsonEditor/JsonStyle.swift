import Foundation

/// How a JSON text is laid out. It is learned from the file, so a saved file differs only in the changed values.
final class JsonStyle {
    /// How one group or list was written.
    private final class Layout {
        /// Keeps the node, so nothing new can get its identity.
        let node: JsonNode
        var isBroken = false
        var isPadded = false
        var hasItems = false

        init(_ node: JsonNode) { self.node = node }
    }

    private var known: [ObjectIdentifier: Layout] = [:]
    private var before = ""
    private var after = ""
    private var indent: String?
    private var newLine: String?
    private var colon: String?
    private var comma: String?

    /// Looks at the gaps between the tokens while a text is read.
    final class Learner {
        private let signs: [UInt16]
        private let style = JsonStyle()
        private var open: [Layout] = []
        private var end = 0
        private var isAfterName = false
        private var isFirst = false

        init(_ signs: [UInt16]) { self.signs = signs }

        func read(_ reader: JsonReader) {
            let gap = signs[end..<reader.start]
            let closes = reader.token == .groupEnd || reader.token == .listEnd
            if let layout = open.last { learn(gap, layout, closes) } else { style.before = Self.text(gap) }
            if closes { open.removeLast() }
            isFirst = false
            isAfterName = reader.token == .name
            end = reader.end
        }

        private func learn(_ gap: ArraySlice<UInt16>, _ layout: Layout, _ closes: Bool) {
            // Comments are not valid JSON, so they must not get into the style.
            let hasComment = gap.contains(47)
            if let line = gap.lastIndex(of: 10) {
                if style.newLine == nil { style.newLine = line > gap.startIndex && gap[line - 1] == 13 ? "\r\n" : "\n" }
                if !isAfterName { layout.isBroken = true }
                if open.count == 1 && !closes && !isAfterName && style.indent == nil { style.indent = Self.text(gap[(line + 1)...].prefix { $0 == 32 || $0 == 9 }) }
            } else if isAfterName {
                if style.colon == nil && !hasComment { style.colon = Self.text(gap) }
            } else if isFirst {
                layout.isPadded = !gap.isEmpty
            } else if !closes && !hasComment && style.comma == nil {
                style.comma = Self.text(gap)
            }
            if !closes && !isAfterName { layout.hasItems = true }
        }

        /// Tells the node of the token that was read last, when it is a group or list.
        func open(_ node: JsonNode) {
            let layout = Layout(node)
            style.known[ObjectIdentifier(node)] = layout
            open.append(layout)
            isFirst = true
        }

        func finish() -> JsonStyle {
            style.after = Self.text(signs[end...])
            if style.before.utf8.contains(47) { style.before = "" }
            if style.after.utf8.contains(47) { style.after = style.newLine ?? "" }
            return style
        }

        private static func text(_ signs: ArraySlice<UInt16>) -> String { String(decoding: signs, as: UTF16.self) }
    }

    func write(_ root: JsonGroup) -> String {
        var text = before
        write(&text, root, 0, isBroken: true)
        return text + after
    }

    private func write(_ text: inout String, _ node: JsonNode, _ depth: Int, isBroken: Bool) {
        switch node {
        case let node as JsonValue: text += node.json
        case let node as JsonGroup:
            let entries = node.entries
            writeItems(&text, node, "{", "}", entries.count, depth, isBroken) { text, i, isBroken in
                JsonValue.quote(&text, entries[i].name)
                text += colon ?? ": "
                write(&text, entries[i].value, depth + 1, isBroken: isBroken)
            }
        case let node as JsonList:
            writeItems(&text, node, "[", "]", node.items.count, depth, isBroken) { text, i, isBroken in write(&text, node.items[i], depth + 1, isBroken: isBroken) }
        default: break
        }
    }

    private func writeItems(_ text: inout String, _ node: JsonNode, _ start: String, _ end: String, _ count: Int, _ depth: Int, _ parentIsBroken: Bool,
                            _ writeItem: (inout String, Int, Bool) -> Void) {
        let layout = known[ObjectIdentifier(node)]
        // An empty group has no layout that would fit for new values.
        let isBroken = layout?.hasItems == true ? layout!.isBroken : parentIsBroken
        let isPadded = layout?.isPadded == true
        text += start
        if count == 0 {
            if let layout, !layout.hasItems { if layout.isBroken { startLine(&text, depth) } else if isPadded { text += " " } }
            text += end
            return
        }
        for i in 0..<count {
            if i > 0 { text += isBroken ? "," : comma ?? ", " }
            if isBroken { startLine(&text, depth + 1) } else if i == 0 && isPadded { text += " " }
            writeItem(&text, i, isBroken)
        }
        if isBroken { startLine(&text, depth) } else if isPadded { text += " " }
        text += end
    }

    private func startLine(_ text: inout String, _ depth: Int) {
        text += newLine ?? "\n"
        for _ in 0..<depth { text += indent ?? "  " }
    }
}
