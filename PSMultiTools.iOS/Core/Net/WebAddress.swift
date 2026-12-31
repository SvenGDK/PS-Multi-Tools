import Foundation

/// Web addresses as lists, servers and people write them.
enum WebAddress {
    private static let digits = Array("0123456789ABCDEF".utf8)
    private static let allowed: [Bool] = (0..<256).map { (code: Int) -> Bool in
        let sign = UInt8(code)
        return isLetterOrDigit(sign) || "-._~:/?@!$&'()*+,;=".utf8.contains(sign)
    }

    private static func isLetterOrDigit(_ sign: UInt8) -> Bool { (97...122).contains(sign) || (65...90).contains(sign) || (48...57).contains(sign) }

    /// True when a percent sign with two digits stands at the position.
    private static func isCode(_ text: [UInt8], _ index: Int) -> Bool {
        text[index] == 37 && index + 2 < text.count && hexDigit(text[index + 1]) != nil && hexDigit(text[index + 2]) != nil
    }

    /// Encodes the characters that a request must not have, for example blanks and square brackets. What is encoded already stays as it is.
    static func encode(_ address: String) -> String {
        let text = Array(address.utf8)
        var result: [UInt8] = []
        result.reserveCapacity(text.count + 16)
        for (i, sign) in text.enumerated() {
            if allowed[Int(sign)] || isCode(text, i) { result.append(sign) } else { result += [37, digits[Int(sign >> 4)], digits[Int(sign & 15)]] }
        }
        return String(decoding: result, as: UTF8.self)
    }

    /// The parts of an address: "https", "user@", "example.invalid", ":8080" and everything behind it.
    private struct Parts {
        let scheme: String
        let user: String
        let host: String
        let port: String
        let rest: String
    }

    private static func partsOf(_ text: String) -> Parts? {
        let address = Array(text.trim().utf8)
        let start = address.indexOf([58, 47, 47])
        if start < 0 { return nil }
        let scheme = address.text(0, start).lowercased()
        if scheme != "http" && scheme != "https" { return nil }
        let end = address[(start + 3)...].firstIndex { $0 == 47 || $0 == 63 || $0 == 35 } ?? address.count
        var server = address.text(start + 3, end - start - 3)
        var user = ""
        if let at = server.lastIndex(of: "@") {
            user = encode(String(server[...at]))
            server = String(server[server.index(after: at)...])
        }
        var port = ""
        if let colon = server.lastIndex(of: ":"), !server[colon...].contains("]") {
            port = String(server[colon...])
            server = String(server[..<colon])
        }
        guard port.count < 2 || (port.dropFirst().allSatisfy(\.isAsciiDigit) && HostNames.isValidPort(Int(port.dropFirst()) ?? 0)) else { return nil }
        guard let host = asciiName(server), isServer(host) else { return nil }
        // The part behind # is only for browsers.
        return Parts(scheme: scheme, user: user, host: host, port: port, rest: encode(address.text(end).substringBefore("#")))
    }

    /// Looks for signs that no name of a server has. Names with an underscore are common in home networks.
    private static func isServer(_ host: String) -> Bool {
        func consists(_ name: Substring, _ others: String) -> Bool { !name.isEmpty && name.utf8.allSatisfy { isLetterOrDigit($0) || others.utf8.contains($0) } }
        if host.hasPrefix("[") { return host.hasSuffix("]") && host.contains(":") && consists(host.dropFirst().dropLast(), ":.%") }
        return consists(host[...], "-._")
    }

    /// The address in the form that a request needs, or nil when the text is no complete address with http or https.
    static func clean(_ text: String) -> String? {
        guard let parts = partsOf(text) else { return nil }
        let clean = parts.scheme + "://" + parts.user + parts.host + parts.port + parts.rest
        return URL(string: clean) == nil ? nil : clean
    }

    /// The server of an address in lower case, nil when the text is no address with http or https.
    static func hostOf(_ text: String) -> String? { clean(text) == nil ? nil : partsOf(text)?.host.lowercased() }

    /// The last part of the path, "" when the address has none.
    static func fileNameOf(_ address: String) -> String {
        guard let path = clean(address)?.substringAfter("://").substringBefore("?"), path.contains("/") else { return "" }
        return decode(path.trimEnd("/").substringAfterLast("/", ""))
    }

    /// Replaces %20 and the like by their characters. Wrong codes stay as they are.
    static func decode(_ text: String) -> String {
        let signs = Array(text.utf8)
        var result: [UInt8] = []
        result.reserveCapacity(signs.count)
        var i = 0
        while i < signs.count {
            if isCode(signs, i) {
                result.append(UInt8(hexDigit(signs[i + 1])! * 16 + hexDigit(signs[i + 2])!))
                i += 3
            } else {
                result.append(signs[i])
                i += 1
            }
        }
        return String(decoding: result, as: UTF8.self)
    }

    /// The name of a server in the form of the name service: "bücher.example" becomes "xn--bcher-kva.example". Nil when a part is empty or too long.
    private static func asciiName(_ name: String) -> String? {
        if name.utf8.allSatisfy({ $0 < 128 }) { return name }
        var labels: [String] = []
        // Languages of East Asia have full stops of their own.
        for label in name.unicodeScalars.split(omittingEmptySubsequences: false, whereSeparator: { [0x2E, 0x3002, 0xFF0E, 0xFF61].contains($0.value) }) {
            var text = String(label)
            if !text.utf8.allSatisfy({ $0 < 128 }) {
                text = text.lowercased().precomposedStringWithCompatibilityMapping
                if !text.utf8.allSatisfy({ $0 < 128 }) { text = "xn--" + punycode(Array(text.unicodeScalars)) }
            }
            if text.utf8.count > 63 || (text.isEmpty && label.endIndex != name.unicodeScalars.endIndex) { return nil }
            labels.append(text)
        }
        return labels.joined(separator: ".")
    }

    /// RFC 3492: first the plain letters, then the places and codes of all others.
    private static func punycode(_ text: [Unicode.Scalar]) -> String {
        var result = String(String.UnicodeScalarView(text.filter { $0.value < 128 }))
        let plain = result.count
        if plain > 0 { result += "-" }
        var code = 128
        var delta = 0
        var bias = 72
        var done = plain
        while done < text.count {
            let next = text.lazy.map { Int($0.value) }.filter { $0 >= code }.min()!
            delta += (next - code) * (done + 1)
            code = next
            for sign in text {
                if sign.value < code { delta += 1 }
                if sign.value != code { continue }
                var rest = delta
                var base = 36
                while true {
                    let limit = min(max(base - bias, 1), 26)
                    if rest < limit { break }
                    result += letter(limit + (rest - limit) % (36 - limit))
                    rest = (rest - limit) / (36 - limit)
                    base += 36
                }
                result += letter(rest)
                // The next number becomes short when the step size fits the last ones.
                delta = done == plain ? delta / 700 : delta / 2
                delta += delta / (done + 1)
                bias = 0
                while delta > 455 {
                    delta /= 35
                    bias += 36
                }
                bias += 36 * delta / (delta + 38)
                delta = 0
                done += 1
            }
            delta += 1
            code += 1
        }
        return result
    }

    /// 0 to 25 are the letters, 26 to 35 the digits.
    private static func letter(_ value: Int) -> String { String(UnicodeScalar(UInt8(value < 26 ? value + 97 : value + 22))) }
}
