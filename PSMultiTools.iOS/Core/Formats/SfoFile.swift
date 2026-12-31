import Foundation

/// How a value is stored. The numbers are the format codes of the file.
enum SfoType: Int, CaseIterable, Sendable {
    /// Text or data without a zero byte at the end. Save data uses it.
    case textUnterminated = 0x0004

    /// UTF-8 text with a zero byte at the end.
    case text = 0x0204

    /// 32-bit number.
    case number = 0x0404

    var code: Int { rawValue }
}

/// One parameter of a PARAM.SFO. Entries never change, ``SfoFile`` replaces them.
struct SfoEntry: CustomStringConvertible {
    let key: String
    let type: SfoType
    /// The format code of the file, which can be one that nobody knows. It is written back then.
    fileprivate let code: Int
    /// The whole field.
    fileprivate let field: [UInt8]
    /// The used bytes of the field, including the zero byte of a text.
    let length: Int

    /// Size of the field in bytes, including the zero byte of a text.
    var maxLength: Int { field.count }

    var isNumber: Bool { type == .number }

    /// The used bytes as they are in the file, including the zero byte of a text.
    var data: [UInt8] { field.part(0, length) }

    /// True for values that are no text, for example the PARAMS block of save data.
    var isData: Bool { type == .textUnterminated && Self.isBinary(trimmed) }

    /// The value as text. Numbers are decimal.
    var text: String {
        switch type {
        case .number: String(number)
        case .text: field.zeroTerminated(0, length)
        case .textUnterminated: trimmed.text()
        }
    }

    /// The value of a number, 0 for texts.
    var number: Int { isNumber ? field.u32le(0) : 0 }

    var description: String { key + " = " + text }

    private var trimmed: [UInt8] {
        var end = length
        while end > 0 && field[end - 1] == 0 { end -= 1 }
        return field.part(0, end)
    }

    /// Control characters other than tabs and line breaks, or bytes that are no UTF-8, show that a value is no text.
    private static func isBinary(_ data: [UInt8]) -> Bool {
        data.contains { $0 < 32 && $0 != 9 && $0 != 10 && $0 != 13 } || String(bytes: data, encoding: .utf8) == nil
    }
}

/// PARAM.SFO of PS3, PS4, PSP and PS Vita. Unknown parameters, their order and the field sizes stay as they are, so an unchanged file is written back byte
/// for byte.
final class SfoFile {
    private static let magic = 0x4653_5000
    private static let currentVersion = 0x0101
    private static let headerSize = 20
    private static let indexSize = 16
    private static let maxFileSize = 4 << 20

    private let version: Int
    private(set) var entries: [SfoEntry]

    private init(version: Int, entries: [SfoEntry]) {
        self.version = version
        self.entries = entries
    }

    convenience init() { self.init(version: Self.currentVersion, entries: []) }

    /// The console the parameters belong to, or nil when nothing tells it.
    var console: ConsoleId? { SfoKeys.consoleOf(self) }

    func find(_ key: String) -> SfoEntry? { entries.first { $0.key == key } }

    /// The value as text, "" when the key is missing.
    func text(_ key: String) -> String { find(key)?.text ?? "" }

    /// The value of a number, nil when the key is missing or holds a text.
    func number(_ key: String) -> Int? {
        guard let entry = find(key), entry.isNumber else { return nil }
        return entry.number
    }

    /// Sets a text. Existing keys keep their place, type and field size, new keys are sorted in. Fails when the text does not fit into the field.
    /// - Parameter maxLength: Field size in bytes. Without it the present size counts, or the usual size of the key.
    func set(_ key: String, _ text: String, maxLength: Int? = nil, type: SfoType? = nil) throws {
        let kind = type ?? textEntry(key)?.type ?? .text
        precondition(kind != .number, "Numbers are set with the other method.")
        try setData(key, kind == .text ? text.utf8Bytes + [0] : text.utf8Bytes, maxLength: maxLength, type: kind)
    }

    /// Sets a 32-bit number. Negative numbers are stored as their unsigned value.
    func set(_ key: String, _ number: Int) throws {
        if !(Int(Int32.min)...0xFFFF_FFFF).contains(number) { throw UserException(t("{0}: {1} is not a 32-bit number.", key, number)) }
        var field = bytes(4)
        field.putI32le(0, number)
        try put(SfoEntry(key: key, type: .number, code: SfoType.number.code, field: field, length: 4))
    }

    /// Sets the bytes of a value, for data that is no text.
    func setData(_ key: String, _ data: [UInt8], maxLength: Int? = nil, type: SfoType = .textUnterminated) throws {
        let size = maxLength ?? textEntry(key)?.maxLength ?? max(SfoKeys.usualLength(key, console) ?? 0, Self.aligned(data.count))
        if data.count > size {
            let zero = type == .text ? 1 : 0
            let (length, most) = (data.count - zero, size - zero)
            throw UserException(t("{0} is too long: {1} bytes, but the field holds only {2}. Letters outside of A to Z need more than one byte.", key, length, most))
        }
        let old = find(key)
        try put(SfoEntry(key: key, type: type, code: old?.type == type ? old!.code : type.code, field: data + bytes(size - data.count), length: data.count))
    }

