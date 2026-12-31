import Foundation

/// A key that was found for a disc image.
struct DiscKey {
    /// 32 hex characters.
    let key: String
    /// Where it comes from, for the user.
    let source: String
}

/// One line of the key table.
struct DiscKeyEntry {
    let titleId: String
    let name: String
    let size: Int
    let key: String
}

/// Reads the key of a PS3 disc from a text, from .dkey and .key files and from a key table (dkeydb.html).
enum DiscKeys {
    private static let keyLength = 32
    private static let maxFileSize = 4096
    private static let maxTableSize = 32 << 20

    /// The folder for key files, as ps3netsrv expects it.
    static let keyFolder = "REDKEY"

    static let endings = [".dkey", ".key"]

    /// The key without spaces in capital letters, or nil when the text is no key.
    static func parse(_ text: String) -> String? {
        let key = text.unicodeScalars.filter { !$0.properties.isWhitespace && $0 != "-" }
        guard key.count == keyLength, key.allSatisfy({ $0.isASCII && hexDigit(UInt8($0.value)) != nil }) else { return nil }
        return String(key).uppercased()
    }

    /// Reads a .dkey file (32 hex characters as text) or a .key file (the same key as 16 bytes).
    static func readFile(_ file: StorageFile) throws -> String {
        if file.size > maxFileSize { throw UserException(t("{0} is too large for a key file.", file.name)) }
        let data = try file.readAll()
        if data.count == keyLength / 2 { return data.toHex() }
        // Some editors write a mark in front of the text.
        let text = data.text(data.hasAt(0, [0xEF, 0xBB, 0xBF]) ? 3 : 0)
        guard let line = text.lines().first(where: \.isNotBlank), let key = parse(line) else {
            throw UserException(t("{0} has no disc key. A .dkey file starts with 32 hex characters.", file.name))
        }
        return key
    }

    /// The key in a field of a form.
    static func fromInput(_ input: String) throws -> String {
        let text = input.trim().trimStart("\"").trimEnd("\"")
        if text.isEmpty { throw UserException(t("Enter the disc key. It has 32 hex characters.")) }
        guard let key = parse(text) else { throw UserException(t("This is not a disc key. A key has 32 characters from 0 to 9 and A to F.")) }
        return key
    }

    /// Searches the key of an image: a key file with the same name next to it or in the folder REDKEY, as ps3netsrv expects it, then the key table.
    /// Nil when there is none.
    /// - Parameters:
    ///   - near: The files next to the image.
    ///   - titleId: Title ID from PARAM.SFO.
    ///   - size: Size of the complete image. Tells different releases of a game apart.
    ///   - keyFolder: Another folder with key files.
    ///   - table: The key table.
    static func find(_ iso: StorageFile, _ near: Neighbours, _ titleId: String, _ size: Int, keyFolder: StorageFolder? = nil, table: StorageFile? = nil) throws -> DiscKey? {
        let name = FileNames.stem(SplitFiles.joinedName(iso.name))
        let names = endings.map { name + $0 }
        let places: [(String) throws -> StorageFile?] = [{ try near.find($0) }, { try near.findAt("\(Self.keyFolder)/\($0)") }, { try keyFolder?.find($0) as? StorageFile }]
        for place in places {
            for name in names {
                guard let file = try place(name) else { continue }
                do {
                    return DiscKey(key: try readFile(file), source: file.location)
                } catch is UserException {
                    // Another file may have the key.
                }
            }
        }

        guard !titleId.isEmpty, let table else { return nil }
        let entries = try readTable(table).filter { $0.titleId.equalsIgnoreCase(titleId) }
        let match = entries.first { FileNames.stem($0.name).equalsIgnoreCase(name) } ?? entries.first { $0.size == size } ?? entries.first
        return match.map { DiscKey(key: $0.key, source: Texts.listOf([table.name, $0.name])) }
    }

    /// Lines of the key table with a valid key.
    static func readTable(_ file: StorageFile) throws -> [DiscKeyEntry] {
        tableRows(try file.readAll(maxSize: maxTableSize)).compactMap { cells in
            guard cells.count >= 6, let key = parse(cells.last!) else { return nil }
            let digits = cells[2].replacingOccurrences(of: ",", with: "")
            let size = digits.allSatisfy(\.isAsciiDigit) ? digits.toInt() ?? 0 : 0
            return DiscKeyEntry(titleId: cells[0].replacingOccurrences(of: "-", with: ""), name: cells[1], size: size, key: key)
        }
    }

