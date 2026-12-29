package com.psmultitools.core.json

import com.psmultitools.core.io.UserException
import com.psmultitools.core.text.t

/**
 * A value of a JSON text: [JsonGroup], [JsonList] or [JsonValue]. The tree can be changed. Values from a file remember how they were written there,
 * for example 1.0 or "\u00e9".
 */
sealed class JsonNode {
    /** A text or number as text, "" for lists, groups and null. */
    open val asText: String get() = ""

    /** The value as JSON on several lines, for a field that shows it. */
    fun toReadableText(): String = StringBuilder().also { writeReadable(it, this, 0) }.toString()

    companion object {
        /** Reads one value. Comments and commas at the end are refused. Fails with a [com.psmultitools.core.io.FormatException] that names the place. */
        fun parse(text: String): JsonNode = JsonParser(text).parse().root

        private fun writeReadable(text: StringBuilder, node: JsonNode, depth: Int) {
            when (node) {
                is JsonValue -> text.append(node.json)
                is JsonGroup -> {
                    text.append('{')
                    node.entries.forEachIndexed { i, (name, value) ->
                        startLine(text, i, depth + 1)
                        JsonValue.quote(text, name)
                        text.append(": ")
                        writeReadable(text, value, depth + 1)
                    }
                    endGroup(text, node.size, depth, '}')
                }
                is JsonList -> {
                    text.append('[')
                    node.items.forEachIndexed { i, value ->
                        startLine(text, i, depth + 1)
                        writeReadable(text, value, depth + 1)
                    }
                    endGroup(text, node.items.size, depth, ']')
                }
            }
        }

        private fun startLine(text: StringBuilder, index: Int, depth: Int) {
            text.append(if (index > 0) ",\n" else "\n")
            repeat(depth) { text.append("  ") }
        }

        private fun endGroup(text: StringBuilder, count: Int, depth: Int, close: Char) {
            if (count > 0) {
                text.append('\n')
                repeat(depth) { text.append("  ") }
            }
            text.append(close)
        }
    }
}

/** A text, a number, true, false or null. [json] is the value as it stands in the file. */
class JsonValue private constructor(val json: String, val kind: Kind) : JsonNode() {
    enum class Kind { Text, Number, Switch, Null }

    override val asText: String by lazy(LazyThreadSafetyMode.PUBLICATION) {
        when (kind) {
            Kind.Text -> decode(json, 1, json.length - 1).let { if (hasHalfCharacter(it)) json.trim('"') else it }
            Kind.Null -> ""
            else -> json
        }
    }

    /** The value when it is a whole number. */
    val asNumber: Long? get() = if (kind == Kind.Number) json.toLongOrNull() else null

    val isOn: Boolean get() = json == "true"

    /** Compares two values by their content: "a" and "\u0061" are the same text. */
    fun isSameAs(other: JsonValue): Boolean = kind == other.kind && (json == other.json || kind == Kind.Text && asText == other.asText)

    override fun toString(): String = json

    companion object {
        private const val HEX = "0123456789abcdef"

        fun of(text: String): JsonValue = JsonValue(StringBuilder(text.length + 2).also { quote(it, text) }.toString(), Kind.Text)

        fun of(number: Long): JsonValue = JsonValue(number.toString(), Kind.Number)

        fun of(isOn: Boolean): JsonValue = JsonValue(isOn.toString(), Kind.Switch)

        /** The value null. */
        fun ofNothing(): JsonValue = JsonValue("null", Kind.Null)

        internal fun ofFile(json: String, kind: Kind): JsonValue = JsonValue(json, kind)

        /** Adds a text with quotes. Letters of all languages stay as they are. */
        internal fun quote(target: StringBuilder, value: String) {
            target.append('"')
            var i = 0
            while (i < value.length) {
                val c = value[i]
                when {
                    c == '"' || c == '\\' -> target.append('\\').append(c)
                    c == '\n' -> target.append("\\n")
                    c == '\r' -> target.append("\\r")
                    c == '\t' -> target.append("\\t")
                    c.isHighSurrogate() && i + 1 < value.length && value[i + 1].isLowSurrogate() -> target.append(c).append(value[++i])
                    c < ' ' || c in '\u007F'..'\u009F' || c.isSurrogate() -> {
                        target.append("\\u")
                        for (shift in 12 downTo 0 step 4) target.append(HEX[c.code shr shift and 15])
                    }
                    else -> target.append(c)
                }
                i++
            }
            target.append('"')
        }

        /** The letters between two places of a JSON text, whose escapes are valid. */
        internal fun decode(json: String, start: Int, end: Int): String {
            var i = json.indexOf('\\', start)
            if (i < 0 || i >= end) return json.substring(start, end)
            val text = StringBuilder(end - start).append(json, start, i)
            while (i < end) {
                val c = json[i++]
                if (c != '\\') {
                    text.append(c)
                    continue
                }
                when (val sign = json[i++]) {
                    'b' -> text.append('\b')
                    'f' -> text.append('\u000C')
                    'n' -> text.append('\n')
                    'r' -> text.append('\r')
                    't' -> text.append('\t')
                    'u' -> {
                        text.append(json.substring(i, i + 4).toInt(16).toChar())
                        i += 4
                    }
                    else -> text.append(sign)
                }
            }
            return text.toString()
        }

        /** Half of a pair such as "\ud83d" is valid JSON, but no valid text. */
        internal fun hasHalfCharacter(text: String): Boolean {
            var i = 0
            while (i < text.length) {
                val c = text[i++]
                if (!c.isSurrogate()) continue
                if (c.isLowSurrogate() || i >= text.length || !text[i].isLowSurrogate()) return true
                i++
            }
            return false
        }
    }
}

