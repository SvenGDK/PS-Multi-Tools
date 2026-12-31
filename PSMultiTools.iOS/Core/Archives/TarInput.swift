import Foundation

/// Reads a TAR archive from the start to its end. The stream itself has the content of the current entry.
final class TarInput: ByteInput {
    enum Kind {
        case file
        case folder
        case link
        /// A device or something else that has no content.
        case other
    }

    struct Entry {
        let name: String
        let kind: Kind
        /// Time of the last change in milliseconds since 1970.
        let time: Int
    }

    private static let blockSize = 512
    /// Names and lists of attributes are much shorter.
    private static let mostText = 1 << 24

    private let input: ByteInput
    /// Bytes of the current entry that are still in the archive, and zeros behind it that fill the last block.
    private var left = 0
    private var padding = 0
    /// The parts of a file with gaps: how many zeros come first, and how many bytes follow. The current one is the last one.
    private var parts: [(gap: Int, count: Int)]?
    /// Attributes for all entries that follow.
    private var common: [String: String] = [:]

    init(_ input: ByteInput) { self.input = input }

    override func close() { input.close() }

    private static func damage() -> DataFormatException { DataFormatException("The TAR archive is damaged.") }

    /// Reads up to the next entry. Nil at the end.
    func next() throws -> Entry? {
        var attributes: [String: String] = [:]
        var longName: String?
        while true {
            try skipContent()
            guard let head = try readHead() else { return nil }
            setSize(try Self.number(head, 124, 12))
            switch head[156] {
            case UInt8(ascii: "L"): longName = try readText().zeroTerminated(0, Self.mostText)
            case UInt8(ascii: "K"): _ = try readText()
            case UInt8(ascii: "x"), UInt8(ascii: "X"): attributes = try readAttributes(attributes)
            case UInt8(ascii: "g"): common = try readAttributes(common)
            // An empty value takes back the one for all entries.
            default: return try entry(head, longName, common.merging(attributes) { $1 }.filter { !$0.value.isEmpty })
            }
        }
    }

    private func setSize(_ size: Int) {
        left = size
        padding = (Self.blockSize - size % Self.blockSize) % Self.blockSize
    }

    private func skipContent() throws {
        parts = nil
        let rest = left + padding
        if try input.skip(rest) < rest { throw EOFException() }
        setSize(0)
    }

    private func readHead() throws -> [UInt8]? {
        let head = try input.readUpTo(Self.blockSize)
        // Two blocks of zeros stand at the end. Some programs leave them out.
        if head.isEmpty || head.count == Self.blockSize && head.allSatisfy({ $0 == 0 }) { return nil }
        if head.count < Self.blockSize { throw EOFException() }
        // The place of the checksum itself counts as blanks. Very old programs added signed bytes.
        let expected = try Self.number(head, 148, 8)
        var sum = 8 * 32
        var signedSum = sum
        for (i, byte) in head.enumerated() where !(148..<156).contains(i) {
            sum += Int(byte)
            signedSum += Int(Int8(bitPattern: byte))
        }
        if expected != sum && expected != signedSum { throw Self.damage() }
        return head
    }

    /// A number with octal digits, or with the highest bit set as binary number.
    private static func number(_ head: [UInt8], _ offset: Int, _ length: Int) throws -> Int {
        let field = head.part(offset, length)
        if field[0] & 0x80 != 0 {
            // Negative ones are only useful for times before 1970.
            if field[0] & 0x40 != 0 { return 0 }
            var value = Int(field[0] & 0x3F)
            for byte in field.dropFirst() {
                if value >> 54 != 0 { throw damage() }
                value = value << 8 | Int(byte)
            }
            return value
        }
        let text = field.zeroTerminated(0, length).trim()
        if text.isEmpty { return 0 }
        guard let value = Int(text, radix: 8), value >= 0 else { throw damage() }
        return value
    }

    /// The content of an entry that belongs to the next one.
    private func readText() throws -> [UInt8] {
        if left > Self.mostText { throw Self.damage() }
        let text = try input.readExactly(left)
        left = 0
        return text
    }

    /// Lines such as "27 path=folder/long name.bin" with the length of the line in front.
    private func readAttributes(_ known: [String: String]) throws -> [String: String] {
        let data = try readText()
        var attributes = known
        // The old form for files with gaps has a pair of lines for each part.
        var map: [String] = []
        var position = 0
        while position < data.count && data[position] != 0 {
            guard let blank = data[position...].firstIndex(of: 32), let length = Int(data.text(position, blank - position)), length > blank - position + 1,
                  length <= data.count - position, data[position + length - 1] == 10,
                  let mark = data[blank..<position + length].firstIndex(of: UInt8(ascii: "=")) else { throw Self.damage() }
            let name = data.text(blank + 1, mark - blank - 1)
            let value = data.text(mark + 1, position + length - mark - 2)
            if name == "GNU.sparse.offset" || name == "GNU.sparse.numbytes" { map.append(value) } else { attributes[name] = value }
            position += length
        }
        if !map.isEmpty { attributes["GNU.sparse.map"] = map.joined(separator: ",") }
        return attributes
    }

