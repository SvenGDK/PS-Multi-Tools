package com.psmultitools.core.text

import com.psmultitools.core.net.ConsoleText

/** An element of a web page. */
internal class HtmlNode(private val page: HtmlTree, val name: String, private val attributes: Map<String, String>, val parent: HtmlNode?, private val index: Int, internal val contentStart: Int) {
    internal var contentEnd = contentStart
    internal var lastIndex = index

    /** The value of an attribute, "" when it is missing. */
    fun attribute(name: String): String = attributes[name].orEmpty()

    /** All elements below this one, in the order of the page. */
    val descendants: List<HtmlNode> get() = page.nodes.subList(index + 1, lastIndex + 1)

    /** The elements directly below this one. */
    val children: List<HtmlNode> get() = descendants.filter { it.parent === this }

    /** The source between the tags. */
    val html: String get() = page.source.substring(contentStart, contentEnd)

    /** The text without tags, comments, scripts and styles. */
    val text: String get() = ConsoleText.decodeHtml(HtmlTree.withoutTags(page.source, contentStart, contentEnd))

    override fun toString(): String = "<$name>"
}

/**
 * Reads the elements of a web page. Browsers forgive nearly every mistake, so this class does it as well: end tags may be missing or stand at the wrong place,
 * and nothing in a page is an error.
 */
internal class HtmlTree(internal val source: String) {
    internal val nodes = ArrayList<HtmlNode>()

    init {
        read()
    }

    /** The first element with an attribute value, null when there is none. */
    fun find(attribute: String, value: String): HtmlNode? = nodes.firstOrNull { it.attribute(attribute) == value }

    private fun read() {
        val open = ArrayList<HtmlNode>()

        /** Closes elements until only [count] are open. */
        fun closeTo(count: Int, end: Int) {
            while (open.size > count) {
                val node = open.removeAt(open.size - 1)
                node.contentEnd = end
                node.lastIndex = nodes.size - 1
            }
        }

        /** Place of the innermost open element with one of the names, -1 when one of the borders stands before it. */
        fun placeOf(names: Set<String>, borders: Set<String>): Int {
            for (i in open.indices.reversed()) {
                if (open[i].name in names) return i
                if (open[i].name in borders) return -1
            }
            return -1
        }

        var at = 0
        while (true) {
            val tag = nextTag(source, at, source.length) ?: break
            at = tag.end
            if (tag.isEnd) {
                val place = placeOf(setOf(tag.name), if (tag.name in tableParts) tableBorder else cellBorders)
                if (place >= 0) closeTo(place, tag.start)
                continue
            }
            impliedEnds[tag.name]?.let { (names, borders) ->
                // The outermost one counts: a new row ends the cell and the row before it.
                var place = placeOf(names, borders)
                while (place >= 0) {
                    closeTo(place, tag.start)
                    place = placeOf(names, borders)
                }
            }
            val node = HtmlNode(this, tag.name, attributesOf(source, tag), open.lastOrNull(), nodes.size, tag.end)
            nodes += node
            if (tag.name in emptyElements || tag.isClosed) continue
            if (tag.name in rawElements) {
                val end = endOfRaw(source, tag.end, source.length, tag.name)
                node.contentEnd = end
                at = end
                continue
            }
            // Pages with such a depth are broken. What comes next is a neighbour then.
            if (open.size < MAX_DEPTH) open += node
        }
        closeTo(0, source.length)
    }

    internal class Tag(val name: String, val start: Int, val nameEnd: Int, val end: Int, val isEnd: Boolean, val isClosed: Boolean)