/** A list. */
class JsonList(items: Collection<JsonNode> = emptyList()) : JsonNode() {
    val items: MutableList<JsonNode> = ArrayList(items)
}

/** Values with names in a fixed order. The functions with a path take one name after the other, for example "pubtools", "toolVersion". */
class JsonGroup : JsonNode() {
    private val order = ArrayList<String>()
    private val values = HashMap<String, JsonNode>()

    val size: Int get() = order.size

    val names: List<String> get() = order

    /** A copy of names and values, so the group can be changed while it is read. */
    val entries: List<Pair<String, JsonNode>> get() = order.map { it to values.getValue(it) }

    operator fun get(name: String): JsonNode? = values[name]

    operator fun contains(name: String): Boolean = name in values

    /** An existing name keeps its place, a new one comes last. */
    operator fun set(name: String, value: JsonNode) {
        if (values.put(name, value) == null) order.add(name)
    }

    fun remove(name: String): Boolean {
        if (values.remove(name) == null) return false
        order.remove(name)
        return true
    }

    fun find(path: List<String>): JsonNode? {
        var node: JsonNode = this
        for (part in path) node = (node as? JsonGroup)?.get(part) ?: return null
        return node
    }

    fun find(vararg path: String): JsonNode? = find(path.asList())

    /** True when the name exists, also when its value is null. */
    fun has(path: List<String>): Boolean = find(path) != null

    fun has(vararg path: String): Boolean = has(path.asList())

    /** The text of a value, "" when it is missing or no text or number. */
    fun text(path: List<String>): String = find(path)?.asText.orEmpty()

    fun text(vararg path: String): String = text(path.asList())

    /** The value of a whole number, null when it is missing or something else. */
    fun number(vararg path: String): Long? = (find(path.asList()) as? JsonValue)?.asNumber

    /** Sets a value. An existing name keeps its place. A new one is sorted in when the other names are sorted, as in the files of the PS5, else it comes last. */
    fun put(path: List<String>, value: JsonNode) {
        var group = this
        for (i in 0 until path.size - 1) {
            val child = group[path[i]] ?: JsonGroup().also { group.insert(path[i], it) }
            group = child as? JsonGroup ?: throw holdsSingleValue(path.subList(0, i + 1))
        }
        if (path.last() in group) group[path.last()] = value else group.insert(path.last(), value)
    }

    /** Removes a value and the groups around it that are empty then. */
    fun take(path: List<String>): Boolean {
        val parent = path.dropLast(1)
        val group = find(parent) as? JsonGroup ?: return false
        if (!group.remove(path.last())) return false
        if (group.size == 0 && parent.isNotEmpty()) take(parent)
        return true
    }

    private fun insert(name: String, value: JsonNode) {
        val isSorted = (1 until order.size).all { order[it - 1] <= order[it] }
        if (isSorted) order.add(order.count { it < name }, name) else order.add(name)
        values[name] = value
    }

    companion object {
        internal fun holdsSingleValue(path: List<String>) = UserException(t("\"{0}\" holds a single value in this file. Remove it first.", path.joinToString(".")))
    }
}