    // The table is a web page. All its signs that matter here have one byte, so its text is only decoded for the cells.

    private static let commentStart = "<!--".utf8Bytes
    private static let commentEnd = "-->".utf8Bytes
    private static let endMark = "</".utf8Bytes
    private static let emptyElements: Set<String> = ["br", "hr", "img", "input", "wbr", "col", "meta", "link"]

    /// The cells of all rows. In some versions of the table they are nested, so only the own text of each cell counts, and the text of a link in it.
    private static func tableRows(_ html: [UInt8]) -> [[String]] {
        var rows: [[String]] = []
        var cells: [[UInt8]] = []
        var isInRow = false
        // The open elements of the present row. The number is the position of a cell, -1 for other elements.
        var open: [(name: String, cell: Int)] = []
        func endRow() {
            if isInRow { rows.append(cells.map { decode($0.text()).trim() }) }
            isInRow = false
            cells = []
            open = []
        }

        var position = 0
        while position < html.count {
            let start = html[position...].firstIndex(of: UInt8(ascii: "<")) ?? html.count
            if start > position, isInRow, let inside = open.last(where: { $0.name != "a" }), inside.cell >= 0 { cells[inside.cell] += html[position..<start] }
            if start == html.count { break }
            if html.hasAt(start, commentStart) {
                let end = html.indexOf(commentEnd, from: start)
                position = end < 0 ? html.count : end + 3
                continue
            }
            let end = html[start...].firstIndex(of: UInt8(ascii: ">")) ?? html.count
            let isEnd = html.hasAt(start, endMark)
            let name = String(decoding: html[min(start + (isEnd ? 2 : 1), end)..<end].prefix(while: isLetterOrDigit), as: UTF8.self).lowercased()
            position = end + 1
            if name == "tr" {
                endRow()
                isInRow = !isEnd
            } else if name == "table" {
                endRow()
            } else if !isInRow || name.isEmpty || emptyElements.contains(name) {
                continue
            } else if isEnd {
                if let last = open.lastIndex(where: { $0.name == name }) { open.removeSubrange(last...) }
            } else {
                if name == "td" { cells.append([]) }
                open.append((name, name == "td" ? cells.count - 1 : -1))
            }
        }
        endRow()
        return rows
    }

    private static func isLetterOrDigit(_ sign: UInt8) -> Bool { (48...57).contains(sign) || (65...90).contains(sign) || (97...122).contains(sign) }

    /// The names of the letters from 160 to 255 in their order.
    private static let letters = "nbsp iexcl cent pound curren yen brvbar sect uml copy ordf laquo not shy reg macr deg plusmn sup2 sup3 acute micro para middot "
        + "cedil sup1 ordm raquo frac14 frac12 frac34 iquest Agrave Aacute Acirc Atilde Auml Aring AElig Ccedil Egrave Eacute Ecirc Euml Igrave Iacute Icirc Iuml "
        + "ETH Ntilde Ograve Oacute Ocirc Otilde Ouml times Oslash Ugrave Uacute Ucirc Uuml Yacute THORN szlig agrave aacute acirc atilde auml aring aelig ccedil "
        + "egrave eacute ecirc euml igrave iacute icirc iuml eth ntilde ograve oacute ocirc otilde ouml divide oslash ugrave uacute ucirc uuml yacute thorn yuml"

    private static let entities: [String: String] = {
        var names: [String: String] = [
            "amp": "&", "lt": "<", "gt": ">", "quot": "\"", "apos": "'", "ndash": "\u{2013}", "mdash": "\u{2014}", "lsquo": "\u{2018}", "rsquo": "\u{2019}",
            "trade": "\u{2122}",
        ]
        for (i, name) in letters.split(separator: " ").enumerated() { names[String(name)] = String(Unicode.Scalar(UInt8(160 + i))) }
        return names
    }()

    private static let entity = Pattern("&(#[0-9]{1,7}|#[xX][0-9a-fA-F]{1,6}|[a-zA-Z][a-zA-Z0-9]{1,7});")

    private static func decode(_ text: String) -> String {
        if !text.utf8.contains(UInt8(ascii: "&")) { return text }
        return entity.replace(text) { match in
            let name = match[1]
            if !name.hasPrefix("#") { return entities[name] ?? match.value }
            let code = name.hasPrefixIgnoreCase("#x") ? UInt32(name.dropFirst(2), radix: 16) : UInt32(name.dropFirst())
            return code.flatMap { Unicode.Scalar($0) }.map { String($0) } ?? match.value
        }
    }
}
