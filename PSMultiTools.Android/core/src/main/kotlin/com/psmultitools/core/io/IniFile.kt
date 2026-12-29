package com.psmultitools.core.io

/** A small INI reader and writer that keeps comments, order and unknown lines. When a key appears twice, the last value counts. */
class IniFile private constructor(private val lines: MutableList<String>, private val separator: String) {
    /** [separator] is written between key and value: "key=value" or "key = value". */
    constructor(separator: String = "=") : this(ArrayList(), separator)

    val sections: List<String> get() = lines.mapNotNull { sectionOf(it) }.distinctBy { it.lowercase() }

    operator fun get(section: String, key: String): String? = indexOf(section, key).let { if (it >= 0) valueOf(lines[it]) else null }

    /** Changes a value or adds it at the end of its section. Null removes the line. */
    operator fun set(section: String, key: String, value: String?) {
        val index = indexOf(section, key)
        if (value == null) {
            if (index >= 0) lines.removeAt(index)
            return
        }
        val line = key + separator + value
        if (index >= 0) {
            lines[index] = line
            return
        }
        var insert = -1
        var current = ""
        lines.forEachIndexed { i, text ->
            current = sectionOf(text) ?: current
            if (current.equals(section, ignoreCase = true) && text.isNotBlank()) insert = i + 1
        }
        if (insert < 0) {
            if (section.isNotEmpty()) {
                if (lines.isNotEmpty() && lines.last().isNotBlank()) lines += ""
                lines += "[$section]"
            }
            insert = lines.size
        }
        lines.add(insert, line)
    }

    /** All keys and values of a section in file order. */
    fun entries(section: String): List<Pair<String, String>> {
        var current = ""
        val entries = ArrayList<Pair<String, String>>()
        for (line in lines) {
            val name = sectionOf(line)
            if (name != null) current = name
            else if (current.equals(section, ignoreCase = true)) keyOf(line)?.let { entries += it to valueOf(line) }
        }
        return entries
    }

    override fun toString(): String = lines.joinToString("") { it + "\n" }

    private fun indexOf(section: String, key: String): Int {
        var found = -1
        var current = ""
        lines.forEachIndexed { i, line ->
            val name = sectionOf(line)
            if (name != null) current = name
            else if (current.equals(section, ignoreCase = true) && keyOf(line).equals(key, ignoreCase = true)) found = i
        }
        return found
    }

    companion object {
        fun parse(text: String, separator: String = "="): IniFile {
            val lines = text.split("\r\n", "\n", "\r").toMutableList()
            if (lines.last().isEmpty()) lines.removeAt(lines.size - 1)
            return IniFile(lines, separator)
        }

        private fun sectionOf(line: String): String? = line.trim().let { if (it.length > 2 && it.startsWith('[') && it.endsWith(']')) it.substring(1, it.length - 1).trim() else null }

        private fun keyOf(line: String): String? {
            val text = line.trimStart()
            val equals = text.indexOf('=')
            return if (equals <= 0 || text[0] == ';' || text[0] == '#') null else text.substring(0, equals).trim()
        }

        private fun valueOf(line: String): String = line.substring(line.indexOf('=') + 1).trim()
    }
}
