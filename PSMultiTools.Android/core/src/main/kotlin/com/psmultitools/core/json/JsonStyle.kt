package com.psmultitools.core.json

import java.util.IdentityHashMap

/** How a JSON text is laid out. It is learned from the file, so a saved file differs only in the changed values. */
internal class JsonStyle {
    /** How one group or list was written. */
    private class Layout {
        var isBroken = false
        var isPadded = false
        var hasItems = false
    }

    private val known = IdentityHashMap<JsonNode, Layout>()
    private var before = ""
    private var after = ""
    private var indent: String? = null
    private var newLine: String? = null
    private var colon: String? = null
    private var comma: String? = null

    /** Looks at the gaps between the tokens while a text is read. */
    class Learner(private val text: String) {
        private val style = JsonStyle()
        private val open = ArrayDeque<Layout>()
        private var end = 0
        private var isAfterName = false
        private var isFirst = false

        fun read(reader: JsonReader) {
            val gap = text.substring(end, reader.start)
            val closes = reader.token == JsonToken.GroupEnd || reader.token == JsonToken.ListEnd
            val layout = open.lastOrNull()
            if (layout == null) style.before = gap else learn(gap, layout, closes)
            if (closes) open.removeLast()
            isFirst = false
            isAfterName = reader.token == JsonToken.Name
            end = reader.end
        }

        private fun learn(gap: String, layout: Layout, closes: Boolean) {
            val line = gap.lastIndexOf('\n')
            // Comments are not valid JSON, so they must not get into the style.
            val hasComment = '/' in gap
            when {
                line >= 0 -> {
                    if (style.newLine == null) style.newLine = if (line > 0 && gap[line - 1] == '\r') "\r\n" else "\n"
                    if (!isAfterName) layout.isBroken = true
                    if (open.size == 1 && !closes && !isAfterName && style.indent == null) style.indent = gap.substring(line + 1).takeWhile { it == ' ' || it == '\t' }
                }
                isAfterName -> if (style.colon == null && !hasComment) style.colon = gap
                isFirst -> layout.isPadded = gap.isNotEmpty()
                !closes && !hasComment -> if (style.comma == null) style.comma = gap
            }
            if (!closes && !isAfterName) layout.hasItems = true
        }

        /** Tells the node of the token that was read last, when it is a group or list. */
        fun open(node: JsonNode) {
            open.addLast(Layout().also { style.known[node] = it })
            isFirst = true
        }

        fun finish(): JsonStyle {
            style.after = text.substring(end)
            if ('/' in style.before) style.before = ""
            if ('/' in style.after) style.after = style.newLine.orEmpty()
            return style
        }
    }

    fun write(root: JsonGroup): String {
        val text = StringBuilder(before)
        write(text, root, 0, isBroken = true)
        return text.append(after).toString()
    }

    private fun write(text: StringBuilder, node: JsonNode, depth: Int, isBroken: Boolean) {
        when (node) {
            is JsonValue -> text.append(node.json)
            is JsonGroup -> {
                val entries = node.entries
                writeItems(text, node, '{', '}', entries.size, depth, isBroken) { i, isBrokenHere ->
                    JsonValue.quote(text, entries[i].first)
                    text.append(colon ?: ": ")
                    write(text, entries[i].second, depth + 1, isBrokenHere)
                }
            }
            is JsonList -> writeItems(text, node, '[', ']', node.items.size, depth, isBroken) { i, isBrokenHere -> write(text, node.items[i], depth + 1, isBrokenHere) }
        }
    }

    private inline fun writeItems(text: StringBuilder, node: JsonNode, open: Char, close: Char, count: Int, depth: Int, parentIsBroken: Boolean, writeItem: (Int, Boolean) -> Unit) {
        val layout = known[node]
        // An empty group has no layout that would fit for new values.
        val isBroken = if (layout != null && layout.hasItems) layout.isBroken else parentIsBroken
        val isPadded = layout != null && layout.isPadded
        text.append(open)
        if (count == 0) {
            if (layout != null && !layout.hasItems) {
                if (layout.isBroken) startLine(text, depth) else if (isPadded) text.append(' ')
            }
            text.append(close)
            return
        }
        for (i in 0 until count) {
            if (i > 0) text.append(if (isBroken) "," else comma ?: ", ")
            if (isBroken) startLine(text, depth + 1) else if (i == 0 && isPadded) text.append(' ')
            writeItem(i, isBroken)
        }
        if (isBroken) startLine(text, depth) else if (isPadded) text.append(' ')
        text.append(close)
    }

    private fun startLine(text: StringBuilder, depth: Int) {
        text.append(newLine ?: "\n")
        repeat(depth) { text.append(indent ?: "  ") }
    }
}
