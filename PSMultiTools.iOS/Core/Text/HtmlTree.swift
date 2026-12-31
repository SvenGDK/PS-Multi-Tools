import Foundation

/// An element of a web page. It keeps the page as long as somebody uses it.
struct HtmlNode: Equatable, CustomStringConvertible {
    private let page: HtmlTree
    private let index: Int

    fileprivate init(_ page: HtmlTree, _ index: Int) {
        self.page = page
        self.index = index
    }

    private var item: HtmlTree.Item { page.items[index] }

    var name: String { item.name }

    /// The place of the content in the source, in units of UTF-16.
    var contentStart: Int { item.contentStart }

    var contentEnd: Int { item.contentEnd }

    var parent: HtmlNode? { item.parent.map { HtmlNode(page, $0) } }

    /// The value of an attribute, "" when it is missing.
    func attribute(_ name: String) -> String { item.attributes[name] ?? "" }

    /// All elements below this one, in the order of the page.
    var descendants: [HtmlNode] { (index + 1..<item.last + 1).map { HtmlNode(page, $0) } }

    /// The elements directly below this one.
    var children: [HtmlNode] { (index + 1..<item.last + 1).filter { page.items[$0].parent == index }.map { HtmlNode(page, $0) } }

    /// The source between the tags.
    var html: String { String(decoding: page.source[contentStart..<contentEnd], as: UTF16.self) }

    /// The text without tags, comments, scripts and styles.
    var text: String { ConsoleText.decodeHtml(HtmlTree.withoutTags(page.source, contentStart, contentEnd)) }

    var description: String { "<\(name)>" }

    static func == (a: HtmlNode, b: HtmlNode) -> Bool { a.page === b.page && a.index == b.index }
}

/// Reads the elements of a web page. Browsers forgive nearly every mistake, so this class does it as well: end tags may be missing or stand at the wrong place,
/// and nothing in a page is an error.
final class HtmlTree {
    fileprivate struct Item {
        let name: String
        let attributes: [String: String]
        /// The place of the element around this one in the list.
        let parent: Int?
        let contentStart: Int
        var contentEnd: Int
        /// The place of the last element inside of this one.
        var last: Int
    }

    fileprivate struct Tag {
        let name: String
        let start: Int
        let nameEnd: Int
        let end: Int
        let isEnd: Bool
        let isClosed: Bool
    }

    /// Which open elements a new one ends, and how far that goes.
    private struct ImpliedEnd {
        let names: Set<String>
        let borders: Set<String>
    }

    private static let deepest = 500

    private static let emptyElements: Set<String> = ["area", "base", "br", "col", "embed", "hr", "img", "input", "link", "meta", "param", "source", "track", "wbr"]

    /// Elements whose content is no HTML.
    private static let rawElements: Set<String> = ["script", "style"]

    private static let tableBorder: Set<String> = ["table"]
    private static let tableParts: Set<String> = ["table", "thead", "tbody", "tfoot", "tr", "td", "th"]

    /// The end tag of an element outside of a cell does not end the cell.
    private static let cellBorders: Set<String> = ["table", "td", "th"]

    private static let impliedEnds: [String: ImpliedEnd] = {
        let cell = ImpliedEnd(names: ["td", "th"], borders: ["table", "tr"])
        let section = ImpliedEnd(names: ["thead", "tbody", "tfoot", "tr"], borders: tableBorder)
        let term = ImpliedEnd(names: ["dt", "dd"], borders: cellBorders.union(["dl"]))
        return [
            "td": cell, "th": cell, "tr": ImpliedEnd(names: ["tr"], borders: tableBorder), "thead": section, "tbody": section, "tfoot": section,
            "li": ImpliedEnd(names: ["li"], borders: cellBorders.union(["ul", "ol"])), "dt": term, "dd": term,
            "option": ImpliedEnd(names: ["option"], borders: cellBorders.union(["select"])), "p": ImpliedEnd(names: ["p"], borders: cellBorders.union(["div", "li", "dd"])),
        ]
    }()

