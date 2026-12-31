import Foundation

/// Reads a ZIP archive with the list at its end.
final class ZipArchive {
    struct Entry {
        let name: String
        let method: Int
        let crc: Int
        let packedSize: Int
        let size: Int
        /// Time of the last change in milliseconds since 1970.
        let time: Int
        let isEncrypted: Bool
        let isLink: Bool
        /// Place in the archive.
        fileprivate let offset: Int

        var isFolder: Bool { name.hasSuffix("/") || name.hasSuffix("\\") && size == 0 }
    }

    private static let endSize = 22
    private let source: RandomSource

    /// In the order of their place in the archive.
    let entries: [Entry]

    init(_ source: RandomSource) throws {
        self.source = source
        entries = try Self.readList(source).sortedBy(\.offset)
    }

    private static func damage() -> DataFormatException { DataFormatException("The ZIP archive is damaged.") }

    /// The end of the archive tells where the list is. A comment of up to 64 KB can follow.
    private static func readList(_ source: RandomSource) throws -> [Entry] {
        let tailSize = min(source.size, endSize + 0xFFFF)
        let tail = try source.readAt(source.size - tailSize, tailSize)
        // The comment can have the same signs, and some programs fill up their files.
        let places = stride(from: tailSize - endSize, through: 0, by: -1).filter { tail.u32be($0) == 0x504B_0506 }
        guard let place = places.first(where: { $0 + endSize + tail.u16le($0 + 20) == tailSize }) ?? places.first else { throw damage() }
        var end = source.size - tailSize + place
        var count = tail.u16le(place + 10)
        var size = tail.u32le(place + 12)
        var offset = tail.u32le(place + 16)
        if end >= 20, case let locator = try source.readAt(end - 20, 20), locator.u32be(0) == 0x504B_0607 {
            // Large archives have a second end with longer numbers in front of this one.
            let places = [locator.i64le(8), end - 20 - 56]
            guard let large = try places.first(where: { try hasSigns(source, $0, 0x504B_0606) }) else { throw damage() }
            let more = try source.readAt(large, 56)
            end = large
            count = more.i64le(32)
            size = more.i64le(40)
            offset = more.i64le(48)
        }
        if count == 0 { return [] }
        if size < 0 || offset < 0 || size > end { throw damage() }
        // Programs that extract themselves have the archive behind them. Then all places in it are too small.
        guard let start = try [offset, end - size].first(where: { try hasSigns(source, $0, listSigns) }), start >= offset else { throw damage() }

        let input = BufferedInput(SourceInput(source, position: start, end: end))
        var entries: [Entry] = []
        while case let signs = try input.readUpTo(4), signs.count == 4, signs.u32be(0) == listSigns { entries.append(try readEntry(input, start - offset)) }
        // Some programs only write the lowest bits of a large number.
        if entries.count & 0xFFFF != count & 0xFFFF { throw damage() }
        return entries
    }

    private static let listSigns = 0x504B_0102

    private static func hasSigns(_ source: RandomSource, _ place: Int, _ signs: Int) throws -> Bool {
        let data = try source.readUpTo(place, 4)
        return data.count == 4 && data.u32be(0) == signs
    }

    /// Reads an entry of the list without its first four bytes.
    private static func readEntry(_ input: ByteInput, _ shift: Int) throws -> Entry {
        let head = try bytes(4) + input.readExactly(42)
        let nameData = try input.readExactly(head.u16le(28))
        let extra = extraFields(try input.readExactly(head.u16le(30)))
        let commentSize = head.u16le(32)
        if try input.skip(commentSize) < commentSize { throw EOFException() }

        var numbers = [head.u32le(24), head.u32le(20), head.u32le(42)]
        if let large = extra[1] {
            // Only numbers that are too large for the head are here.
            var place = 0
            for i in 0..<3 where numbers[i] == 0xFFFF_FFFF && place + 8 <= large.count {
                numbers[i] = large.i64le(place)
                place += 8
            }
        }
        if numbers.contains(where: { $0 < 0 || $0 > Int.max / 4 }) { throw damage() }

        let isUnicode = head.u16le(8) & 0x800 != 0
        var name = isUnicode ? nameData.text() : String(bytes: nameData, encoding: .utf8) ?? CodePage437.text(nameData)
        if !isUnicode, let own = extra[0x7075], own.count > 5, own[0] == 1, own.u32le(1) == crc32(nameData) { name = own.text(5) }
        // Programs of Windows sometimes write the wrong slash.
        if head[5] == 0 && !name.contains("/") { name = name.replacingOccurrences(of: "\\", with: "/") }
        let isUnix = head[5] == 3
        return Entry(
            name: name, method: head.u16le(10), crc: head.u32le(16), packedSize: numbers[1], size: numbers[0], time: timeOf(head, extra),
            isEncrypted: head.u16le(8) & 1 != 0, isLink: isUnix && head.u32le(38) >> 28 == 0xA, offset: shift + numbers[2])
    }

