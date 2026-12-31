import Foundation
@testable import Core

/// Writes small resource files as the consoles use them.
struct SampleRco {
    enum Value {
        case number(Int)
        case file([UInt8])
        /// A text, or an id when the name of the value is "id".
        case text(String)
    }

    /// A part of the tree.
    struct Node {
        let name: String
        var values: [(name: String, value: Value)] = []
        var children: [Node] = []
    }

    private static let none = -1
    private static let headerSize = 0x50

    private var areas = [[UInt8]](repeating: [], count: 9)
    private var tree: [UInt8] = []

    static func build(_ root: Node) -> [UInt8] {
        var sample = SampleRco()
        _ = sample.write(root, none, none)
        sample.areas[0] = sample.tree
        var head = "RCOF".utf8Bytes + [0x10, 1, 0, 0]
        var content: [UInt8] = []
        for area in sample.areas {
            head += number(headerSize + content.count) + number(area.count)
            content += area
            content += bytes((16 - content.count % 16) % 16)
        }
        return head + content
    }

    /// A resource file whose table "filetable" has one entry for each list of values.
    static func build(_ entries: [[(name: String, value: Value)]]) -> [UInt8] {
        build(Node(name: "resource", children: [Node(name: "filetable", children: entries.map { Node(name: "file", values: $0) })]))
    }

    private static func number(_ value: Int) -> [UInt8] {
        var data = bytes(4)
        data.putI32le(0, value)
        return data
    }

    /// Adds data to an area and returns its place there. Only texts are not filled up to four bytes.
    private mutating func add(_ area: Int, _ data: [UInt8]) -> Int {
        while area != 3 && areas[area].count % 4 != 0 { areas[area].append(0) }
        let place = areas[area].count
        areas[area] += data
        return place
    }

    private mutating func add(_ text: String) -> Int { add(3, text.utf8Bytes + [0]) }

    private mutating func write(_ node: Node, _ parent: Int, _ previous: Int) -> Int {
        let at = tree.count
        let name = add(node.name)
        for value in [name, node.values.count, parent, previous, Self.none, Self.none, Self.none] { tree += Self.number(value) }
        for (name, value) in node.values {
            let type: Int, first: Int, second: Int
            switch value {
            case let .number(value): (type, first, second) = (1, value, 0)
            case let .file(data): (type, first, second) = (8, add(8, data), data.count)
            case let .text(text) where name == "id": (type, first, second) = (9, add(1, Self.number(at) + text.utf8Bytes + [0]), 0)
            case let .text(text): (type, first, second) = (3, add(text), text.utf16.count)
            }
            let place = add(name)
            for part in [place, type, first, second] { tree += Self.number(part) }
        }
        var last = Self.none
        for child in node.children {
            let next = write(child, at, last)
            tree.putI32le(last == Self.none ? at + 20 : last + 16, next)
            last = next
        }
        tree.putI32le(at + 24, last)
        return at
    }
}