    /// The page in units of UTF-16.
    let source: [UInt16]
    fileprivate private(set) var items: [Item] = []

    init(_ source: String) {
        self.source = Array(source.utf16)
        read()
    }

    /// All elements in the order of the page.
    var nodes: [HtmlNode] { items.indices.map { HtmlNode(self, $0) } }

    /// The first element with an attribute value, nil when there is none.
    func find(_ attribute: String, _ value: String) -> HtmlNode? { items.firstIndex { ($0.attributes[attribute] ?? "") == value }.map { HtmlNode(self, $0) } }

    private func read() {
        /// The places of the open elements in the list, the outermost one first.
        var open: [Int] = []

        /// Closes elements until only `count` are open.
        func closeTo(_ count: Int, _ end: Int) {
            while open.count > count {
                let index = open.removeLast()
                items[index].contentEnd = end
                items[index].last = items.count - 1
            }
        }

        /// Place of the innermost open element with one of the names, -1 when one of the borders stands before it.
        func placeOf(_ names: Set<String>, _ borders: Set<String>) -> Int {
            for i in open.indices.reversed() {
                let name = items[open[i]].name
                if names.contains(name) { return i }
                if borders.contains(name) { return -1 }
            }
            return -1
        }

        var at = 0
        var ignored: [UInt16]?
        while let tag = Self.nextTag(source, at, source.count, &ignored) {
            at = tag.end
            if tag.isEnd {
                let place = placeOf([tag.name], Self.tableParts.contains(tag.name) ? Self.tableBorder : Self.cellBorders)
                if place >= 0 { closeTo(place, tag.start) }
                continue
            }
            if let implied = Self.impliedEnds[tag.name] {
                // The outermost one counts: a new row ends the cell and the row before it.
                while case let place = placeOf(implied.names, implied.borders), place >= 0 { closeTo(place, tag.start) }
            }
            let index = items.count
            items.append(Item(name: tag.name, attributes: Self.attributesOf(source, tag), parent: open.last, contentStart: tag.end, contentEnd: tag.end, last: index))
            if Self.emptyElements.contains(tag.name) || tag.isClosed { continue }
            if Self.rawElements.contains(tag.name) {
                at = Self.endOfRaw(source, tag.end, source.count, tag.name)
                items[index].contentEnd = at
                continue
            }
            // Pages with such a depth are broken. What comes next is a neighbour then.
            if open.count < Self.deepest { open.append(index) }
        }
        closeTo(0, source.count)
    }

    /// The text of a part of a page without its tags, comments, scripts and styles. Names of characters stay.
    static func withoutTags(_ source: [UInt16], _ start: Int, _ end: Int) -> String {
        var text: [UInt16]? = []
        var at = start
        while let tag = nextTag(source, at, end, &text) {
            let isRaw = !tag.isEnd && !tag.isClosed && rawElements.contains(tag.name)
            at = isRaw ? endOfRaw(source, tag.end, end, tag.name) : tag.end
        }
        return String(decoding: text!, as: UTF16.self)
    }

