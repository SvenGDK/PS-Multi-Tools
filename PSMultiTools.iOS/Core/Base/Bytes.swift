import Foundation

/// Numbers in a list of bytes. "le" = the lowest byte comes first, "be" = the highest byte comes first.
extension Array where Element == UInt8 {
    @inline(__always) func u8(_ offset: Int) -> Int { Int(self[offset]) }

    @inline(__always) func u16le(_ offset: Int) -> Int { Int(self[offset]) | Int(self[offset + 1]) << 8 }

    @inline(__always) func u16be(_ offset: Int) -> Int { Int(self[offset]) << 8 | Int(self[offset + 1]) }

    @inline(__always) func u32le(_ offset: Int) -> Int { u16le(offset) | u16le(offset + 2) << 16 }

    @inline(__always) func u32be(_ offset: Int) -> Int { u16be(offset) << 16 | u16be(offset + 2) }

    /// With a sign.
    @inline(__always) func i32le(_ offset: Int) -> Int { Int(Int32(truncatingIfNeeded: u32le(offset))) }

    /// With a sign.
    @inline(__always) func i32be(_ offset: Int) -> Int { Int(Int32(truncatingIfNeeded: u32be(offset))) }

    @inline(__always) func i64le(_ offset: Int) -> Int { u32le(offset) | u32le(offset + 4) << 32 }

    @inline(__always) func i64be(_ offset: Int) -> Int { u32be(offset) << 32 | u32be(offset + 4) }

    mutating func putU16le(_ offset: Int, _ value: Int) {
        self[offset] = UInt8(truncatingIfNeeded: value)
        self[offset + 1] = UInt8(truncatingIfNeeded: value >> 8)
    }

    mutating func putU16be(_ offset: Int, _ value: Int) {
        self[offset] = UInt8(truncatingIfNeeded: value >> 8)
        self[offset + 1] = UInt8(truncatingIfNeeded: value)
    }

    mutating func putI32le(_ offset: Int, _ value: Int) {
        putU16le(offset, value)
        putU16le(offset + 2, value >> 16)
    }

    mutating func putI32be(_ offset: Int, _ value: Int) {
        putU16be(offset, value >> 16)
        putU16be(offset + 2, value)
    }

    mutating func putI64le(_ offset: Int, _ value: Int) {
        putI32le(offset, value)
        putI32le(offset + 4, value >> 32)
    }

    mutating func putI64be(_ offset: Int, _ value: Int) {
        putI32be(offset, value >> 32)
        putI32be(offset + 4, value)
    }

    /// Copies a part of another list to a position. Both parts have to exist.
    mutating func put(_ offset: Int, _ source: [UInt8], from: Int = 0, count: Int? = nil) {
        let count = count ?? source.count - from
        if count == 0 { return }
        precondition(from >= 0 && count > 0 && from + count <= source.count && offset >= 0 && offset + count <= self.count)
        source.withUnsafeBytes { input in
            withUnsafeMutableBytes { output in
                output.baseAddress!.advanced(by: offset).copyMemory(from: input.baseAddress!.advanced(by: from), byteCount: count)
            }
        }
    }

    /// A copy of a part.
    func part(_ offset: Int, _ count: Int) -> [UInt8] { Array(self[offset..<offset + count]) }

    /// Text up to the first zero byte.
    func zeroTerminated(_ offset: Int, _ maxLength: Int, encoding: String.Encoding = .utf8) -> String {
        if offset >= count { return "" }
        let limit = Swift.min(count, offset + maxLength)
        var end = offset
        while end < limit && self[end] != 0 { end += 1 }
        return text(offset, end - offset, encoding: encoding)
    }

    /// The text of a part. Wrong bytes become the replacement character.
    func text(_ offset: Int = 0, _ length: Int? = nil, encoding: String.Encoding = .utf8) -> String {
        let part = self[offset..<offset + (length ?? count - offset)]
        if encoding == .utf8 { return String(decoding: part, as: UTF8.self) }
        if encoding == .isoLatin1 { return String(String.UnicodeScalarView(part.map { Unicode.Scalar($0) })) }
        if encoding == .ascii { return String(String.UnicodeScalarView(part.map { $0 < 128 ? Unicode.Scalar($0) : "\u{FFFD}" })) }
        return String(bytes: part, encoding: encoding) ?? ""
    }

    /// True when the bytes stand at the position.
    func hasAt(_ offset: Int, _ expected: [UInt8]) -> Bool {
        if offset < 0 || offset + expected.count > count { return false }
        for i in 0..<expected.count where self[offset + i] != expected[i] { return false }
        return true
    }

    func hasAt(_ offset: Int, _ expected: String) -> Bool { hasAt(offset, expected.latin1) }

    /// First position of the bytes, -1 when they do not occur.
    func indexOf(_ expected: [UInt8], from: Int = 0, to: Int? = nil) -> Int {
        if expected.isEmpty { return from }
        let last = (to ?? count) - expected.count
        var i = from
        while i <= last {
            if self[i] == expected[0] && hasAt(i, expected) { return i }
            i += 1
        }
        return -1
    }

    func toHex(_ offset: Int = 0, _ length: Int? = nil) -> String {
        let digits = Array<UInt8>("0123456789ABCDEF".utf8)
        var text = [UInt8]()
        text.reserveCapacity((length ?? count - offset) * 2)
        for byte in self[offset..<offset + (length ?? count - offset)] {
            text.append(digits[Int(byte >> 4)])
            text.append(digits[Int(byte & 15)])
        }
        return String(decoding: text, as: UTF8.self)
    }
}

/// A list of zeros.
@inline(__always) func bytes(_ count: Int) -> [UInt8] { [UInt8](repeating: 0, count: count) }

/// Bytes of a hex text. Null when it has other signs or an odd length.
func parseHex(_ text: String) -> [UInt8]? {
    let signs = Array(text.utf8)
    if signs.count % 2 != 0 { return nil }
    var result = [UInt8]()
    result.reserveCapacity(signs.count / 2)
    for i in stride(from: 0, to: signs.count, by: 2) {
        guard let high = hexDigit(signs[i]), let low = hexDigit(signs[i + 1]) else { return nil }
        result.append(UInt8(high * 16 + low))
    }
    return result
}

/// The value of a hex digit, nil for another sign.
func hexDigit(_ sign: UInt8) -> Int? {
    switch sign {
    case 48...57: return Int(sign) - 48
    case 65...70: return Int(sign) - 55
    case 97...102: return Int(sign) - 87
    default: return nil
    }
}

/// 0x0102 becomes "0x00000102".
func hex32(_ value: Int) -> String { "0x" + hex(value & 0xFFFF_FFFF, digits: 8) }

/// A number with capital hex digits and zeros in front. Negative numbers count as unsigned ones with 64 bits.
func hex(_ value: Int, digits: Int = 1) -> String {
    String(UInt(bitPattern: value), radix: 16, uppercase: true).padStart(digits, "0")
}
