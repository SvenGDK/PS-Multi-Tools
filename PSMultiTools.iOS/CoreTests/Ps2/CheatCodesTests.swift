import XCTest
@testable import Core

final class CheatCodesTests: XCTestCase {
    private let expected = try! DiscSamples.expected("ps2.txt.gz")

    func testConvertsCheatsLikeTheDesktopProgram() throws {
        var count = 0
        while let text = expected["cheats.\(count).text"] {
            XCTAssertEqual("\(DiscSamples.name(CheatCodes.isPnach(text))) \(CheatCodes.count(text))", expected["cheats.\(count).kind"])
            for letters in CodeLetters.allCases {
                for flag in [false, true] {
                    let key = String(describing: letters).capitalizedFirst + "." + DiscSamples.name(flag)
                    let raw = CheatCodes.toRaw(text, skipTitle: flag, skipBlankLines: flag, letters: letters)
                    XCTAssertEqual(raw, expected["cheats.\(count).raw.\(key)"], "raw \(count) \(key)")
                    let pnach = CheatCodes.toPnach(text, title: flag ? " My title " : "", namesAsGroups: !flag, skipBlankLines: flag, letters: letters)
                    XCTAssertEqual(pnach, expected["cheats.\(count).pnach.\(key)"], "pnach \(count) \(key)")
                }
            }
            count += 1
        }
        XCTAssertGreaterThan(count, 3)
    }

    func testReadsFilesWithCheats() throws {
        let folder = try temporaryFolder()
        let samples = expected.filter { $0.key.hasPrefix("cheatfile ") }
        XCTAssertGreaterThan(samples.count, 2)
        for (key, value) in samples {
            let data = try XCTUnwrap(parseHex(key.components(separatedBy: " ")[2]))
            XCTAssertEqual(try CheatCodes.read(folder.with("x.pnach", data)), value, key)
        }
        XCTAssertEqual(userMessage { try CheatCodes.read(folder.with("x.bin", DiscSamples.mixed(4, 5000))) }, "x.bin is not a text file.")
        XCTAssertEqual(userMessage { try CheatCodes.read(folder.with("big.txt", bytes(4 << 20 + 1))) }, "big.txt is too large for a file with cheats.")
    }

    func testTellsPastedTextFromTypedText() {
        let pnach = "patch=1,EE,2012ABCD,extended,00000001\n"
        let raw = "2012ABCD 00000001\n"
        for (before, after) in [("", pnach), (pnach, raw), (raw, pnach), (raw, raw + raw), (raw, "2012FFFF 00000001\n"), ("\n", raw)] {
            XCTAssertTrue(CheatCodes.isPasted(before, after), "\(before) -> \(after)")
        }
        // One letter more, one less, another one, or a deleted line
        let typed = [("", "p"), (raw, raw + "2"), (raw, String(raw.dropLast())), (raw, raw.replacingOccurrences(of: "D", with: "E")), (raw + raw, raw), (raw, ""), (raw, raw), ("11", "111")]
        for (before, after) in typed { XCTAssertFalse(CheatCodes.isPasted(before, after), "\(before) -> \(after)") }
    }

    /// Letters with their own signs above them stand alone at the start of a line sometimes. They must not hide the sign in front of them.
    func testKeepsSignsThatBelongTogether() {
        XCTAssertEqual(CheatCodes.toPnach("\u{301}x\r\n2012ABCD 00000001\r\u{301}y"), "[\u{301}x]\npatch=1,EE,2012ABCD,extended,00000001\n// \u{301}y\n")
        XCTAssertEqual(CheatCodes.toRaw("[Name]\r\u{301}x\r\n\u{301}y"), "//[Name]\n\u{301}x\n\u{301}y\n")
        XCTAssertEqual(CheatCodes.toPnach("Name\nPATCH=\u{301}x"), "[Name]\nPATCH=\u{301}x\n")
    }

    func testSuggestsNamesForFiles() {
        XCTAssertEqual(CheatCodes.pnachName("SLUS-20062", 0x1A2B3C) + "|" + CheatCodes.pnachName("", 0xFFFF_FFFF), expected["pnachname"])
        let game = Ps2Program(id: "SLUS-20062", crc: 0x1A2B_3C4D)
        XCTAssertEqual(CheatCodes.fileName(true, source: "SLUS_200.62.cht", game: game), "SLUS-20062_1A2B3C4D.pnach")
        XCTAssertEqual(CheatCodes.fileName(false, source: "my cheats.txt", game: game), "SLUS_200.62.cht")
        XCTAssertEqual(CheatCodes.fileName(false, source: "SLES-12345_ABCDEF01.pnach"), "SLES_123.45.cht")
        XCTAssertEqual(CheatCodes.fileName(false, source: "my cheats.txt"), "my cheats.cht")
        XCTAssertEqual(CheatCodes.fileName(true), "cheats.pnach")
        XCTAssertEqual(CheatCodes.countText("text"), "No codes found")
        XCTAssertEqual(CheatCodes.countText("2012ABCD 00000001"), "1 code")
        XCTAssertEqual(CheatCodes.countText("2012ABCD 00000001\n2012ABCD 00000002"), "2 codes")
    }

    func testCalculatesTheCrcOfPrograms() throws {
        let folder = try temporaryFolder()
        var count = 0
        for (key, value) in expected {
            let name = key.substringAfter(" ")
            if key.hasPrefix("crc ") {
                XCTAssertEqual(hex(try Ps2Elf.crc(MemorySource(DiscSamples.noise(60, XCTUnwrap(Int(name))))), digits: 8), value, key)
            } else if key.hasPrefix("program ") {
                let file = try folder.with(name, DiscSamples.resource("ids/\(name).gz"))
                let result = DiscSamples.attempt {
                    let program = try Ps2Elf.ofDisc(file)
                    return program.id + " " + hex(program.crc, digits: 8)
                }
                XCTAssertEqual(result, value, key)
            } else {
                continue
            }
            count += 1
        }
        XCTAssertGreaterThan(count, 5)
    }
}
