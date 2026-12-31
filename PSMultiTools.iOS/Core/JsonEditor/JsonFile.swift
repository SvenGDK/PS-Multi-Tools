import Foundation

/// What came out of reading a text: the file, or the first problem.
struct JsonResult {
    let file: JsonFile?
    let problem: JsonProblem?
}

/// A JSON file that is edited in place: unknown keys, the order of the keys, the way numbers are written, indentation and line ends stay.
/// An unchanged file with an even layout is written back byte for byte.
final class JsonFile {
    private static let maxSize = 8 << 20

    /// The content. Changes made there end up in the saved file.
    let root: JsonGroup
    /// True when the text has comments or a comma behind a last value. Both are no valid JSON and are gone after saving.
    let hasExtras: Bool
    private let style: JsonStyle

    private init(root: JsonGroup, style: JsonStyle, hasExtras: Bool) {
        self.root = root
        self.style = style
        self.hasExtras = hasExtras
    }

    func toText() -> String { style.write(root) }

    /// UTF-8 without byte order mark, as the console writes it.
    func toBytes() -> [UInt8] { toText().utf8Bytes }

    func save(_ file: StorageFile) throws { try file.replace(toBytes()) }

    static func load(_ file: StorageFile) throws -> JsonFile { try read(bytesOf(file), file.name) }

    /// The bytes of a file that is small enough for this type.
    static func bytesOf(_ file: StorageFile) throws -> [UInt8] {
        try use(file.open()) {
            if $0.size > maxSize { throw FormatException(t("{0} is too large for this file type.", file.name)) }
            return try $0.readAll()
        }
    }

    /// Reads the bytes of a file. `name` is shown in error messages.
    static func read(_ data: [UInt8], _ name: String) throws -> JsonFile {
        if data.count > maxSize { throw FormatException(t("{0} is too large for this file type.", name)) }
        let result = try tryParse(decode(data, name))
        guard let file = result.file else { throw FormatException(t("{0} cannot be read. {1}", name, result.problem)) }
        return file
    }

    /// Reads a text and stops with a message when it is not a JSON object.
    static func parse(_ text: String) throws -> JsonFile {
        let result = tryParse(text)
        guard let file = result.file else { throw FormatException(t("The text is not valid JSON. {0}", result.problem)) }
        return file
    }

    /// Reads a text. Returns the first problem when it is not a JSON object.
    static func tryParse(_ text: String) -> JsonResult {
        if text.isBlank { return JsonResult(file: nil, problem: JsonProblem(message: t("The file is empty."))) }
        var hasExtras = false
        var parsed = try? JsonTreeReader(text).read()
        if parsed == nil {
            hasExtras = true
            parsed = try? JsonTreeReader(text, tolerance: .all).read()
        }
        guard let parsed else { return JsonResult(file: nil, problem: problemOf(text)) }
        guard let root = parsed.root as? JsonGroup else {
            return JsonResult(file: nil, problem: JsonProblem(message: t("The file has to start with { and end with }."), line: 1, column: 1))
        }
        return JsonResult(file: JsonFile(root: root, style: parsed.style, hasExtras: hasExtras), problem: nil)
    }

    /// The first error that is more than a comment. A comma before a bracket counts, because it often names the right place: the bracket is the mistake then.
    private static func problemOf(_ text: String) -> JsonProblem {
        do {
            _ = try JsonTreeReader(text, tolerance: .comments).read()
        } catch let error as JsonException {
            return error.problem
        } catch {}
        return JsonProblem(message: t(JsonReader.notValid))
    }

    /// The text of a file. Understands UTF-8 and UTF-16 with byte order mark and leaves out zero bytes at the end.
    static func decode(_ data: [UInt8], _ name: String) throws -> String {
        let text: String?
        if data.starts(with: [0xFF, 0xFE]) {
            text = decodeUtf16(data, isBigEndian: false)
        } else if data.starts(with: [0xFE, 0xFF]) {
            text = decodeUtf16(data, isBigEndian: true)
        } else {
            let start = data.starts(with: [0xEF, 0xBB, 0xBF]) ? 3 : 0
            let end = (data.lastIndex { $0 != 0 } ?? -1) + 1
            text = start < end ? String(bytes: data[start..<end], encoding: .utf8) : ""
        }
        guard let text else { throw FormatException(t("{0} is not a text file.", name)) }
        return text
    }

    /// Nil for bytes that are no text.
    private static func decodeUtf16(_ data: [UInt8], isBigEndian: Bool) -> String? {
        if data.count % 2 != 0 { return nil }
        var letters = stride(from: 2, to: data.count, by: 2).map { UInt16(isBigEndian ? data.u16be($0) : data.u16le($0)) }
        while letters.last == 0 { letters.removeLast() }
        return JsonValue.hasHalfCharacter(letters) ? nil : String(decoding: letters, as: UTF16.self)
    }
}
