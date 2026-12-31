import Foundation

/// Positions on a CD as minutes, seconds and frames. One second has 75 frames (sectors).
enum Msf {
    static let perSecond = 75
    static let perMinute = 60 * perSecond

    /// The two seconds before the first track. Sector 0 of an image is at 00:02:00 on the disc.
    static let leadIn = 2 * perSecond

    /// "MM:SS:FF" of a sector number.
    static func format(_ sector: Int) -> String { two(sector / perMinute) + ":" + two(sector / perSecond % 60) + ":" + two(sector % perSecond) }

    /// Sector number of "MM:SS:FF", or nil when the text has another form.
    static func parse(_ text: String) -> Int? {
        let parts = text.components(separatedBy: ":").map { digits($0) ?? Int.max }
        if parts.count != 3 || parts.contains(where: { $0 > 9999 }) { return nil }
        return parts[0] * perMinute + parts[1] * perSecond + parts[2]
    }

    /// Two decimal digits in one byte, 59 becomes 0x59.
    static func toBcd(_ number: Int) -> UInt8 { UInt8(truncatingIfNeeded: number / 10 % 10 * 16 + number % 10) }

    static func fromBcd(_ number: Int) -> Int { (number >> 4) * 10 + (number & 15) }

    /// Writes minute, second and frame as three BCD bytes.
    static func writeBcd(_ target: inout [UInt8], _ offset: Int, _ sector: Int) {
        target[offset] = toBcd(sector / perMinute)
        target[offset + 1] = toBcd(sector / perSecond % 60)
        target[offset + 2] = toBcd(sector % perSecond)
    }

    /// Reads three BCD bytes. Nil when they are no digits.
    static func readBcd(_ source: [UInt8], _ offset: Int) -> Int? {
        for i in offset..<offset + 3 where source[i] & 15 > 9 || source[i] >> 4 > 9 { return nil }
        return fromBcd(source.u8(offset)) * perMinute + fromBcd(source.u8(offset + 1)) * perSecond + fromBcd(source.u8(offset + 2))
    }

    /// A number that has only the digits 0 to 9. Nil for signs, spaces, letters and numbers over 32 bits.
    static func digits(_ text: String) -> Int? {
        guard !text.isEmpty, text.utf8.allSatisfy({ (48...57).contains($0) }), let number = Int(text), number <= Int(Int32.max) else { return nil }
        return number
    }
}

/// A number with at least two digits.
func two(_ number: Int) -> String { String(number).padStart(2, "0") }
