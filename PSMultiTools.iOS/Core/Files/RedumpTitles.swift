import Foundation

/// Names of PS3 discs in the form of the Redump database, "Title (Region) (En,Fr,De)", from the table ``fileName``.
final class RedumpTitles: @unchecked Sendable {
    private struct Row {
        let title: String
        let size: Int
        let details: String
    }

    /// Usual name of the table.
    static let fileName = "dkeydb.html"
    private static let maxSize = 64 << 20
    private static let chosen = Atomic<RedumpTitles?>(nil)

    private var rows: [String: [Row]] = [:]

    convenience init(table: String) { self.init(Array(table.utf8)) }

    /// Reads a table in UTF-8. It has some megabytes, so only the cells become texts.
    private init(_ data: [UInt8]) {
        data.withUnsafeBufferPointer { signs in
            var reader = TableReader(signs)
            while let cells = reader.next() {
                let id = reader.text(cells.id)
                var title = ConsoleText.decodeHtml(reader.text(cells.title)).trim()
                if title.hasSuffixIgnoreCase(".iso") { title = String(title.dropLast(4)) }
                if id.isEmpty || title.isEmpty { continue }
                let size = Int(String(decoding: signs[cells.size].filter { $0 != 44 }, as: UTF8.self)) ?? 0
                rows[id, default: []].append(Row(title: title, size: size, details: reader.text(cells.details)))
            }
        }
    }

    /// Number of discs in the table.
    var size: Int { rows.count }

    /// Name of a disc, or nil when the table does not know it.
    /// - Parameters:
    ///   - id: For example BLES01017.
    ///   - size: Size of the image, 0 when unknown. It tells several versions of one disc apart.
    ///   - version: Version of the disc, for example 01.00.
    func find(_ id: String, size: Int = 0, version: String = "") -> String? {
        guard let discs = rows[id.replacingOccurrences(of: "-", with: "").uppercased()] else { return nil }
        let number = version.trimStart("0")
        let wanted = (number.hasPrefix(".") ? "v0" : "v") + number
        let disc = discs.first { size > 0 && $0.size == size } ?? discs.first { !version.isEmpty && $0.details.contains(wanted) }
        return (disc ?? discs[0]).title
    }

    /// The table that the user has given to the app, nil without one.
    static var current: RedumpTitles? {
        get { chosen.value }
        set { chosen.value = newValue }
    }

    /// Reads the table. A file without any disc in it is refused.
    static func read(_ file: StorageFile) throws -> RedumpTitles {
        if file.size > maxSize { throw UserException(t("{0} is too large for this file type.", file.name)) }
        let titles = RedumpTitles(try file.readAll())
        if titles.size == 0 { throw UserException(t("{0} is not a table with Redump names.", file.name)) }
        return titles
    }
}

/// Finds the rows of the table. The cells are nested in this file because their end tags stand at the end of the row:
/// `<a href="1" title="BLES-01017 v1.00"> BLES01017 </a> <td> Title (Europe).iso <td> 6,933,643,264`
private struct TableReader {
    struct Cells {
        let details: Range<Int>
        let id: Range<Int>
        let title: Range<Int>
        let size: Range<Int>
    }

    private static let link = Array("<a href=\"".utf8)
    private static let details = Array(" title=\"".utf8)
    private static let linkEnd = Array("</a>".utf8)
    private static let cell = Array("<td>".utf8)
    private static let cellEnd = Array("</td>".utf8)

    private let signs: UnsafeBufferPointer<UInt8>
    private var at = 0

    init(_ signs: UnsafeBufferPointer<UInt8>) { self.signs = signs }

    func text(_ place: Range<Int>) -> String { String(decoding: signs[place], as: UTF8.self) }

    /// The cells of the next row, nil at the end.
    mutating func next() -> Cells? {
        while at < signs.count {
            if signs[at] != 60 || !take(Self.link) {
                at += 1
                continue
            }
            let next = at
            if let cells = readCells() { return cells }
            // Another link can begin before the place where this one was wrong.
            at = next
        }
        return nil
    }

    private mutating func readCells() -> Cells? {
        _ = skip { $0 != 34 }
        if !take([34]) { return nil }
        var details = at..<at
        if take(Self.details) {
            details = skip { $0 != 34 }
            if !take([34]) { return nil }
        }
        if !take([62]) { return nil }
        skipBlanks()
        let id = skip { (48...57).contains($0) || (65...90).contains($0) || (97...122).contains($0) }
        skipBlanks()
        if !take(Self.linkEnd) || !takeCell() { return nil }
        let title = skip { $0 != 60 }
        if !takeCell() { return nil }
        return Cells(details: details, id: id, title: title, size: skip { (48...57).contains($0) || $0 == 44 })
    }

    /// The beginning of the next cell with the blanks around it.
    private mutating func takeCell() -> Bool {
        skipBlanks()
        if take(Self.cellEnd) { skipBlanks() }
        if !take(Self.cell) { return false }
        skipBlanks()
        return true
    }

    private mutating func take(_ expected: [UInt8]) -> Bool {
        if at + expected.count > signs.count { return false }
        for (i, sign) in expected.enumerated() where signs[at + i] != sign { return false }
        at += expected.count
        return true
    }

    private mutating func skip(_ isPart: (UInt8) -> Bool) -> Range<Int> {
        let start = at
        while at < signs.count, isPart(signs[at]) { at += 1 }
        return start..<at
    }

    private mutating func skipBlanks() {
        while at < signs.count {
            switch signs[at] {
            case 9...13, 32: at += 1
            case 0..<128: return
            default:
                // Other blanks, such as the no-break space, need two or three bytes.
                let length = signs[at] < 0xE0 ? 2 : 3
                if at + length > signs.count || !text(at..<at + length).isBlank { return }
                at += length
            }
        }
    }
}