    /// Changes the name of a parameter and keeps its value.
    func rename(_ key: String, _ newKey: String) throws {
        guard key != newKey, let index = entries.firstIndex(where: { $0.key == key }) else { return }
        try Self.checkKey(newKey)
        if find(newKey) != nil { throw UserException(t("{0} already exists.", newKey)) }
        let entry = entries.remove(at: index)
        try put(SfoEntry(key: newKey, type: entry.type, code: entry.code, field: entry.field, length: entry.length))
    }

    @discardableResult
    func remove(_ key: String) -> Bool {
        let before = entries.count
        entries.removeAll { $0.key == key }
        return entries.count < before
    }

    func toBytes() -> [UInt8] {
        let names = entries.map { $0.key.utf8Bytes }
        let keyTable = Self.headerSize + entries.count * Self.indexSize
        let valueTable = Self.aligned(names.reduce(keyTable) { $0 + $1.count + 1 })
        var data = bytes(entries.reduce(valueTable) { $0 + Self.aligned($1.maxLength) })
        data.putI32le(0, Self.magic)
        data.putI32le(4, version)
        data.putI32le(8, keyTable)
        data.putI32le(12, valueTable)
        data.putI32le(16, entries.count)
        var key = 0
        var value = 0
        for (i, entry) in entries.enumerated() {
            let index = Self.headerSize + i * Self.indexSize
            data.putU16le(index, key)
            data.putU16le(index + 2, entry.code)
            data.putI32le(index + 4, entry.length)
            data.putI32le(index + 8, entry.maxLength)
            data.putI32le(index + 12, value)
            data.put(keyTable + key, names[i])
            key += names[i].count + 1
            data.put(valueTable + value, entry.field)
            value += Self.aligned(entry.maxLength)
        }
        return data
    }

    /// A copy that can be changed without touching this file.
    func copy() -> SfoFile { SfoFile(version: version, entries: entries) }

    private func textEntry(_ key: String) -> SfoEntry? {
        guard let entry = find(key), !entry.isNumber else { return nil }
        return entry
    }

    private func put(_ entry: SfoEntry) throws {
        try Self.checkKey(entry.key)
        if let index = entries.firstIndex(where: { $0.key == entry.key }) {
            entries[index] = entry
        } else {
            // The consoles expect the keys in alphabetical order.
            entries.insert(entry, at: entries.firstIndex { $0.key > entry.key } ?? entries.count)
        }
    }

    static func load(_ file: StorageFile) throws -> SfoFile {
        if file.size > maxFileSize { throw UserException(t("{0} is too large for a PARAM.SFO file.", file.name)) }
        return try parse(file.readAll())
    }

    static func parse(_ data: [UInt8]) throws -> SfoFile {
        if data.count < headerSize || data.i32le(0) != magic { throw FormatException(t("This is not a PARAM.SFO file.")) }
        let keys = data.u32le(8)
        let values = data.u32le(12)
        let count = data.u32le(16)
        if headerSize + count * indexSize > data.count || keys > data.count || values > data.count { throw damaged() }

        var entries: [SfoEntry] = []
        for i in 0..<count {
            let index = headerSize + i * indexSize
            let key = keys + data.u16le(index)
            let code = data.u16le(index + 2)
            let type = SfoType(rawValue: code) ?? .textUnterminated
            let used = data.u32le(index + 4)
            let size = type == .number ? max(data.u32le(index + 8), 4) : data.u32le(index + 8)
            let offset = values + data.u32le(index + 12)
            if key >= data.count || used > size || size > maxFileSize || offset + used > data.count || (type == .number && offset + 4 > data.count) { throw damaged() }
            var field = bytes(size)
            // The last field of a file can be cut off behind its used bytes.
            if offset < data.count { field.put(0, data, from: offset, count: min(size, data.count - offset)) }
            entries.append(SfoEntry(key: data.zeroTerminated(key, data.count), type: type, code: code, field: field, length: used))
        }
        return SfoFile(version: data.i32le(4), entries: entries)
    }

    /// Like ``parse(_:)``, but nil for data that is no PARAM.SFO.
    static func tryParse(_ data: [UInt8]) -> SfoFile? { try? parse(data) }

    private static func checkKey(_ key: String) throws {
        let isValid = (1...255).contains(key.utf8.count) && key.utf8.allSatisfy { sign in
            switch sign {
            case 65...90, 97...122, 48...57, 95, 45, 46: true
            default: false
            }
        }
        if !isValid { throw UserException(t("\"{0}\" is not a valid parameter name. Use capital letters, digits and _.", key)) }
    }

    private static func aligned(_ size: Int) -> Int { (size + 3) & ~3 }

    private static func damaged() -> FormatException { FormatException(t("The PARAM.SFO file is damaged.")) }
}
