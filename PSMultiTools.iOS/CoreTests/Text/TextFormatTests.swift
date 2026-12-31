import XCTest
@testable import Core

final class TextFormatTests: XCTestCase {
    private let text = "[Settings]\nName=Gerät 日本語 \u{1F3AE}\nFTP=1"

    private func checkKept(_ data: [UInt8], _ expected: String, _ name: String, line: UInt = #line) throws {
        let (read, format) = try XCTUnwrap(TextFormat.read(data), line: line)
        XCTAssertEqual(read, expected, line: line)
        XCTAssertEqual(format.name, name, line: line)
        XCTAssertEqual(format.write(read), data, line: line)
    }

    func testEveryEncodingComesBackByteForByte() throws {
        try checkKept(text.utf8Bytes, text, "UTF-8")
        try checkKept([0xEF, 0xBB, 0xBF] + text.utf8Bytes, text, "UTF-8")
        try checkKept([0xFF, 0xFE] + text.bytes(.utf16LittleEndian), text, "UTF-16LE")
        try checkKept([0xFE, 0xFF] + text.bytes(.utf16BigEndian), text, "UTF-16BE")
        try checkKept("Größe=1\n".latin1, "Größe=1\n", "ISO 8859-1")
        try checkKept([], "", "UTF-8")
    }

    func testTheEditorSeesSimpleLineEndsAndTheFileKeepsItsOwn() throws {
        try checkKept("a\r\nb\r\n".utf8Bytes, "a\nb\n", "UTF-8")
        let format = try XCTUnwrap(TextFormat.read("a\r\nb".utf8Bytes)).format
        XCTAssertEqual(format.write("a\nb\nc").text(), "a\r\nb\r\nc")
        XCTAssertEqual(format.toUtf8().write("a\nb").text(), "a\r\nb")
    }

    func testMixedLineEndsStayAsTheyAre() throws {
        for mixed in ["a\r\nb\nc", "a\rb\r\nc", "a\r\nb\r", "a\rb"] { try checkKept(mixed.utf8Bytes, mixed, "UTF-8") }
    }

    func testAFileWithZerosIsNoText() { XCTAssertNil(TextFormat.read([0x7F, 0x45, 0x4C, 0x46, 2, 1, 1, 0, 0])) }

    func testItNamesTheFirstCharacterThatTheEncodingDoesNotHave() throws {
        let latin = try XCTUnwrap(TextFormat.read("Größe".latin1)).format
        XCTAssertNil(latin.missingIn("Übergröße ÿ"))
        XCTAssertEqual(latin.missingIn("5 € für 日本"), "€")
        XCTAssertEqual(latin.missingIn("Spiel \u{1F3AE}"), "\u{1F3AE}")
        XCTAssertNil(latin.toUtf8().missingIn(text))
        XCTAssertNil(try XCTUnwrap(TextFormat.read(text.utf8Bytes)).format.missingIn(text))
    }
}
