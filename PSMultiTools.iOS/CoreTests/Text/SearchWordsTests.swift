import XCTest
@testable import Core

final class SearchWordsTests: XCTestCase {
    override func tearDown() { Texts.use(.english, [:]) }

    func testRemovesDifferencesThatDoNotMatter() throws {
        let forms = [
            "PARAM.SFO": "param.sfo", "Größe": "grosse", "Éléphant ÆSIR": "elephant aesir", "İstanbul ığdır": "istanbul igdir", "Łódź": "lodz", "Ａ１ ①": "a1 1", "٣٤": "34",
            // The short i of Russian is a letter of its own, the dots of the other one are not.
            "Йод Ёлка": "\u{439}од елка", "ゲーム ﾃﾚﾋﾞ": "け\u{30FC}む てれひ", "きゃ キャ": "きや きや", "한국어": "한국어",
        ]
        for (text, simple) in forms { XCTAssertEqual(simpleFormOf(text), simple, text) }
        XCTAssertEqual(simpleFormOf("ثلاثة أشياء"), "ثلاثة أشياء")
        Texts.use(try XCTUnwrap(Language.find("ar")), [:])
        XCTAssertEqual(simpleFormOf("ثلاثة أشياء مبنى"), "ثلاثت اشياا مبني")
        Texts.use(try XCTUnwrap(Language.find("fa")), [:])
        XCTAssertEqual(simpleFormOf("كتابي"), "کتابی")
    }

    func testAWordOnlyHasToBeginLikeOneOfTheText() {
        let texts = ["Trophy editor", "All trophies of a game", "PARAM.SFO editor", "Package viewer"]
        func find(_ text: String) -> [String] { SearchWords.find(text) { words in texts.filter { words.fitIn($0) } } }
        XCTAssertEqual(find("trophy"), ["Trophy editor", "All trophies of a game"])
        XCTAssertEqual(find("editors param.sfo"), ["PARAM.SFO editor"])
        XCTAssertEqual(find("param.sfx"), [])
        XCTAssertEqual(find("packaging"), ["Package viewer"])
        XCTAssertEqual(find("  "), [])
        let hits = SearchWords.find("editor") { words in [words.hitsIn("the editor"), words.hitsIn("edito"), words.hitsIn("game")] }
        XCTAssertEqual(hits, [2, 1, 0])
    }
}
