import XCTest
@testable import Core

final class ConsoleTextTests: XCTestCase {
    func testReadsBothEncodings() {
        XCTAssertEqual(ConsoleText.decode("Käse 日本".utf8Bytes), "Käse 日本")
        XCTAssertEqual(ConsoleText.decode([0x4B, 0xE4, 0x73, 0x65]), "Käse")
        XCTAssertEqual(ConsoleText.decode([1, 0x61, 0x62, 2], offset: 1, count: 2), "ab")
        XCTAssertEqual(ConsoleText.decode([0xEF, 0xBF, 0xBD]), "\u{FFFD}")
        XCTAssertEqual(ConsoleText.decode([]), "")
        XCTAssertEqual(ConsoleText.unescape("/a%20b+c%zz%4"), "/a b c%zz%4".utf8Bytes)
        XCTAssertEqual(ConsoleText.unescape("%E4%e4"), [0xE4, 0xE4])
    }

    func testReplacesTheNamesOfCharacters() {
        let texts = [
            "a &amp; b &lt;&gt;&quot;&#39;&apos;": "a & b <>\"''", "&Agrave;&yuml;&szlig;&Omega;&sigmaf;&alefsym;": "\u{C0}\u{FF}\u{DF}\u{3A9}\u{3C2}\u{2135}", "&#x1F600;&#128512;": "\u{1F600}\u{1F600}",
            "AT&T; R&D &amp;amp;": "AT&T; R&D &amp;", "&#xD800;&#1114112;&#-1;&#;&#x;&;": "&#xD800;&#1114112;&#-1;&#;&#x;&;", "&&amp;": "&&", "&eacute &eacute;": "&eacute \u{E9}", "日本&hellip;": "日本\u{2026}",
        ]
        for (text, plain) in texts { XCTAssertEqual(ConsoleText.decodeHtml(text), plain) }
    }

    func testFindsValuesInAPage() {
        let page = HtmlPage.parse(
            "<html><!-- <p>no</p> --><body class='a &amp; b' ID=main>One <b>two</b> three<br>four<script>if (a < b) '</p>'</script><ul><li>x<li class=\"y\">z<ul><li>inner</ul></ul><p>5 < 6</p></body></html>"
        )
        XCTAssertEqual(page.all("body").map { [$0.attribute("class"), $0.attribute("id"), $0.attribute("none")] }, [["a & b", "main", ""]])
        let body = page.all("body")[0]
        XCTAssertEqual(body.ownText, "One  threefour")
        XCTAssertEqual(page.all("li").map(\.text), ["x", "zinner", "inner"])
        let second = page.all("li")[1]
        XCTAssertEqual(second.textWithout(second.elements[0]), "z")
        XCTAssertEqual(page.all("p").map(\.text), ["5 < 6"])
        XCTAssertEqual(page.all("ul").count, 2)
        for odd in ["<", "</", "<>", "<a", "<a b", "<a b=", "<a b='", "<a =>", "<script>", "<script", "<li><li", "&#99999999999;", "</a></b>", "<!--", "<!-->"] { _ = HtmlPage.parse(odd).text }
        XCTAssertEqual(HtmlPage.parse(String(repeating: "<i>", count: 50_000) + "x").text, "x")
    }
}
