import Foundation

/// An element of a web page with its content.
final class HtmlElement {
    private enum Part {
        case element(HtmlElement)
        case text(String)
    }

    let name: String
    private let attributes: [String: String]
    /// Elements and texts in the order of the page.
    private var content: [Part] = []

    init(name: String, attributes: [String: String]) {
        self.name = name
        self.attributes = attributes
    }

    var elements: [HtmlElement] { content.compactMap { if case let .element(element) = $0 { element } else { nil } } }

    /// The complete text, also the one of the elements inside.
    var text: String {
        var text = ""
        collect(&text, without: nil)
        return text
    }

    /// The complete text without the one of an element directly inside.
    func textWithout(_ child: HtmlElement) -> String {
        var text = ""
        collect(&text, without: child)
        return text
    }

    /// Only the text that is not inside of another element.
    var ownText: String { content.map { if case let .text(text) = $0 { text } else { "" } }.joined() }

    /// Value of an attribute, "" when it is missing.
    func attribute(_ name: String) -> String { attributes[name] ?? "" }

    /// All elements inside with this name, in the order of the page.
    func all(_ name: String) -> [HtmlElement] { elements.flatMap { ($0.name == name ? [$0] : []) + $0.all(name) } }

    func add(_ element: HtmlElement) { content.append(.element(element)) }

    func add(_ text: String) { content.append(.text(text)) }

    private func collect(_ target: inout String, without child: HtmlElement?) {
        for part in content {
            switch part {
            case let .element(element): if element !== child { element.collect(&target, without: nil) }
            case let .text(text): target += text
            }
        }
    }
}

/// Reads web pages as far as it is needed to find single values. It never fails, because few pages are free of errors.
enum HtmlPage {
    /// Elements deeper than this are read as if they were next to each other.
    private static let deepest = 200
    private static let withoutContent: Set<String> = ["area", "base", "br", "col", "embed", "hr", "img", "input", "link", "meta", "source", "track", "wbr"]
    private static let programs: Set<String> = ["script", "style"]
    private static let lists: Set<String> = ["ul", "ol", "menu"]

    /// Returns an element that contains the whole page.
    static func parse(_ html: String) -> HtmlElement {
        let signs = Array(html.utf16)
        let root = HtmlElement(name: "", attributes: [:])
        var open = [root]
        var i = 0
        while i < signs.count {
            guard let start = signs[i...].firstIndex(of: 60) else {
                open.last!.add(ConsoleText.decodeHtml(text(signs, i, signs.count)))
                break
            }
            if start > i { open.last!.add(ConsoleText.decodeHtml(text(signs, i, start))) }
            let next = start + 1 < signs.count ? signs[start + 1] : 0
            if signs[start...].starts(with: "<!--".utf16) {
                i = after(signs, "-->", start + 4)
            } else if next == 33 || next == 63 {
                i = after(signs, ">", start)
            } else if next == 47 {
                i = after(signs, ">", start)
                close(&open, text(signs, min(start + 2, i), i).trimEnd(">").trim().lowercased())
            } else if isLetter(next) {
                i = readElement(signs, start, &open)
            } else {
                open.last!.add("<")
                i = start + 1
            }
        }
        return root
    }

    private static func text(_ signs: [UInt16], _ start: Int, _ end: Int) -> String { String(decoding: signs[start..<end], as: UTF16.self) }

    /// Reads a start tag and returns the position behind it.
    private static func readElement(_ html: [UInt16], _ start: Int, _ open: inout [HtmlElement]) -> Int {
        var i = start + 1
        while i < html.count && !isBlank(html[i]) && html[i] != 62 && html[i] != 47 { i += 1 }
        let name = text(html, start + 1, i).lowercased()
        var attributes: [String: String] = [:]
        var isClosed = false
        while i < html.count && html[i] != 62 {
            if isBlank(html[i]) || html[i] == 47 {
                isClosed = html[i] == 47
                i += 1
                continue
            }
            isClosed = false
            let from = i
            repeat { i += 1 } while i < html.count && !isBlank(html[i]) && html[i] != 61 && html[i] != 62 && html[i] != 47
            let key = text(html, from, i).lowercased()
            while i < html.count && isBlank(html[i]) { i += 1 }
            if i >= html.count || html[i] != 61 {
                if attributes[key] == nil { attributes[key] = "" }
                continue
            }
            i += 1
            while i < html.count && isBlank(html[i]) { i += 1 }
            let value: String
            if i < html.count && (html[i] == 34 || html[i] == 39) {
                let end = html[(i + 1)...].firstIndex(of: html[i]) ?? html.count
                value = text(html, i + 1, end)
                i = min(end + 1, html.count)
            } else {
                let first = i
                while i < html.count && !isBlank(html[i]) && html[i] != 62 { i += 1 }
                value = text(html, first, i)
            }
            if attributes[key] == nil { attributes[key] = ConsoleText.decodeHtml(value) }
        }
        i = min(i + 1, html.count)

        // An entry of a list ends where the next one starts, also without an end tag.
        if name == "li", let place = open.lastIndex(where: { $0.name == "li" || lists.contains($0.name) }), open[place].name == "li" { open.removeSubrange(place...) }
        let element = HtmlElement(name: name, attributes: attributes)
        open.last!.add(element)
        if programs.contains(name) {
            let end = endOfProgram(html, name, i)
            return end < 0 ? html.count : after(html, ">", end)
        }
        if !isClosed && !withoutContent.contains(name) && open.count < deepest { open.append(element) }
        return i
    }

    /// Ends an element and everything inside of it. An end tag without a start has no meaning.
    private static func close(_ open: inout [HtmlElement], _ name: String) {
        if let index = open.lastIndex(where: { $0.name == name }), index > 0 { open.removeSubrange(index...) }
    }

    /// The position of the end tag, -1 when it is missing.
    private static func endOfProgram(_ html: [UInt16], _ name: String, _ start: Int) -> Int {
        let tag = Array("</\(name)".utf16)
        var i = start
        while i + tag.count <= html.count {
            if html[i] == 60 && zip(html[i..<i + tag.count], tag).allSatisfy({ $0 == $1 || ((65...90).contains($0) && $0 + 32 == $1) }) { return i }
            i += 1
        }
        return -1
    }

    private static func after(_ html: [UInt16], _ text: String, _ start: Int) -> Int {
        let wanted = Array(text.utf16)
        var i = start
        while i + wanted.count <= html.count {
            if html[i] == wanted[0] && html[i..<i + wanted.count].elementsEqual(wanted) { return i + wanted.count }
            i += 1
        }
        return html.count
    }

    private static func isLetter(_ sign: UInt16) -> Bool { (97...122).contains(sign) || (65...90).contains(sign) }

    private static func isBlank(_ sign: UInt16) -> Bool {
        if sign < 160 { return sign == 32 || (9...13).contains(sign) || (28...31).contains(sign) }
        return Unicode.Scalar(sign)?.properties.isWhitespace == true
    }
}
