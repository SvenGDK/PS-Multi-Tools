import XCTest
@testable import Core

final class StringsTests: XCTestCase {
    func testCutsTexts() {
        XCTAssertEqual("a.b.c".substringBefore("."), "a")
        XCTAssertEqual("a.b.c".substringAfter("."), "b.c")
        XCTAssertEqual("a.b.c".substringBeforeLast("."), "a.b")
        XCTAssertEqual("a.b.c".substringAfterLast("."), "c")
        XCTAssertEqual("abc".substringAfter(".", ""), "")
        XCTAssertEqual("abc".substringBefore("."), "abc")
        XCTAssertEqual(" \t a \r\n".trim(), "a")
        XCTAssertEqual("a/b//".trimEnd("/"), "a/b")
        XCTAssertEqual("007".trimStart("0"), "7")
        XCTAssertEqual("abc".removePrefix("ab"), "c")
        XCTAssertEqual("abc".removeSuffix("bc"), "a")
        XCTAssertEqual("7".padStart(3, "0"), "007")
        XCTAssertEqual("a\r\nb\rc\nd".lines(), ["a", "b", "c", "d"])
        XCTAssertEqual("".lines(), [""])
        XCTAssertEqual("a\r\n\r\nb\n".lines(), ["a", "", "b", ""])
        // An accent behind a line end belongs to the next line.
        XCTAssertEqual("a\r\u{301}b".lines(), ["a", "\u{301}b"])
        XCTAssertEqual("a\r\n\u{301}b".lines(), ["a", "\u{301}b"])
        XCTAssertEqual("abcde".chunked(2), ["ab", "cd", "e"])
        XCTAssertEqual("élan".capitalizedFirst, "Élan")
        XCTAssertTrue("PARAM.SFO".equalsIgnoreCase("param.sfo") && !"a".equalsIgnoreCase(nil))
        XCTAssertTrue(" \u{3000}\n".isBlank && "".isBlank && "a".isNotBlank)
        XCTAssertNil(" ".nilIfBlank)
        XCTAssertNil("12a".toInt())
    }

    func testFindsPatterns() {
        let number = Pattern("([0-9]+)(?:-([0-9]+))?")
        let match = number.find("a 12-34 b 5")
        XCTAssertEqual(match?.value, "12-34")
        XCTAssertEqual(match?.groups, ["12-34", "12", "34"])
        XCTAssertEqual(number.findAll("a 12-34 b 5").map(\.value), ["12-34", "5"])
        XCTAssertEqual(number.findAll("5").first?.hasGroup, [true, true, false])
        XCTAssertEqual(number.find("a 12-34 b 5", from: 7)?.value, "5")
        XCTAssertNil(number.find("abc"))
        // The whole text has to fit, also when a shorter part fits first.
        let either = Pattern("a|ab")
        XCTAssertTrue(either.matches("ab"))
        XCTAssertFalse(either.matches("ab\n"))
        XCTAssertFalse(Pattern("a$").matches("a\n"))
        XCTAssertTrue(Pattern("A.C", ignoreCase: true, dotAll: true).matches("a\nc"))
        XCTAssertEqual(number.replace("a1b2-3") { "<\($0[1])>" }, "a<1>b<2>")
        XCTAssertEqual(Pattern("[,;]").split("a,b;;c"), ["a", "b", "", "c"])
        XCTAssertEqual(Pattern("x").split("abc"), ["abc"])
        XCTAssertEqual(Pattern("\u{1F600}").find("a\u{1F600}b")?.range.length, 2)
    }

    func testGroupsAndSortsLists() {
        let words = ["b1", "a1", "b2", "a2", "c1"]
        XCTAssertEqual(words.sortedBy { $0.first! }, ["a1", "a2", "b1", "b2", "c1"])
        XCTAssertEqual(words.groupedBy { $0.first! }.map { "\($0.key)\($0.values.count)" }, ["b2", "a2", "c1"])
        XCTAssertEqual(words.distinctBy { $0.first! }, ["b1", "a1", "c1"])
        XCTAssertEqual([3, 1, 3, 2, 1].distinct(), [3, 1, 2])
        XCTAssertEqual([1, 2, 3, 4, 5].chunked(2), [[1, 2], [3, 4], [5]])
        XCTAssertNil(words.at(5))
        XCTAssertNil(words.at(-1))
    }
}