    /// The next tag of a page. The text before it goes to `text`. Comments are left out.
    private static func nextTag(_ source: [UInt16], _ start: Int, _ end: Int, _ text: inout [UInt16]?) -> Tag? {
        var done = start
        var at = start
        while at < end {
            guard let open = indexOf(source, 60, at, end), open + 1 < end else { break }
            let next = source[open + 1]
            let isEnd = next == 47
            let nameStart = isEnd ? open + 2 : open + 1
            if nameStart < end && isLetter(source[nameStart]) {
                text? += source[done..<open]
                var nameEnd = nameStart + 1
                while nameEnd < end && !isBlank(source[nameEnd]) && source[nameEnd] != 62 && source[nameEnd] != 47 { nameEnd += 1 }
                let close = endOfTag(source, nameEnd, end)
                return Tag(
                    name: String(decoding: source[nameStart..<nameEnd], as: UTF16.self).lowercased(), start: open, nameEnd: nameEnd, end: min(close + 1, end), isEnd: isEnd,
                    isClosed: close > nameEnd && source[close - 1] == 47
                )
            }
            if next == 33 || next == 63 || isEnd {
                text? += source[done..<open]
                let isComment = source[open...].starts(with: "<!--".utf16)
                done = isComment ? endOfComment(source, open + 4, end) : indexOf(source, 62, open + 2, end).map { $0 + 1 } ?? end
                at = done
                continue
            }
            // A single "<" is a normal character.
            at = open + 1
        }
        if done < end { text? += source[done..<end] }
        return nil
    }

    private static func indexOf(_ source: [UInt16], _ sign: UInt16, _ start: Int, _ end: Int) -> Int? {
        var i = start
        while i < end {
            if source[i] == sign { return i }
            i += 1
        }
        return nil
    }

    private static func endOfComment(_ source: [UInt16], _ start: Int, _ end: Int) -> Int {
        var i = start
        while i + 2 < end {
            if source[i] == 45 && source[i + 1] == 45 && source[i + 2] == 62 { return i + 3 }
            i += 1
        }
        return end
    }

    /// Place of the ">" of a tag. A ">" inside of quotes does not count.
    private static func endOfTag(_ source: [UInt16], _ start: Int, _ end: Int) -> Int {
        var at = start
        var isValue = false
        while at < end {
            let sign = source[at]
            if sign == 62 { return at }
            // Without the second quote the tag ends at the next ">".
            if isValue && (sign == 34 || sign == 39), let close = indexOf(source, sign, at + 1, end) { at = close }
            if !isBlank(sign) { isValue = sign == 61 }
            at += 1
        }
        return end
    }

    private static func endOfRaw(_ source: [UInt16], _ start: Int, _ end: Int, _ name: String) -> Int {
        let tag = Array("</\(name)".utf16)
        var i = start
        while i + tag.count <= end {
            if source[i] == 60 && zip(source[i..<i + tag.count], tag).allSatisfy({ $0 == $1 || ((65...90).contains($0) && $0 + 32 == $1) }) { return i }
            i += 1
        }
        return end
    }

    private static func attributesOf(_ source: [UInt16], _ tag: Tag) -> [String: String] {
        func text(_ start: Int, _ end: Int) -> String { String(decoding: source[start..<end], as: UTF16.self) }
        var at = tag.nameEnd
        let end = tag.end - 1
        var attributes: [String: String] = [:]
        while at < end {
            while at < end && (isBlank(source[at]) || source[at] == 47) { at += 1 }
            let nameStart = at
            while at < end && !isBlank(source[at]) && source[at] != 61 && source[at] != 47 { at += 1 }
            if at == nameStart {
                at += 1
                continue
            }
            let name = text(nameStart, at).lowercased()
            while at < end && isBlank(source[at]) { at += 1 }
            var value = ""
            if at < end && source[at] == 61 {
                at += 1
                while at < end && isBlank(source[at]) { at += 1 }
                if at < end && (source[at] == 34 || source[at] == 39) {
                    let close = indexOf(source, source[at], at + 1, end) ?? end
                    value = text(at + 1, close)
                    at = close + 1
                } else {
                    let valueStart = at
                    while at < end && !isBlank(source[at]) { at += 1 }
                    value = text(valueStart, at)
                }
            }
            // The first one counts, as in browsers.
            if attributes[name] == nil { attributes[name] = ConsoleText.decodeHtml(value) }
        }
        return attributes
    }

    private static func isLetter(_ sign: UInt16) -> Bool { (97...122).contains(sign) || (65...90).contains(sign) }

    private static func isBlank(_ sign: UInt16) -> Bool { sign == 32 || (9...13).contains(sign) }
}
