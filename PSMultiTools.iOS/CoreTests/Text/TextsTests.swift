import XCTest
@testable import Core

final class TextsTests: XCTestCase {
    override func tearDown() { Texts.use(.english, [:]) }

    func testKnowsTheEnglishWordsOfTheLastTexts() throws {
        Texts.use(try XCTUnwrap(Language.find("de")), [
            "{0} was not found.": ["{0} wurde nicht gefunden."], "{0} file": ["{0} Datei", "{0} Dateien"], "button\u{4}Share": ["Teilen"], "Folder": ["Ordner"],
        ])
        XCTAssertEqual(t("Folder"), "Ordner")
        XCTAssertEqual(Texts.inEnglish("Ordner"), "Folder")
        XCTAssertEqual(Texts.inEnglish(t("{0} was not found.", t("Folder"))), "Folder was not found.")
        XCTAssertEqual(Texts.inEnglish(t(2, "{0} file", "{0} files", 2)), "2 files")
        XCTAssertEqual(Texts.inEnglish(t(mark("button", "Share"))), "Share")
        XCTAssertEqual(
            Texts.inEnglish(Texts.sentences(Texts.titled(t("Folder"), Texts.listOf([t(1, "{0} file", "{0} files", 1), "", "a.pkg."])), t("{0} was not found.", "a.pkg"))),
            "Folder: 1 file, a.pkg. a.pkg was not found."
        )
        XCTAssertEqual(Texts.inEnglish("unknown"), "unknown")

        for i in 0..<600 { _ = t("{0} was not found.", i) }
        XCTAssertEqual(Texts.inEnglish("599 wurde nicht gefunden."), "599 was not found.")
        // Old texts do not fill the memory.
        XCTAssertEqual(Texts.inEnglish("0 wurde nicht gefunden."), "0 wurde nicht gefunden.")
    }

    func testValuesKeepTheirOrderInLanguagesThatRunFromRightToLeft() throws {
        let texts = ["5.00 MB", "Game [SLES-01234]", "/data/homebrew", "9 February 2007", "Every package has one."]
        for text in texts { XCTAssertEqual(Texts.inOrder(text), text) }

        let arabic = try XCTUnwrap(Language.find("ar"))
        Texts.use(arabic, ["{0} MB": ["{0} MB"], "The console has the new version of {0}.": ["تم حفظ {0}."]])
        for text in texts { XCTAssertEqual(Texts.inOrder(text), "\u{2066}\(text)\u{2069}") }
        XCTAssertEqual(Texts.inOrder(t("{0} MB", "5.00")), "\u{2066}\u{2068}5.00\u{2069} MB\u{2069}")
        // These look right without help. Copied names and IDs have no hidden characters.
        for text in ["", "SLES-01234", "Game 2.iso", "127.0.0.1", "3 / 10", "ゲーム", "المكتبة", "حجم 5.00 MB", t("The console has the new version of {0}.", "a.pkg"), "\u{2066}5 MB\u{2069}"] {
            XCTAssertEqual(Texts.inOrder(text), text)
        }
        XCTAssertEqual(Texts.inOrder("Game\n(a)\n"), "Game\n\u{2066}(a)\u{2069}\n")
        XCTAssertEqual(Texts.withoutMarks(Texts.inOrder(t("{0} MB", "5.00"))), "5.00 MB")
        // Dots and slashes stay in front of extensions and paths.
        let sentence = "الامتداد .bak (.esbak) أو .66600 في /data/app، وليس game.iso أو BIN/CUE."
        let ordered = "الامتداد \u{200E}.bak (\u{200E}.esbak) أو \u{200E}.66600 في \u{200E}/data/app، وليس game.iso أو BIN/CUE."
        XCTAssertEqual(Texts.inOrder(sentence), ordered)
        XCTAssertEqual(Texts.inOrder(ordered), ordered)
        XCTAssertEqual(Texts.withoutMarks(ordered), sentence)
        let list = Texts.listOf([t("{0} MB", "5.00"), "SLES-01234", "المكتبة"])
        XCTAssertEqual(list, "\u{2066}\u{2068}5.00\u{2069} MB\u{2069}\(arabic.listSeparator)SLES-01234\(arabic.listSeparator)المكتبة")
        XCTAssertEqual(Texts.inEnglish(list), "5.00 MB, SLES-01234, المكتبة")
    }

    func testAllFormsOfATimeLeadToTheSameText() throws {
        let time = try XCTUnwrap(Calendar(identifier: .gregorian).date(from: DateComponents(year: 2026, month: 12, day: 29, hour: 15, minute: 14)))
        let shown = Dates.dateTime(time).replacingOccurrences(of: "\u{202F}", with: " ")
        // The device decides about the clock and the order of day and month.
        XCTAssertTrue(shown.contains("3:14 PM") || shown.contains("15:14"), shown)
        XCTAssertTrue(shown.contains("29") && shown.contains("12") && shown.contains("26"), shown)
        XCTAssertEqual(Dates.dateTime(Int(time.timeIntervalSince1970 * 1000)), Dates.dateTime(time))
        XCTAssertTrue(shown.hasSuffix(Dates.time(time).replacingOccurrences(of: "\u{202F}", with: " ")))
    }

    func testReadsValuesInTexts() {
        XCTAssertEqual(t("{0} and {1}", "a", 5), "a and 5")
        XCTAssertEqual(t("{{0}} {0} {5} {x}", 1), "{0} 1 {5} {x}")
        XCTAssertEqual(t("{1}{0}", nil, "b"), "b")
        XCTAssertEqual(t(1234, "{0} file", "{0} files", 1234), "1,234 files")
        XCTAssertEqual(t(1, "{0} file", "{0} files", 1), "1 file")
        XCTAssertEqual(t(""), "")
        XCTAssertEqual(Texts.anyOf(["a", "b", "c"]), "a or b or c")
        XCTAssertEqual(Texts.firstOf(["a", "b", "c", "d", "e"]), "a, b, c and 2 more")
        XCTAssertEqual(Texts.sentence("a"), "a.")
    }
}
