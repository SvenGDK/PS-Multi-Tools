import XCTest
@testable import Core

/// Web pages are full of mistakes. Browsers show them anyway, and so the reader finds the elements.
final class HtmlTreeTests: XCTestCase {
    private func textsOf(_ page: String, _ name: String) -> [String] { HtmlTree(page).nodes.filter { $0.name == name }.map { $0.text.trim() } }

    func testReadsElementsAttributesAndTexts() throws {
        let page = HtmlTree(#"<div id=a class='x y' DATA-QA = "b > c" checked data="a&amp;b"/>Text &lt;1&gt; <b>bold</b><!-- <i>no</i> --><br><img src=a/b.png></div><p id="a">second</p>"#)
        let div = try XCTUnwrap(page.find("id", "a"))
        XCTAssertEqual(["id", "class", "data-qa", "checked", "data", "missing"].map(div.attribute), ["a", "x y", "b > c", "", "a&b", ""])
        XCTAssertEqual(div.name, "div")
        XCTAssertEqual(page.nodes.map(\.name), ["div", "b", "br", "img", "p"])
        XCTAssertEqual(page.nodes[3].attribute("src"), "a/b.png")
        XCTAssertNil(page.find("id", "none"))
    }

    func testFindsTheEndsThatAreMissing() {
        let rows = "<table><tr><td>1<td>2<tr><th>3<td>4</table>after<table><tr><td>5</table>"
        XCTAssertEqual(textsOf(rows, "td"), ["1", "2", "4", "5"])
        XCTAssertEqual(textsOf(rows, "tr"), ["12", "34", "5"])
        XCTAssertEqual(textsOf("<ul><li>one<li>two</ul>", "li"), ["one", "two"])
        XCTAssertEqual(textsOf("<p>one<p>two", "p"), ["one", "two"])
        XCTAssertEqual(textsOf("<dl><dt>name<dd>value<dt>other<dd>last</dl>", "dt"), ["name", "other"])
        // A table in a cell has its own rows.
        let nested = HtmlTree("<table><tr><td>a<table><tr><td>b</td></tr></table></td><td>c</td></tr></table>")
        XCTAssertEqual(nested.nodes.filter { $0.name == "td" }.map(\.text), ["ab", "b", "c"])
        XCTAssertEqual(nested.nodes[1].children.map(\.name), ["td", "td"])
        XCTAssertEqual(nested.nodes[1].children.map(\.text), ["ab", "c"])
        XCTAssertEqual(nested.nodes[2].parent, nested.nodes[1])
    }

    func testIgnoresEndsWithoutAStartAndCodeOfScripts() {
        XCTAssertEqual(textsOf("<div></b>a</span></td>b</div></div>", "div"), ["ab"])
        XCTAssertEqual(textsOf("<div>a<script>if (a < b) { '<div>c</div>' }</script><style>p > a { }</style>d</div>", "div"), ["ad"])
        XCTAssertEqual(HtmlTree("<script>var a = \"<b>\";</script>").nodes.map(\.html), ["var a = \"<b>\";"])
        XCTAssertEqual(textsOf("<p>a < b, 3<4 & c</p>", "p"), ["a < b, 3<4 & c"])
        XCTAssertEqual(textsOf("<!DOCTYPE html><?xml version='1.0'?><p>a</p>", "p"), ["a"])
    }

    func testNeverFailsWithADamagedPage() {
        let page = #"<html><head><meta name="a" content='b'></head><!-- x --><body class=x><table id="t"><tr><td a="1" b='2' c=3>text &amp; more</td></tr></table><script>1 < 2</script></body></html>"#
        for length in 0...page.count {
            for node in HtmlTree(String(page.prefix(length))).nodes {
                XCTAssertEqual(node.contentEnd - node.contentStart, node.html.utf16.count)
                _ = node.text
                _ = node.children
            }
        }
        for odd in [
            "<", "</", "<>", "</>", "<!", "<!--", "<!-->", "<a", "<a b", "<a b=", "<a b='", "<a b=\"c", "<a =>", "<a /", "<script>", "<script", "< a>", "<a/b>", "&#99999999999;&#x;&#;&;&nope;",
        ] {
            for node in HtmlTree(odd).nodes { _ = node.text }
            _ = HtmlTree.withoutTags(Array(odd.utf16), 0, odd.utf16.count)
        }
    }

    func testReadsPagesWithAGreatDepthOrSize() {
        let depth = 100_000
        let tree = HtmlTree(String(repeating: "<div>", count: depth) + "text" + String(repeating: "</div>", count: depth))
        XCTAssertEqual(tree.nodes.count, depth)
        XCTAssertEqual(tree.nodes[10].text, "text")
        let rows = HtmlTree("<table>" + String(repeating: "<tr><td>1<td>2", count: 20_000) + "</table>")
        XCTAssertEqual(rows.nodes[0].children.count, 20_000)
    }

    func testWritesTheCharactersBehindTheirNames() {
        let written = "&eacute; &copy; &#8482; &euro; &#65; &#x42; &nbsp;| &unknown; &amp"
        let shown = "\u{E9} \u{A9} \u{2122} \u{20AC} A B \u{A0}| &unknown; &amp"
        let nodes = HtmlTree("<p title='\(written)'>\(written)</p>").nodes
        XCTAssertEqual(nodes.count, 1)
        XCTAssertEqual([nodes[0].text, nodes[0].attribute("title"), nodes[0].html], [shown, shown, written])
    }

    func testAnElementKeepsItsPage() {
        // Nobody else holds the page here.
        let node = HtmlTree("<ul><li>one<li>two</ul>").nodes[0]
        XCTAssertEqual(node.children.map(\.text), ["one", "two"])
        XCTAssertEqual(node.descendants.map(\.html), ["one", "two"])
    }
}
