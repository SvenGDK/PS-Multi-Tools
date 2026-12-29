package com.psmultitools.core.text

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

/** Web pages are full of mistakes. Browsers show them anyway, and so the reader finds the elements. */
class HtmlTreeTest {
    private fun textsOf(page: String, name: String): List<String> = HtmlTree(page).nodes.filter { it.name == name }.map { it.text.trim() }

    @Test
    fun `reads elements attributes and texts`() {
        val page = HtmlTree("""<div id=a class='x y' DATA-QA = "b > c" checked data="a&amp;b"/>Text &lt;1&gt; <b>bold</b><!-- <i>no</i> --><br><img src=a/b.png></div><p id="a">second</p>""")
        val div = page.find("id", "a")!!
        assertEquals(listOf("a", "x y", "b > c", "", "a&b", ""), listOf("id", "class", "data-qa", "checked", "data", "missing").map(div::attribute))
        assertEquals("div", div.name)
        assertEquals(listOf("div", "b", "br", "img", "p"), page.nodes.map { it.name })
        assertEquals("a/b.png", page.nodes[3].attribute("src"))
        assertNull(page.find("id", "none"))
    }

    @Test
    fun `finds the ends that are missing`() {
        val rows = "<table><tr><td>1<td>2<tr><th>3<td>4</table>after<table><tr><td>5</table>"
        assertEquals(listOf("1", "2", "4", "5"), textsOf(rows, "td"))
        assertEquals(listOf("12", "34", "5"), textsOf(rows, "tr"))
        assertEquals(listOf("one", "two"), textsOf("<ul><li>one<li>two</ul>", "li"))
        assertEquals(listOf("one", "two"), textsOf("<p>one<p>two", "p"))
        assertEquals(listOf("name", "other"), textsOf("<dl><dt>name<dd>value<dt>other<dd>last</dl>", "dt"))
        // A table in a cell has its own rows.
        val nested = HtmlTree("<table><tr><td>a<table><tr><td>b</td></tr></table></td><td>c</td></tr></table>")
        assertEquals(listOf("ab", "b", "c"), nested.nodes.filter { it.name == "td" }.map { it.text })
        assertEquals(listOf("td", "td"), nested.nodes[1].children.map { it.name })
        assertEquals(listOf("ab", "c"), nested.nodes[1].children.map { it.text })
    }

    @Test
    fun `ignores ends without a start and code of scripts`() {
        assertEquals(listOf("ab"), textsOf("<div></b>a</span></td>b</div></div>", "div"))
        assertEquals(listOf("ad"), textsOf("<div>a<script>if (a < b) { '<div>c</div>' }</script><style>p > a { }</style>d</div>", "div"))
        assertEquals("var a = \"<b>\";", HtmlTree("<script>var a = \"<b>\";</script>").nodes.single().html)
        assertEquals(listOf("a < b, 3<4 & c"), textsOf("<p>a < b, 3<4 & c</p>", "p"))
        assertEquals(listOf("a"), textsOf("<!DOCTYPE html><?xml version='1.0'?><p>a</p>", "p"))
    }

    @Test
    fun `never fails with a damaged page`() {
        val page = """<html><head><meta name="a" content='b'></head><!-- x --><body class=x><table id="t"><tr><td a="1" b='2' c=3>text &amp; more</td></tr></table><script>1 < 2</script></body></html>"""
        for (length in 0..page.length) {
            val tree = HtmlTree(page.take(length))
            for (node in tree.nodes) {
                assertEquals(node.html.length, node.contentEnd - node.contentStart)
                node.text
                node.children
            }
        }
        for (odd in listOf("<", "</", "<>", "</>", "<!", "<!--", "<!-->", "<a", "<a b", "<a b=", "<a b='", "<a b=\"c", "<a =>", "<a /", "<script>", "<script", "< a>", "<a/b>", "&#99999999999;&#x;&#;&;&nope;")) {
            for (node in HtmlTree(odd).nodes) node.text
            HtmlTree.withoutTags(odd, 0, odd.length)
        }
    }

    @Test
    fun `reads pages with a great depth or size`() {
        val depth = 100_000
        val tree = HtmlTree("<div>".repeat(depth) + "text" + "</div>".repeat(depth))
        assertEquals(depth, tree.nodes.size)
        assertEquals("text", tree.nodes[10].text)
        val rows = HtmlTree("<table>" + "<tr><td>1<td>2".repeat(20_000) + "</table>")
        assertEquals(20_000, rows.nodes[0].children.size)
    }

    @Test
    fun `writes the characters behind their names`() {
        val written = "&eacute; &copy; &#8482; &euro; &#65; &#x42; &nbsp;| &unknown; &amp"
        val shown = "\u00e9 \u00a9 \u2122 \u20ac A B \u00a0| &unknown; &amp"
        val node = HtmlTree("<p title='$written'>$written</p>").nodes.single()
        assertEquals(listOf(shown, shown, written), listOf(node.text, node.attribute("title"), node.html))
    }
}
