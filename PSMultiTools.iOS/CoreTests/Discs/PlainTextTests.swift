import XCTest
@testable import Core

final class PlainTextTests: XCTestCase {
    func testKnowsAllSpaces() {
        let spaces = (0...0xFFFF).compactMap { Unicode.Scalar(UInt32($0)) }.filter { isSpace($0) }.map(\.value)
        XCTAssertEqual(spaces, Array(9...13) + [0x20, 0x85, 0xA0, 0x1680] + Array(0x2000...0x200A) + [0x2028, 0x2029, 0x202F, 0x205F, 0x3000])
        XCTAssertTrue(isSpace("\r\n" as Character) && !isSpace("a" as Character))
        XCTAssertEqual(" \t\u{A0}a b\u{2028}\r\n".trimSpaces(), "a b")
        XCTAssertEqual("\u{1C}a\u{1F} ".trimSpaces(), "\u{1C}a\u{1F}")
        XCTAssertEqual(" \r\n".trimSpaces(), "")
    }

    func testDecodesOldTexts() throws {
        func decode(_ page: Int, _ data: [UInt8]) throws -> String { try XCTUnwrap(LegacyText.windows(page)).decode(data) }
        XCTAssertEqual(try decode(1252, [0x4D, 0xFC, 0x73, 0x69, 0x6B, 0x20, 0x80]), "Müsik €")
        XCTAssertEqual(try decode(932, [0x83, 0x5C, 0x83, 0x74, 0x83, 0x67, 0x5C, 0xB1]), "ソフト\\ｱ")
        XCTAssertEqual(try decode(1251, [0xCF, 0xF0, 0xE8]), "При")
        XCTAssertEqual(try decode(936, [0xD3, 0xCE, 0xCF, 0xB7]), "游戏")
        XCTAssertEqual(try decode(950, [0xB9, 0x43, 0xC0, 0xB8]), "遊戲")
        XCTAssertEqual(try decode(949, [0xB0, 0xD4, 0xC0, 0xD3]), "게임")
        // The rest of a damaged text stays readable.
        XCTAssertEqual(try decode(932, [0x41, 0x83, 0x20, 0x83, 0x5C, 0x83]), "A\u{FFFD} ソ\u{FFFD}")
        XCTAssertNil(LegacyText.windows(1))
        for (language, page) in [("ja-JP", 932), ("zh-Hant-TW", 950), ("zh-TW", 950), ("zh-Hans-CN", 936), ("de-LU", 1252), ("pl-PL", 1250), ("ru-RU", 1251), ("fa-IR", 1256)] {
            XCTAssertEqual(LegacyText.ofSystem(locale: Locale(identifier: language)), LegacyText.windows(page), language)
        }
        XCTAssertEqual(LegacyText.utf16([0, 0x41, 0xD8, 0x00, 0x42], 0, 5, isBigEndian: true), "A\u{FFFD}\u{FFFD}")
        XCTAssertNil(decodeUtf8([0x41, 0xFC]))
        XCTAssertEqual(decodeUtf8([0xEF, 0xBB, 0xBF, 0x41, 0]), "\u{FEFF}A\0")
        XCTAssertEqual(decodeUtf8([0xEF, 0xBB, 0xBF, 0x41], start: 3), "A")
    }

    func testComparesNamesByTheirCapitals() {
        XCTAssertLessThan(compareCapitals("a", "B"), 0)
        XCTAssertEqual(compareCapitals("Readme.TXT", "README.txt"), 0)
        // "_" stands behind the capital letters, but in front of the small ones.
        XCTAssertGreaterThan(compareCapitals("_a", "Z"), 0)
        XCTAssertLessThan(compareCapitals("a", "ab"), 0)
        XCTAssertGreaterThan(compareCapitals("ab", "a"), 0)
        XCTAssertEqual(compareCapitals("ä\u{1F80}ǆ", "Ä\u{1F88}Ǆ"), 0)
        XCTAssertNotEqual(compareCapitals("ß", "SS"), 0)
        XCTAssertGreaterThan(compareCapitals("ß", "Z"), 0)
    }