    private func entry(_ head: [UInt8], _ longName: String?, _ attributes: [String: String]) throws -> Entry {
        var name = head.zeroTerminated(0, 100)
        // The newer form has room for the start of long names. In the one of GNU other values stand there.
        if head.hasAt(257, [0x75, 0x73, 0x74, 0x61, 0x72, 0]) {
            let start = head.zeroTerminated(345, 155)
            if !start.isEmpty { name = start + "/" + name }
        }
        name = attributes["GNU.sparse.name"] ?? attributes["path"] ?? longName ?? name
        if let size = attributes["size"] {
            guard let size = Int(size), size >= 0, size < Int.max / 2 else { throw Self.damage() }
            setSize(size)
        }
        let seconds = try Self.number(head, 136, 12)
        var time = seconds < 1 << 40 ? seconds * 1000 : 0
        if let exact = attributes["mtime"].flatMap(Double.init), abs(exact) < 1e12 { time = Int((exact * 1000).rounded(.down)) }

        let type = head[156]
        let kind: Kind
        switch type {
        case UInt8(ascii: "1"), UInt8(ascii: "2"): kind = .link
        case UInt8(ascii: "5"): kind = .folder
        // Devices, and what GNU tar writes for backups in several parts.
        case UInt8(ascii: "3"), UInt8(ascii: "4"), UInt8(ascii: "6"), UInt8(ascii: "D"), UInt8(ascii: "M"), UInt8(ascii: "N"), UInt8(ascii: "V"): kind = .other
        // Before there was a type for folders, their names ended with "/".
        default: kind = name.hasSuffix("/") ? .folder : .file
        }
        if kind == .file { try readGaps(head, attributes) }
        // These have no content. Their size can stand for something else.
        if (UInt8(ascii: "2")...UInt8(ascii: "6")).contains(type) { setSize(0) }
        return Entry(name: name, kind: kind, time: time)
    }

    /// Files with large gaps are stored without them. There are three forms: a list in the head, in the attributes and in front of the content.
    private func readGaps(_ head: [UInt8], _ attributes: [String: String]) throws {
        let numbers: [Int]
        var size = attributes["GNU.sparse.realsize"] ?? attributes["GNU.sparse.size"]
        if head[156] == UInt8(ascii: "S") {
            numbers = try readBlocksOfGaps(head)
            size = String(try Self.number(head, 483, 12))
        } else if let map = attributes["GNU.sparse.map"] {
            numbers = try map.split(separator: ",").map {
                guard let value = Int($0) else { throw Self.damage() }
                return value
            }
        } else if attributes["GNU.sparse.major"] == "1" {
            numbers = try readLinesOfGaps()
        } else {
            return
        }
        guard let size = size.flatMap({ Int($0) }), numbers.count % 2 == 0 else { throw Self.damage() }
        var all: [(gap: Int, count: Int)] = []
        var place = 0
        var stored = 0
        for i in stride(from: 0, to: numbers.count, by: 2) where numbers[i + 1] > 0 {
            let (start, count) = (numbers[i], numbers[i + 1])
            if start < place || start > size || count > size - start || count > left - stored { throw Self.damage() }
            all.append((start - place, count))
            place = start + count
            stored += count
        }
        if stored != left { throw Self.damage() }
        if size > place { all.append((size - place, 0)) }
        parts = all.reversed()
    }

    /// Four parts are in the head, and 21 in each further block.
    private func readBlocksOfGaps(_ head: [UInt8]) throws -> [Int] {
        var numbers = try (0..<8).map { try Self.number(head, 386 + $0 * 12, 12) }
        var hasMore = head[482] != 0
        while hasMore {
            let more = try input.readExactly(Self.blockSize)
            numbers += try (0..<42).map { try Self.number(more, $0 * 12, 12) }
            hasMore = more[504] != 0
            if numbers.count > Self.mostText { throw Self.damage() }
        }
        return numbers
    }

    /// The number of parts and then their places and sizes, one number in each line. The list has blocks of its own.
    private func readLinesOfGaps() throws -> [Int] {
        var stored = 0

        func line() throws -> Int {
            var value = 0
            while true {
                let digit = try input.read()
                stored += 1
                if digit == 10 { return value }
                if !(48...57).contains(digit) || value > Int.max / 100 || stored > left { throw Self.damage() }
                value = value * 10 + digit - 48
            }
        }

        let count = try line()
        // Each number has at least one digit and a line break.
        if count > left / 4 { throw Self.damage() }
        var numbers: [Int] = []
        for _ in 0..<count * 2 { numbers.append(try line()) }
        let rest = (Self.blockSize - stored % Self.blockSize) % Self.blockSize
        if try input.skip(rest) < rest || stored + rest > left { throw Self.damage() }
        left -= stored + rest
        return numbers
    }

    override func read(_ target: UnsafeMutableRawPointer, _ count: Int) throws -> Int {
        if count == 0 { return 0 }
        guard var part = parts?.last else { return parts == nil ? try readContent(target, count) : -1 }
        let read: Int
        if part.gap > 0 {
            read = min(count, part.gap)
            memset(target, 0, read)
            part.gap -= read
        } else {
            read = try readContent(target, min(count, part.count))
            part.count -= read
        }
        parts!.removeLast()
        if part.gap > 0 || part.count > 0 { parts!.append(part) }
        return read
    }

    private func readContent(_ target: UnsafeMutableRawPointer, _ count: Int) throws -> Int {
        if left == 0 { return -1 }
        let read = try input.read(target, min(count, left))
        if read < 0 { throw EOFException() }
        left -= read
        return read
    }
}
