import Foundation

/// An element while its content is read.
final class XmlElement {
    /// The name with a prefix in front of a colon.
    let name: String
    /// The element around it.
    let parent: XmlElement?
    private let attributes: [String: String]
    /// Set it at the start of an element whose text is needed.
    var keepsText: Bool
    /// The text with the one of all elements inside. Complete at the end of the element.
    fileprivate(set) var text = ""
    fileprivate(set) var hasElements = false
    /// Number of elements from the root to this one.
    let level: Int

    fileprivate init(_ name: String, _ parent: XmlElement?, _ attributes: [String: String]) {
        self.name = name
        self.parent = parent
        self.attributes = attributes
        keepsText = parent?.keepsText ?? false
        level = (parent?.level ?? 0) + 1
    }

    func attribute(_ name: String) -> String { attributes[name] ?? "" }

    /// True when the element is at this place below the root of the document.
    func isAt(_ path: String...) -> Bool {
        var element: XmlElement? = self
        for name in path.reversed() {
            if element?.name != name { return false }
            element = element?.parent
        }
        return element != nil && element?.parent == nil
    }
}

/// Reads XML element by element, because the lists of large packages do not fit into the memory of a phone as a tree. Parts outside of the text are never loaded.
enum XmlText {
    /// No real file has so many elements inside of each other.
    fileprivate static let mostLevels = 200

    /// Fails with the text `problem` for damaged XML.
    /// - Parameters:
    ///   - start: Gets an element with its attributes.
    ///   - end: Gets an element with its text.
    static func read(_ text: String, _ problem: () -> String, start: @escaping (XmlElement) -> Void = { _ in }, end: @escaping (XmlElement) -> Void = { _ in }) throws {
        if text.range(of: "<!DOCTYPE", options: .literal) != nil { throw FormatException(problem()) }
        let handler = XmlHandler(start, end)
        let parser = XMLParser(data: Data(withoutDeclaration(text).utf8))
        parser.shouldResolveExternalEntities = false
        parser.delegate = handler
        if autoreleasepool(invoking: { parser.parse() }) && !handler.isTooDeep { return }
        // The parser does not report a text that ends inside of its first element. The mistake is in the last line then.
        let content = text.trimEnd()
        let line = handler.line > 0 || content.isEmpty ? handler.line : content.utf8.lazy.filter { $0 == 10 }.count + 1
        throw FormatException(Texts.sentences(problem(), handler.isTooDeep || line == 0 ? nil : t("Check line {0}.", line)), cause: parser.parserError)
    }

    /// The parser would believe the name of the encoding in the first line, but the text is not in that encoding any more. The line breaks stay, because the
    /// messages have line numbers.
    private static func withoutDeclaration(_ text: String) -> String {
        guard text.hasPrefix("<?xml "), let end = text.range(of: "?>", options: .literal) else { return text }
        return String(repeating: "\n", count: text[..<end.lowerBound].utf8.lazy.filter { $0 == 10 }.count) + text[end.upperBound...]
    }
}

private final class XmlHandler: NSObject, XMLParserDelegate {
    private let start: (XmlElement) -> Void
    private let end: (XmlElement) -> Void
    private var current: XmlElement?
    private(set) var isTooDeep = false
    /// The line of the first mistake.
    private(set) var line = 0

    init(_ start: @escaping (XmlElement) -> Void, _ end: @escaping (XmlElement) -> Void) {
        self.start = start
        self.end = end
    }

    func parser(_ parser: XMLParser, didStartElement name: String, namespaceURI: String?, qualifiedName: String?, attributes: [String: String]) {
        current?.hasElements = true
        let element = XmlElement(name, current, attributes)
        if element.level > XmlText.mostLevels {
            isTooDeep = true
            return parser.abortParsing()
        }
        current = element
        start(element)
    }

    func parser(_ parser: XMLParser, foundCharacters text: String) { add(text) }

    func parser(_ parser: XMLParser, foundCDATA block: Data) { add(String(decoding: block, as: UTF8.self)) }

    private func add(_ text: String) {
        if let current, current.keepsText { current.text += text }
    }

    func parser(_ parser: XMLParser, didEndElement name: String, namespaceURI: String?, qualifiedName: String?) {
        guard let element = current else { return }
        end(element)
        current = element.parent
        add(element.text)
    }

    func parser(_ parser: XMLParser, parseErrorOccurred error: Error) {
        if line == 0 { line = parser.lineNumber }
    }
}