    /// Compares with the tables of Java. Temporary.
    func testComparesTables() throws {
        guard let path = ProcessInfo.processInfo.environment["PSMT_JAVA"] else { throw XCTSkip("Only on demand.") }
        var capitals: [Int: Int] = [:]
        for line in try DiskFile(path).readAll().text().lines() {
            let parts = line.components(separatedBy: " ")
            if parts[0] == "U" { capitals[Int(parts[1])!] = Int(parts[2])! }
            if parts[0] != "C" && parts[0] != "P" { continue }
            let pages = ["windows-31j": 932, "GBK": 936, "EUC-KR": 949, "Big5": 950]
            let page = pages[parts[1]] ?? Int(parts[1].substringAfter("-"))!
            let text = try XCTUnwrap(LegacyText.windows(page), parts[1])
            var differences: [String] = []
            for entry in parts.dropFirst(2) where !entry.isEmpty {
                let code = Int(entry.substringBefore("="))!, wanted = Int(entry.substringAfter("="))!
                let data = parts[0] == "C" ? [UInt8(code)] : [UInt8(code >> 8), UInt8(code & 0xFF)]
                let own = text.decode(data).unicodeScalars.map { Int($0.value) }
                if own != [wanted] { differences.append("\(String(code, radix: 16)): \(own.map { String($0, radix: 16) }) not \(String(wanted, radix: 16))") }
            }
            print("\(parts[0]) \(parts[1]): \(differences.count) differences of \(parts.count - 2): \(differences.prefix(12).joined(separator: ", "))")
        }
        var wrong: [String] = []
        for c in 0..<65536 where !(0xD800..<0xE000).contains(c) {
            let letter = String(Unicode.Scalar(UInt32(c))!), wanted = String(Unicode.Scalar(UInt32(capitals[c] ?? c))!)
            if compareCapitals(letter, wanted) != 0 { wrong.append(String(c, radix: 16)) }
        }
        print("capitals: \(wrong.count) differences: \(wrong.prefix(60).joined(separator: " "))")
        // How long do the largest files with cheats take?
        let raw = (0..<100_000).map { $0 % 20 == 0 ? "Infinite lives \($0)" : "2012ABCD 0000\(String($0 % 10000).padStart(4, "0"))" }.joined(separator: "\r\n")
        func now() -> Int { Int(clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID) / 1_000_000) }
        var start = now()
        let pnach = CheatCodes.toPnach(raw)
        print("\(raw.utf8.count) bytes to PNACH: \(now() - start) ms")
        start = now()
        let back = CheatCodes.toRaw(pnach)
        print("\(pnach.utf8.count) bytes to RAW: \(now() - start) ms, \(back.utf8.count)")
        start = now()
        print("\(CheatCodes.count(pnach)) codes: \(now() - start) ms")
    }

    /// Compares with results of the Android app for random texts. Temporary.
    func testComparesRandomTexts() throws {
        guard let path = ProcessInfo.processInfo.environment["PSMT_FUZZ"] else { throw XCTSkip("Only on demand.") }
        func plain(_ text: String) -> String {
            var result = String.UnicodeScalarView()
            var isMark = false
            for sign in text.unicodeScalars {
                if isMark { result.append(sign == "n" ? "\n" : sign == "r" ? "\r" : sign == "t" ? "\t" : sign) } else if sign != "\\" { result.append(sign) }
                isMark = !isMark && sign == "\\"
            }
            return String(result)
        }
        func sorted(_ texts: [String: String]) -> String { "{" + texts.sorted { $0.key < $1.key }.map { $0.key + "=" + $0.value }.joined(separator: ", ") + "}" }
        let near = Neighbours(files: [FakeFile("a.bin", bytes(30 * 2352)), FakeFile("b.bin", bytes(3000))])
        var counts: [String: (all: Int, wrong: Int)] = [:]
        for record in try DiskFile(path).readAll().split(separator: 2) {
            let fields = record.split(separator: 1, omittingEmptySubsequences: false).map { String(decoding: $0, as: UTF8.self) }
            if fields.count < 3 { continue }
            let kind = fields[0].trim { $0 == "\n" }.components(separatedBy: "|")
            let input = plain(fields[1])
            let wanted = plain(fields[2])
            let letters = kind.count > 1 ? CodeLetters.allCases.first { String(describing: $0).capitalizedFirst == kind[1] }! : .unchanged
            let flag = kind.count > 2 && kind[2] == "true"
            let own = DiscSamples.attempt {
                switch kind[0] {
                case "raw": return CheatCodes.toRaw(input, skipTitle: flag, skipBlankLines: !flag, letters: letters)
                case "pnach": return CheatCodes.toPnach(input, title: plain(kind[3]), namesAsGroups: flag, skipBlankLines: !flag, letters: letters)
                case "count": return "\(CheatCodes.count(input)) \(CheatCodes.isPnach(input))"
                case "normalize": return "\(DiscIds.normalize(input) ?? "null") \(DiscIds.toBootName(input)) \(DiscIds.regionOf(input))"
                default:
                    let sheet = try CueSheet.load(FakeFile("x.cue", input.utf8Bytes), near: near)
                    let tracks = sheet.tracks.map { track -> String in
                        let indexes = track.indexes.map { "\($0.number):\($0.file.name):\($0.sector):\($0.discSector)" }.joined(separator: ",")
                        let mode = String(describing: track.mode).capitalizedFirst, type = String(describing: track.fileType).capitalizedFirst
                        return "\(track.number) \(mode) \(track.modeText) \(track.sectorSize) \(track.file.name) \(type) \(track.pregap) \(track.postgap) \(track.sectorCount) \(track.offset) \(indexes) \(sorted(track.texts))"
                    }
                    return "\(sheet.sectorCount) \(sheet.files.map(\.name).joined(separator: ",")) \(sorted(sheet.texts))|" + tracks.joined(separator: "|")
                }
            }
            counts[kind[0], default: (0, 0)].all += 1
            if !own.unicodeScalars.elementsEqual(wanted.unicodeScalars) {
                counts[kind[0]]!.wrong += 1
                if counts[kind[0]]!.wrong <= 8 { print("DIFFERENT \(fields[0].debugDescription)\n  input  \(input.debugDescription)\n  own    \(own.debugDescription)\n  wanted \(wanted.debugDescription)") }
            }
        }
        print(counts)
    }
}