    companion object {
        private const val MAX_DEPTH = 500

        private val emptyElements = setOf("area", "base", "br", "col", "embed", "hr", "img", "input", "link", "meta", "param", "source", "track", "wbr")

        /** Elements whose content is no HTML. */
        private val rawElements = setOf("script", "style")

        private val tableBorder = setOf("table")
        private val tableParts = setOf("table", "thead", "tbody", "tfoot", "tr", "td", "th")

        /** The end tag of an element outside of a cell does not end the cell. */
        private val cellBorders = setOf("table", "td", "th")

        /** Which open elements a new one ends, and how far that goes. */
        private val impliedEnds: Map<String, Pair<Set<String>, Set<String>>> = run {
            val sections = setOf("thead", "tbody", "tfoot")
            mapOf(
                "td" to (setOf("td", "th") to tableBorder + "tr"),
                "th" to (setOf("td", "th") to tableBorder + "tr"),
                "tr" to (setOf("tr") to tableBorder),
                "thead" to (sections + "tr" to tableBorder),
                "tbody" to (sections + "tr" to tableBorder),
                "tfoot" to (sections + "tr" to tableBorder),
                "li" to (setOf("li") to cellBorders + setOf("ul", "ol")),
                "dt" to (setOf("dt", "dd") to cellBorders + "dl"),
                "dd" to (setOf("dt", "dd") to cellBorders + "dl"),
                "option" to (setOf("option") to cellBorders + "select"),
                "p" to (setOf("p") to cellBorders + setOf("div", "li", "dd")),
            )
        }

        /** The text of a part of a page without its tags, comments, scripts and styles. Names of characters stay. */
        fun withoutTags(source: String, start: Int, end: Int): String {
            val text = StringBuilder(end - start)
            var at = start
            while (true) {
                val tag = nextTag(source, at, end, text)
                if (tag == null) return text.toString()
                at = if (!tag.isEnd && !tag.isClosed && tag.name in rawElements) endOfRaw(source, tag.end, end, tag.name) else tag.end
            }
        }

        /** The next tag of a page. The text before it goes to [text]. Comments are left out. */
        private fun nextTag(source: String, start: Int, end: Int, text: StringBuilder? = null): Tag? {
            var done = start
            var at = start
            while (at < end) {
                val open = source.indexOf('<', at)
                if (open < 0 || open + 1 >= end) break
                val next = source[open + 1]
                val isEnd = next == '/'
                val nameStart = if (isEnd) open + 2 else open + 1
                if (nameStart < end && isLetter(source[nameStart])) {
                    text?.append(source, done, open)
                    var nameEnd = nameStart + 1
                    while (nameEnd < end && !isBlank(source[nameEnd]) && source[nameEnd] != '>' && source[nameEnd] != '/') nameEnd++
                    val close = endOfTag(source, nameEnd, end)
                    return Tag(source.substring(nameStart, nameEnd).lowercase(), open, nameEnd, minOf(close + 1, end), isEnd, close > nameEnd && close <= end && source[close - 1] == '/')
                }
                if (next == '!' || next == '?' || isEnd) {
                    text?.append(source, done, open)
                    val isComment = source.startsWith("<!--", open)
                    val close = if (isComment) source.indexOf("-->", open + 4) else source.indexOf('>', open + 2)
                    done = if (close < 0) end else minOf(end, if (isComment) close + 3 else close + 1)
                    at = done
                    continue
                }
                // A single "<" is a normal character.
                at = open + 1
            }
            if (done < end) text?.append(source, done, end)
            return null
        }

        /** Place of the ">" of a tag. A ">" inside of quotes does not count. */
        private fun endOfTag(source: String, start: Int, end: Int): Int {
            var at = start
            var isValue = false
            while (at < end) {
                val c = source[at]
                if (c == '>') return at
                if (isValue && (c == '"' || c == '\'')) {
                    val close = source.indexOf(c, at + 1)
                    // Without the second quote the tag ends at the next ">".
                    if (close in at until end) at = close
                }
                if (!isBlank(c)) isValue = c == '='
                at++
            }
            return end
        }

        private fun endOfRaw(source: String, start: Int, end: Int, name: String): Int = source.indexOf("</$name", start, ignoreCase = true).let { if (it < 0) end else minOf(it, end) }

        private fun attributesOf(source: String, tag: Tag): Map<String, String> {
            var at = tag.nameEnd
            val end = tag.end - 1
            var attributes: HashMap<String, String>? = null
            while (at < end) {
                while (at < end && (isBlank(source[at]) || source[at] == '/')) at++
                val nameStart = at
                while (at < end && !isBlank(source[at]) && source[at] != '=' && source[at] != '/') at++
                if (at == nameStart) {
                    at++
                    continue
                }
                val name = source.substring(nameStart, at).lowercase()
                while (at < end && isBlank(source[at])) at++
                var value = ""
                if (at < end && source[at] == '=') {
                    at++
                    while (at < end && isBlank(source[at])) at++
                    val quote = if (at < end) source[at] else ' '
                    val valueStart: Int
                    if (quote == '"' || quote == '\'') {
                        valueStart = at + 1
                        at = source.indexOf(quote, valueStart).let { if (it < 0 || it > end) end else it }
                    } else {
                        valueStart = at
                        while (at < end && !isBlank(source[at])) at++
                    }
                    value = ConsoleText.decodeHtml(source.substring(minOf(valueStart, at), at))
                    if (quote == '"' || quote == '\'') at++
                }
                val all = attributes ?: HashMap<String, String>().also { attributes = it }
                // The first one counts, as in browsers.
                if (name !in all) all[name] = value
            }
            return attributes ?: emptyMap()
        }

        private fun isLetter(c: Char): Boolean = c in 'a'..'z' || c in 'A'..'Z'

        private fun isBlank(c: Char): Boolean = c == ' ' || c in '\t'..'\r'
    }
}
