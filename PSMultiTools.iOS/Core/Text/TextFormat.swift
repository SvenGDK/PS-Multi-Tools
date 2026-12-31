import Foundation

/// Encoding and line ends of a text file, so an editor can write it back in the same form.
struct TextFormat: Equatable {
    private let encoding: String.Encoding
    private let mark: [UInt8]
    private let hasReturns: Bool

    var name: String {
        switch encoding {
        case .isoLatin1: "ISO 8859-1"
        case .utf16LittleEndian: "UTF-16LE"
        case .utf16BigEndian: "UTF-16BE"
        default: "UTF-8"
        }
    }

    /// The first character that this form of text does not have, nil when there is none.
    func missingIn(_ text: String) -> String? { encoding == .isoLatin1 ? text.unicodeScalars.first { $0.value > 255 }.map { String($0) } : nil }

    func toUtf8() -> TextFormat { TextFormat(encoding: .utf8, mark: [], hasReturns: hasReturns) }

    func write(_ text: String) -> [UInt8] { mark + (hasReturns ? text.replacingOccurrences(of: "\n", with: "\r\n") : text).bytes(encoding) }

    /// The text of a file and its form, nil when the file is no text.
    static func read(_ data: [UInt8]) -> (text: String, format: TextFormat)? {
        let encoding: String.Encoding
        var mark = 0
        if data.starts(with: [0xEF, 0xBB, 0xBF]) {
            encoding = .utf8
            mark = 3
        } else if data.starts(with: [0xFF, 0xFE]) {
            encoding = .utf16LittleEndian
            mark = 2
        } else if data.starts(with: [0xFE, 0xFF]) {
            encoding = .utf16BigEndian
            mark = 2
        } else if data.contains(0) {
            return nil
        } else {
            encoding = String(bytes: data, encoding: .utf8) != nil ? .utf8 : .isoLatin1
        }
        let text = data.text(mark, encoding: encoding)
        let units = Array(text.utf16)
        // Files with both kinds of line ends keep them, because all characters stay in the text then.
        var pairs = 0
        var others = 0
        for (i, unit) in units.enumerated() {
            if unit == 10 { if i > 0 && units[i - 1] == 13 { pairs += 1 } else { others += 1 } }
            if unit == 13 && (i + 1 == units.count || units[i + 1] != 10) { others += 1 }
        }
        let hasReturns = pairs > 0 && others == 0
        return (hasReturns ? text.replacingOccurrences(of: "\r\n", with: "\n") : text, TextFormat(encoding: encoding, mark: Array(data.prefix(mark)), hasReturns: hasReturns))
    }
}
