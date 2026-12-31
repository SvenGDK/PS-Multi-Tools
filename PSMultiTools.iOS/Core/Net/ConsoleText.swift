import Foundation

/// Texts from consoles and servers: UTF-8, or the Western code page of older Windows programs.
enum ConsoleText {
    static func decode(_ bytes: [UInt8], offset: Int = 0, count: Int? = nil) -> String {
        let part = bytes[offset..<offset + (count ?? bytes.count - offset)]
        let text = String(decoding: part, as: UTF8.self)
        // Wrong bytes have become another character, so the text is no longer the same.
        return text.utf8.elementsEqual(part) ? text : Array(part).text(encoding: .isoLatin1)
    }

    /// The bytes behind an escaped path: "%20" and "+" stand for a space.
    static func unescape(_ path: String) -> [UInt8] {
        let source = Array(path.utf8)
        var result: [UInt8] = []
        result.reserveCapacity(source.count)
        var i = 0
        while i < source.count {
            if source[i] == 37 && i + 2 < source.count, let high = hexDigit(source[i + 1]), let low = hexDigit(source[i + 2]) {
                result.append(UInt8(high * 16 + low))
                i += 3
            } else {
                result.append(source[i] == 43 ? 32 : source[i])
                i += 1
            }
        }
        return result
    }

    /// Replaces the names and numbers of characters in a web page: "&amp;" and "&#38;" become "&". Unknown ones stay.
    static func decodeHtml(_ text: String) -> String {
        let signs = Array(text.utf8)
        guard signs.contains(38) else { return text }
        var result: [UInt8] = []
        result.reserveCapacity(signs.count)
        var i = 0
        while i < signs.count {
            if signs[i] == 38 {
                var end = i + 1
                // Another "&" before the semicolon means that this one is a normal character.
                while end < signs.count && signs[end] != 59 && signs[end] != 38 { end += 1 }
                if end < signs.count && signs[end] == 59, let code = codeOf(signs[(i + 1)..<end]) {
                    result += String(code).utf8
                    i = end + 1
                    continue
                }
            }
            result.append(signs[i])
            i += 1
        }
        return result.text()
    }

    private static func codeOf(_ name: ArraySlice<UInt8>) -> Unicode.Scalar? {
        if name.count > 32 { return nil }
        let text = String(decoding: name, as: UTF8.self)
        if name.count < 2 || name.first != 35 { return entities[text] }
        let number = text.hasPrefix("#x") || text.hasPrefix("#X") ? Int(text.dropFirst(2), radix: 16) : Int(text.dropFirst())
        return number.flatMap { UInt32(exactly: $0) }.flatMap(Unicode.Scalar.init)
    }

    /// The names of HTML 4. A group has one name for each character from its first one on.
    private static let entities: [String: Unicode.Scalar] = {
        var names: [String: Unicode.Scalar] = [:]
        func add(_ first: UInt32, _ text: String) {
            for (i, name) in text.split(separator: " ").enumerated() where name != "-" { names[String(name)] = Unicode.Scalar(first + UInt32(i)) }
        }
        add(160, "nbsp iexcl cent pound curren yen brvbar sect uml copy ordf laquo not shy reg macr")
        add(176, "deg plusmn sup2 sup3 acute micro para middot cedil sup1 ordm raquo frac14 frac12 frac34 iquest")
        add(192, "Agrave Aacute Acirc Atilde Auml Aring AElig Ccedil Egrave Eacute Ecirc Euml Igrave Iacute Icirc Iuml")
        add(208, "ETH Ntilde Ograve Oacute Ocirc Otilde Ouml times Oslash Ugrave Uacute Ucirc Uuml Yacute THORN szlig")
        add(224, "agrave aacute acirc atilde auml aring aelig ccedil egrave eacute ecirc euml igrave iacute icirc iuml")
        add(240, "eth ntilde ograve oacute ocirc otilde ouml divide oslash ugrave uacute ucirc uuml yacute thorn yuml")
        add(913, "Alpha Beta Gamma Delta Epsilon Zeta Eta Theta Iota Kappa Lambda Mu Nu Xi Omicron Pi")
        add(929, "Rho - Sigma Tau Upsilon Phi Chi Psi Omega")
        add(945, "alpha beta gamma delta epsilon zeta eta theta iota kappa lambda mu nu xi omicron pi")
        add(961, "rho sigmaf sigma tau upsilon phi chi psi omega")
        let others = "quot 34 amp 38 apos 39 lt 60 gt 62 OElig 338 oelig 339 Scaron 352 scaron 353 Yuml 376 fnof 402 circ 710 tilde 732 thetasym 977 upsih 978 piv 982 "
            + "ensp 8194 emsp 8195 thinsp 8201 zwnj 8204 zwj 8205 lrm 8206 rlm 8207 ndash 8211 mdash 8212 lsquo 8216 rsquo 8217 sbquo 8218 ldquo 8220 rdquo 8221 "
            + "bdquo 8222 dagger 8224 Dagger 8225 bull 8226 hellip 8230 permil 8240 prime 8242 Prime 8243 lsaquo 8249 rsaquo 8250 oline 8254 frasl 8260 euro 8364 "
            + "image 8465 weierp 8472 real 8476 trade 8482 alefsym 8501 larr 8592 uarr 8593 rarr 8594 darr 8595 harr 8596 crarr 8629 lArr 8656 uArr 8657 rArr 8658 "
            + "dArr 8659 hArr 8660 forall 8704 part 8706 exist 8707 empty 8709 nabla 8711 isin 8712 notin 8713 ni 8715 prod 8719 sum 8721 minus 8722 lowast 8727 "
            + "radic 8730 prop 8733 infin 8734 ang 8736 and 8743 or 8744 cap 8745 cup 8746 int 8747 there4 8756 sim 8764 cong 8773 asymp 8776 ne 8800 equiv 8801 "
            + "le 8804 ge 8805 sub 8834 sup 8835 nsub 8836 sube 8838 supe 8839 oplus 8853 otimes 8855 perp 8869 sdot 8901 lceil 8968 rceil 8969 lfloor 8970 "
            + "rfloor 8971 lang 9001 rang 9002 loz 9674 spades 9824 clubs 9827 hearts 9829 diams 9830"
        for pair in others.components(separatedBy: " ").chunked(2) { names[pair[0]] = Unicode.Scalar(UInt32(pair[1])!) }
        return names
    }()
}
