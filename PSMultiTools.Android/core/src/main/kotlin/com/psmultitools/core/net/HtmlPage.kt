package com.psmultitools.core.net

/** An element of a web page with its content. */
internal class HtmlElement(val name: String, private val attributes: Map<String, String>) {
    /** Elements and texts in the order of the page. */
    private val content = ArrayList<Any>()

    val elements: List<HtmlElement> get() = content.filterIsInstance<HtmlElement>()

    /** The complete text, also the one of the elements inside. */
    val text: String get() = StringBuilder().also { collect(this, it) }.toString()

    /** The complete text without the one of an element directly inside. */
    fun textWithout(child: HtmlElement): String = StringBuilder().also { target -> content.forEach { if (it !== child) collect(it, target) } }.toString()

    /** Only the text that is not inside of another element. */
    val ownText: String get() = content.filterIsInstance<String>().joinToString("")

    /** Value of an attribute, "" when it is missing. */
    fun attribute(name: String): String = attributes[name].orEmpty()

    /** All elements inside with this name, in the order of the page. */
    fun all(name: String): Sequence<HtmlElement> = sequence {
        for (element in elements) {
            if (element.name == name) yield(element)
            yieldAll(element.all(name))
        }
    }

    internal fun add(part: Any) {
        content += part
    }

    private fun collect(part: Any, target: StringBuilder) {
        if (part is HtmlElement) part.content.forEach { collect(it, target) } else target.append(part)
    }
}

/** Reads web pages as far as it is needed to find single values. It never fails, because few pages are free of errors. */
internal object HtmlPage {
    /** Elements deeper than this are read as if they were next to each other. */
    private const val MAX_DEPTH = 200
    private val withoutContent = setOf("area", "base", "br", "col", "embed", "hr", "img", "input", "link", "meta", "source", "track", "wbr")
    private val programs = setOf("script", "style")
    private val lists = setOf("ul", "ol", "menu")

    /** Returns an element that contains the whole page. */
    fun parse(html: String): HtmlElement {
        val root = HtmlElement("", emptyMap())
        val open = ArrayList<HtmlElement>().apply { add(root) }
        var i = 0
        while (i < html.length) {
            val start = html.indexOf('<', i)
            if (start < 0) {
                open.last().add(ConsoleText.decodeHtml(html.substring(i)))
                break
            }
            if (start > i) open.last().add(ConsoleText.decodeHtml(html.substring(i, start)))
            val next = html.getOrNull(start + 1)
            i = when {
                html.startsWith("<!--", start) -> after(html, "-->", start + 4)
                next == '!' || next == '?' -> after(html, ">", start)
                next == '/' -> {
                    val end = after(html, ">", start)
                    close(open, html.substring(start + 2, end).trimEnd('>').trim().lowercase())
                    end
                }
                next != null && isLetter(next) -> readElement(html, start, open)
                else -> {
                    open.last().add("<")
                    start + 1
                }
            }
        }
        return root
    }

    /** Reads a start tag and returns the position behind it. */
    private fun readElement(html: String, start: Int, open: MutableList<HtmlElement>): Int {
        var i = start + 1
        while (i < html.length && !html[i].isWhitespace() && html[i] != '>' && html[i] != '/') i++
        val name = html.substring(start + 1, i).lowercase()
        val attributes = HashMap<String, String>()
        var isClosed = false
        while (i < html.length && html[i] != '>') {
            if (html[i].isWhitespace() || html[i] == '/') {
                isClosed = html[i] == '/'
                i++
                continue
            }
            isClosed = false
            val from = i
            do i++ while (i < html.length && !html[i].isWhitespace() && html[i] !in "=>/")
            val key = html.substring(from, i).lowercase()
            while (i < html.length && html[i].isWhitespace()) i++
            if (i >= html.length || html[i] != '=') {
                if (key !in attributes) attributes[key] = ""
                continue
            }
            i++
            while (i < html.length && html[i].isWhitespace()) i++
            val quote = html.getOrNull(i)
            val value: String
            if (quote == '"' || quote == '\'') {
                val end = html.indexOf(quote, i + 1).let { if (it < 0) html.length else it }
                value = html.substring(i + 1, end)
                i = minOf(end + 1, html.length)
            } else {
                val first = i
                while (i < html.length && !html[i].isWhitespace() && html[i] != '>') i++
                value = html.substring(first, i)
            }
            if (key !in attributes) attributes[key] = ConsoleText.decodeHtml(value)
        }
        i = minOf(i + 1, html.length)

        // An entry of a list ends where the next one starts, also without an end tag.
        if (name == "li") open.indexOfLast { it.name == "li" || it.name in lists }.let { if (it > 0 && open[it].name == "li") open.subList(it, open.size).clear() }
        val element = HtmlElement(name, attributes)
        open.last().add(element)
        if (name in programs) {
            val end = html.indexOf("</$name", i, ignoreCase = true)
            return if (end < 0) html.length else after(html, ">", end)
        }
        if (!isClosed && name !in withoutContent && open.size < MAX_DEPTH) open += element
        return i
    }

    /** Ends an element and everything inside of it. An end tag without a start has no meaning. */
    private fun close(open: MutableList<HtmlElement>, name: String) {
        val index = open.indexOfLast { it.name == name }
        if (index > 0) open.subList(index, open.size).clear()
    }

    private fun after(html: String, text: String, from: Int): Int = html.indexOf(text, from).let { if (it < 0) html.length else it + text.length }

    private fun isLetter(c: Char) = c in 'a'..'z' || c in 'A'..'Z'
}
