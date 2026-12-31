import Foundation

/// Every kind of space and line break. The separators 1C to 1F are none, they belong to the text.
func isSpace(_ sign: Unicode.Scalar) -> Bool { sign.value < 128 ? sign == " " || (9...13).contains(sign.value) : sign.properties.isWhitespace }

func isSpace(_ sign: Character) -> Bool { sign.unicodeScalars.allSatisfy { isSpace($0) } }

extension String {
    /// Without spaces and line breaks at both ends.
    func trimSpaces() -> String { trim(isSpace) }

    /// Without the signs at both ends for which the block returns true.
    func trim(_ isTrimmed: (Unicode.Scalar) -> Bool) -> String {
        let signs = unicodeScalars
        guard let first = signs.firstIndex(where: { !isTrimmed($0) }), let last = signs.lastIndex(where: { !isTrimmed($0) }) else { return "" }
        return String(signs[first...last])
    }
}

/// The text of UTF-8 data, nil when the bytes are something else.
func decodeUtf8(_ data: [UInt8], start: Int = 0) -> String? {
    let text = String(decoding: data[start...], as: UTF8.self)
    // Wrong bytes were replaced, so the text has other bytes then.
    return text.utf8.elementsEqual(data[start...]) ? text : nil
}

/// The encodings of text files from old Windows programs.
struct LegacyText: Hashable {
    /// Letters of Persian and Urdu in the code page 1256 that the system does not know.
    private static let arabicLetters: [UInt8: String] = [
        0x8A: "\u{679}", 0x8F: "\u{688}", 0x98: "\u{6A9}", 0x9A: "\u{691}", 0x9F: "\u{6BA}", 0xAA: "\u{6BE}", 0xC0: "\u{6C1}", 0xFF: "\u{6D2}",
    ]

    private let encoding: String.Encoding
    /// Letters that are missing in the system.
    private let missing: [UInt8: String]

    /// The encoding of a Windows code page, nil when the system does not know it.
    static func windows(_ page: Int) -> LegacyText? {
        let encoding = CFStringConvertWindowsCodepageToEncoding(UInt32(page))
        if encoding == kCFStringEncodingInvalidId || !CFStringIsEncodingAvailable(encoding) { return nil }
        return LegacyText(encoding: String.Encoding(rawValue: CFStringConvertEncodingToNSStringEncoding(encoding)), missing: page == 1256 ? arabicLetters : [:])
    }

    /// The code page that Windows uses for the language of the user.
    static func ofSystem(locale: Locale = Locale(identifier: Locale.preferredLanguages.first ?? "en")) -> LegacyText? {
        let language = locale.language
        switch language.languageCode?.identifier ?? "" {
        case "ja": return windows(932)
        case "zh":
            let isTraditional = language.script?.identifier == "Hant" || (language.script == nil && ["TW", "HK", "MO"].contains(language.region?.identifier ?? ""))
            return windows(isTraditional ? 950 : 936)
        case "ko": return windows(949)
        case "th": return windows(874)
        case "pl", "cs", "sk", "hu", "sl", "hr", "ro", "sq", "bs": return windows(1250)
        case "ru", "uk", "be", "bg", "mk", "sr", "kk", "ky", "tt", "mn": return windows(1251)
        case "el": return windows(1253)
        case "tr", "az": return windows(1254)
        case "he", "iw": return windows(1255)
        case "ar", "fa", "ur": return windows(1256)
        case "et", "lv", "lt": return windows(1257)
        case "vi": return windows(1258)
        default: return windows(1252)
        }
    }

    /// The text of data with two bytes for each letter. Wrong letters become the replacement character.
    static func utf16(_ data: [UInt8], _ offset: Int, _ count: Int, isBigEndian: Bool) -> String {
        var units = stride(from: offset, to: offset + count - 1, by: 2).map { UInt16(isBigEndian ? data.u16be($0) : data.u16le($0)) }
        if count % 2 != 0 { units.append(0xFFFD) }
        return String(decoding: units, as: UTF16.self)
    }

    /// The text of the data. Bytes that have no meaning become the replacement character.
    func decode(_ data: [UInt8], start: Int = 0) -> String {
        if let text = String(bytes: data[start...], encoding: encoding) { return text }
        // One letter has one or two bytes.
        let single = (0...255).map { String(bytes: [UInt8($0)], encoding: encoding) ?? missing[UInt8($0)] }
        var pairs: [Int: String] = [:]
        var text = ""
        var i = start
        while i < data.count {
            if let letter = single[data.u8(i)] {
                text += letter
                i += 1
                continue
            }
            let pair = i + 1 < data.count ? data.u16be(i) : 0
            let letter = pairs[pair] ?? String(bytes: data[i..<min(i + 2, data.count)], encoding: encoding) ?? ""
            pairs[pair] = letter
            text += letter.isEmpty ? "\u{FFFD}" : letter
            i += letter.isEmpty ? 1 : 2
        }
        return text
    }
}
