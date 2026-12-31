import Foundation

/// Finds out if an ICC profile belongs to an HDR picture whose numbers follow the PQ curve (SMPTE ST 2084).
enum JpegXrProfile {
    private static let headerSize = 128
    private static let entrySize = 12
    private static let maxTags = 200
    private static let maxText = 4096
    private static let tableOffset = 12

    private static let nameTag = 0x6465_7363
    private static let codesTag = 0x6369_6370
    private static let redCurveTag = 0x7254_5243
    private static let grayCurveTag = 0x6B54_5243
    private static let curveKind = 0x6375_7276

    /// Place of the number for the curve in the tag cicp, and the number that stands for PQ.
    private static let curveOfCodes = 9
    private static let pqCode = 16

    static func isPq(_ profile: [UInt8]) -> Bool {
        if profile.count < headerSize + 4 { return false }
        var isNamed = false
        var hasCurve = false
        for i in 0..<min(profile.u32be(headerSize), maxTags) {
            let entry = headerSize + 4 + i * entrySize
            if entry + entrySize > profile.count { break }
            let start = profile.u32be(entry + 4)
            let length = profile.u32be(entry + 8)
            if start + length > profile.count { continue }
            switch profile.u32be(entry) {
            // Numbers for the kind of the colors, for the curve and for the matrix. They are more exact than everything else.
            case codesTag: if length > curveOfCodes { return profile.u8(start + curveOfCodes) == pqCode }
            case nameTag: isNamed = hasPqName(profile, start, start + min(length, maxText))
            case redCurveTag, grayCurveTag: hasCurve = hasCurve || isPqCurve(profile, start, length)
            default: break
            }
        }
        return isNamed || hasCurve
    }

    /// The PS5 names its profile "ScreenCapturePQ". The text has one or two bytes for each letter.
    private static func hasPqName(_ profile: [UInt8], _ start: Int, _ end: Int) -> Bool {
        profile.indexOf("PQ".latin1, from: start, to: end) >= 0 || profile.indexOf("P\0Q".latin1, from: start, to: end) >= 0
    }

    /// The PQ curve is much darker in the middle than all other ones.
    private static func isPqCurve(_ profile: [UInt8], _ start: Int, _ length: Int) -> Bool {
        if length < tableOffset || profile.u32be(start) != curveKind { return false }
        let count = profile.u32be(start + 8)
        if count < 16 || tableOffset + count * 2 > length { return false }
        let table = start + tableOffset
        let middle = Double(profile.u16be(table + count / 2 * 2)) / 65535
        let upper = Double(profile.u16be(table + count * 3 / 4 * 2)) / 65535
        return middle < 0.05 && upper < 0.45
    }
}
