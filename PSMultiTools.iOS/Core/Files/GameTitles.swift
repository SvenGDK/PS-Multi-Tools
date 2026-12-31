import Foundation

/// Titles of PS1 or PS2 games by their ID, from a text with lines such as "SLUS-00594;Title". The discs themselves have no title.
final class GameTitles: @unchecked Sendable {
    private static let maxSize = 32 << 20
    private static let disc = Pattern("[\(blanks)]*\\[Disc[\(blanks)]*([0-9]+)[\(blanks)]*of[\(blanks)]*([0-9]+)\\]", ignoreCase: true)
    private static let note = Pattern("[\(blanks)]*\\[[^\\]]*\\]")
    private static let severalBlanks = Pattern("[\(blanks)]{2,}")
    private static let lists = Atomic((ps1: GameTitles(text: ""), ps2: GameTitles(text: "")))

    private let titles: [String: String]

    convenience init(text: String) { self.init(Array(text.utf8)) }

    /// Reads a list in UTF-8. It has many thousands of lines, so only the IDs and titles become texts.
    private init(_ data: [UInt8]) {
        var titles: [String: String] = [:]
        titles.reserveCapacity(data.count / 36)
        data.withUnsafeBufferPointer { signs in
            var start = 0
            while start < signs.count {
                var end = start
                var cut = -1
                while end < signs.count, signs[end] != 10, signs[end] != 13 {
                    if cut < 0 && signs[end] == 59 { cut = end }
                    end += 1
                }
                if cut > start {
                    let key = Self.keyOf(signs[start..<cut])
                    let title = Self.titleOf(signs[(cut + 1)..<end])
                    // The first line of an ID counts. A line without an ID would give its title to all discs that have none.
                    if !key.isEmpty && !title.isEmpty && titles[key] == nil { titles[key] = title }
                }
                start = end + 1
            }
        }
        self.titles = titles
    }

    var size: Int { titles.count }

    /// The title as it stands in the list, for example "Game [Disc1of2]".
    func find(_ id: String) -> String? { titles[Self.keyOf(id.utf8)] }

    /// The list for PS1 games. Empty until the app has loaded one.
    static var ps1: GameTitles {
        get { lists.value.ps1 }
        set { lists.run { $0.ps1 = newValue } }
    }

    /// The list for PS2 games.
    static var ps2: GameTitles {
        get { lists.value.ps2 }
        set { lists.run { $0.ps2 = newValue } }
    }

    /// The title of a disc from the list of its console, nil when it is not there.
    static func find(_ console: ConsoleId, _ id: String) -> String? { (console == .ps2 ? ps2 : ps1).find(id) }

    /// Reads a list. One of the known lists is UTF-8, the other uses the old Windows code page.
    static func read(_ file: StorageFile) throws -> GameTitles {
        if file.size > maxSize { throw UserException(t("{0} is too large for this file type.", file.name)) }
        return GameTitles(toUtf8(try file.readAll()))
    }

    /// The lists write IDs in three ways: SLUS-01234, SLUS01234 and SLUS_012.34.
    private static func keyOf<S: Sequence>(_ id: S) -> String where S.Element == UInt8 {
        var signs: [UInt8] = []
        signs.reserveCapacity(16)
        for sign in id {
            switch sign {
            case 48...57, 65...90: signs.append(sign)
            case 97...122: signs.append(sign - 32)
            default: break
            }
        }
        return String(decoding: signs, as: UTF8.self)
    }

    private static func titleOf(_ signs: Slice<UnsafeBufferPointer<UInt8>>) -> String {
        var start = signs.startIndex
        var end = signs.endIndex
        while start < end, signs[start] == 32 || signs[start] == 9 { start += 1 }
        while start < end, signs[end - 1] == 32 || signs[end - 1] == 9 { end -= 1 }
        if start == end { return "" }
        let title = String(decoding: signs[start..<end], as: UTF8.self)
        // All other blanks are no ASCII or have a small code.
        return isPlain(signs[start]) && isPlain(signs[end - 1]) ? title : title.trim()
    }

    private static func isPlain(_ sign: UInt8) -> Bool { sign > 32 && sign < 128 }

    /// "Name [Disc1of2] [The Best]" becomes "Name (Disc 1 of 2)".
    static func tidy(_ title: String) -> String {
        let numbered = disc.replace(BackupInfo.marks.replace(title, with: "")) { " (Disc " + $0[1] + " of " + $0[2] + ")" }
        return severalBlanks.replace(note.replace(numbered, with: ""), with: " ").trim()
    }

    /// The text of old files: UTF-8 when the bytes fit, else Windows-1252.
    static func decode(_ data: [UInt8]) -> String { String(decoding: toUtf8(data), as: UTF8.self) }

    private static func toUtf8(_ data: [UInt8]) -> [UInt8] {
        if String(bytes: data, encoding: .utf8) != nil { return data.starts(with: [0xEF, 0xBB, 0xBF]) ? Array(data.dropFirst(3)) : data }
        var text: [UInt8] = []
        text.reserveCapacity(data.count + data.count / 16)
        for byte in data {
            switch byte {
            case 0..<0x80: text.append(byte)
            case 0x80..<0xA0: text.append(contentsOf: windowsSigns[Int(byte) - 0x80].utf8)
            default:
                text.append(0xC0 | byte >> 6)
                text.append(0x80 | byte & 0x3F)
            }
        }
        return text
    }

    /// The characters 0x80 to 0x9F of Windows-1252. The other ones are the same as in Unicode.
    private static let windowsSigns: [String] = [
        "\u{20AC}", "\u{81}", "\u{201A}", "\u{192}", "\u{201E}", "\u{2026}", "\u{2020}", "\u{2021}",
        "\u{2C6}", "\u{2030}", "\u{160}", "\u{2039}", "\u{152}", "\u{8D}", "\u{17D}", "\u{8F}",
        "\u{90}", "\u{2018}", "\u{2019}", "\u{201C}", "\u{201D}", "\u{2022}", "\u{2013}", "\u{2014}",
        "\u{2DC}", "\u{2122}", "\u{161}", "\u{203A}", "\u{153}", "\u{9D}", "\u{17E}", "\u{178}",
    ]
}