    private static func extraFields(_ data: [UInt8]) -> [Int: [UInt8]] {
        var fields: [Int: [UInt8]] = [:]
        var place = 0
        while place + 4 <= data.count {
            let size = min(data.u16le(place + 2), data.count - place - 4)
            fields[data.u16le(place)] = data.part(place + 4, size)
            place += 4 + size
        }
        return fields
    }

    /// The best time that the entry has: the one of Unix, the one of Windows or the one of DOS, which has no time zone.
    private static func timeOf(_ head: [UInt8], _ extra: [Int: [UInt8]]) -> Int {
        if let unix = extra[0x5455], unix.count >= 5, unix[0] & 1 != 0 { return unix.i32le(1) * 1000 }
        // The Finder of macOS still writes the old form.
        if let unix = extra[0x5855], unix.count >= 8 { return unix.i32le(4) * 1000 }
        if let windows = extra[0x0A] {
            var place = 4
            while place + 4 <= windows.count {
                if windows.u16le(place) == 1 && windows.u16le(place + 2) >= 8 && place + 12 <= windows.count { return WindowsTime.milliseconds(windows.i64le(place + 4)) }
                place += 4 + windows.u16le(place + 2)
            }
        }
        let time = head.u16le(12)
        let date = head.u16le(14)
        let parts = DateComponents(year: 1980 + date >> 9, month: date >> 5 & 15, day: date & 31, hour: time >> 11, minute: time >> 5 & 63, second: (time & 31) * 2)
        return Calendar(identifier: .gregorian).date(from: parts).map { Int($0.timeIntervalSince1970) * 1000 } ?? 0
    }

    /// The unpacked content of an entry. Its end is an error when the checksum is wrong.
    func open(_ entry: Entry) throws -> ByteInput {
        let head = try source.readAt(entry.offset, 30)
        if head.u32be(0) != 0x504B_0304 { throw Self.damage() }
        let start = entry.offset + 30 + head.u16le(26) + head.u16le(28)
        if start > source.size || entry.packedSize > source.size - start { throw EOFException() }
        let packed = SourceInput(source, position: start, end: start + entry.packedSize)
        let content: ByteInput
        switch entry.method {
        case 0: content = packed
        case 8: content = InflaterInput(packed, inflater: Inflater(raw: true))
        case 9: content = try Deflate64Input(packed)
        case 12: content = try Bzip2Input(packed)
        case 14:
            // Version of the program, size of the settings and the settings.
            let size = try packed.readExactly(4).u16le(2)
            content = try LzmaInput(packed, packed.readExactly(size), entry.size)
        case 95: content = try XzInput(packed)
        default: throw DataFormatException("Compression method \(entry.method) is unknown.")
        }
        return CheckedInput(SizedInput(content, entry.size), entry.crc)
    }
}

/// Times of Windows count steps of 100 nanoseconds since 1601.
enum WindowsTime {
    static func milliseconds(_ time: Int) -> Int { time / 10_000 - 11_644_473_600_000 }
}

/// The signs of DOS. Old ZIP archives have their names in this form.
enum CodePage437 {
    private static let upperHalf = Array("""
        ÇüéâäàåçêëèïîìÄÅÉæÆôöòûùÿÖÜ¢£¥₧ƒáíóúñÑªº¿⌐¬½¼¡«»░▒▓│┤╡╢╖╕╣║╗╝╜╛┐└┴┬├─┼╞╟╚╔╩╦╠═╬╧╨╤╥╙╘╒╓╫╪┘┌█▄▌▐▀αßΓπΣσµτΦΘΩδ∞φε∩≡±≥≤⌠⌡÷≈°∙·√ⁿ²■\u{A0}
        """.unicodeScalars)

    static func text(_ data: [UInt8]) -> String { String(String.UnicodeScalarView(data.map { $0 < 128 ? Unicode.Scalar($0) : upperHalf[Int($0) - 128] })) }
}
