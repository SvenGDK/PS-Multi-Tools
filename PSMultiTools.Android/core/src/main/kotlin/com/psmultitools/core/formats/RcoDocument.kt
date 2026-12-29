package com.psmultitools.core.formats

import com.psmultitools.core.io.FormatException
import com.psmultitools.core.io.MemorySource
import com.psmultitools.core.io.RandomSource
import com.psmultitools.core.io.hasAt
import com.psmultitools.core.io.hex32
import com.psmultitools.core.io.i32le
import com.psmultitools.core.io.readAt
import com.psmultitools.core.io.readUpTo
import com.psmultitools.core.io.toHex
import com.psmultitools.core.io.u32le
import com.psmultitools.core.io.zeroTerminated
import com.psmultitools.core.text.t
import java.math.BigDecimal
import java.math.MathContext
import java.math.RoundingMode

/** Kinds of values in a binary XML document, in the order of their numbers from 1 on. */
enum class RcoValue {
    Number,
    Fraction,
    Text,
    WideText,
    Hash,
    Numbers,
    Fractions,
    File,
    Id,
    IdLink,
    HashId,
    HashIdLink,
}

/** A value of a node. Files have a position in the file area and an empty text. The type is null when it is unknown. */
class RcoAttribute(val name: String, val type: RcoValue?, val text: String, val offset: Long = 0, val size: Long = 0)

/** A node with its values. */
class RcoNode(val name: String, val attributes: List<RcoAttribute>) {
    val children: List<RcoNode> get() = childList
    internal val childList = mutableListOf<RcoNode>()

    /** Text of a value, "" when the node does not have it. */
    operator fun get(attribute: String): String = attributes.firstOrNull { it.name == attribute }?.text.orEmpty()
}

/**
 * The binary form of XML that PS Vita, PS4 and PS5 use for resource containers ("RCOF") and string tables ("RCSF").
 * The header has nine pairs of position and size: tree, ids, hashed ids, text, wide text, hashes, whole numbers, fractions and files.
 */
class RcoDocument private constructor(source: RandomSource) {
    /** All areas without the files, which can be large. */
    private val areas: List<ByteArray>

    /** Start of the area with files. */
    val filesStart: Long
    val filesSize: Long

    init {
        val header = source.readAt(0, HEADER_SIZE)
        val places = List(9) { i ->
            val start = header.u32le(8 + i * 8)
            val size = header.u32le(12 + i * 8)
            if (start > source.size || size > source.size - start) throw damaged()
            start to size
        }
        if (places.take(FILES).sumOf { it.second } > MAX_TABLES) throw FormatException(t("The file is too large."))
        areas = places.take(FILES).map { (start, size) -> source.readAt(start, size.toInt()) }
        filesStart = places[FILES].first
        filesSize = places[FILES].second
    }

    val root: RcoNode = readNodes()

    /**
     * The document as normal XML.
     * @param nameOfFile Text for values that are files.
     */
    fun toXml(nameOfFile: (RcoAttribute) -> String = { "${it.offset}+${it.size}" }): String {
        val text = StringBuilder()
        // The depth of the tree is limited, so the calls inside of calls cannot become too many.
        fun write(node: RcoNode, depth: Int) {
            val name = XmlNames.encode(node.name)
            if (depth > 0) text.append('\n')
            repeat(depth) { text.append("  ") }
            text.append('<').append(name)
            for (item in node.attributes.distinctBy { XmlNames.encode(it.name) }) {
                text.append(' ').append(XmlNames.encode(item.name)).append("=\"")
                XmlNames.appendValue(text, if (item.type == RcoValue.File) nameOfFile(item) else item.text)
                text.append('"')
            }
            if (node.children.isEmpty()) {
                text.append(" />")
                return
            }
            text.append('>')
            node.children.forEach { write(it, depth + 1) }
            text.append('\n')
            repeat(depth) { text.append("  ") }
            text.append("</").append(name).append('>')
        }
        write(root, 0)
        return text.toString()
    }

    private class Place(val node: RcoNode, val next: Long, val child: Long)

    private class Level(val parent: RcoNode, val first: Long, val depth: Int)

    private fun readNodes(): RcoNode {
        val seen = HashSet<Long>()
        val root = readNode(0, seen)
        val open = ArrayDeque(listOf(Level(root.node, root.child, 1)))
        while (open.isNotEmpty()) {
            val level = open.removeLast()
            var position = level.first
            while (position != NONE) {
                val place = readNode(position, seen)
                level.parent.childList += place.node
                if (place.child != NONE) {
                    if (level.depth >= MAX_DEPTH) throw damaged()
                    open.addLast(Level(place.node, place.child, level.depth + 1))
                }
                position = place.next
            }
        }
        return root.node
    }

    private fun readNode(position: Long, seen: MutableSet<Long>): Place {
        val tree = areas[TREE]
        // A node that comes twice would be an endless list.
        if (!seen.add(position) || position > tree.size - NODE_SIZE) throw damaged()
        val at = position.toInt()
        val count = tree.u32le(at + 4)
        if (count > (tree.size - at - NODE_SIZE) / ATTRIBUTE_SIZE) throw damaged()
        val attributes = List(count.toInt()) { i ->
            val item = at + NODE_SIZE + i * ATTRIBUTE_SIZE
            readAttribute(textAt(TEXT, tree.u32le(item)), RcoValue.entries.getOrNull(tree.i32le(item + 4) - 1), tree.i32le(item + 8), tree.i32le(item + 12))
        }
        return Place(RcoNode(textAt(TEXT, tree.u32le(at)), attributes), tree.u32le(at + 16), tree.u32le(at + 20))
    }

    private fun readAttribute(name: String, type: RcoValue?, first: Int, second: Int): RcoAttribute {
        val start = first.toLong() and NONE
        val count = second.toLong() and NONE
        val text = when (type) {
            RcoValue.Number -> first.toString()
            RcoValue.Fraction -> fraction(java.lang.Float.intBitsToFloat(first))
            RcoValue.Text -> textAt(TEXT, start)
            RcoValue.WideText -> part(WIDE_TEXT, start * 2, count).let { String(areas[WIDE_TEXT], it, count.toInt(), Charsets.UTF_16LE) }
            RcoValue.Hash -> part(HASHES, start, count).let { areas[HASHES].toHex(it, count.toInt()) }
            RcoValue.Numbers -> values(NUMBERS, start, count) { it.toString() }
            RcoValue.Fractions -> values(FRACTIONS, start, count) { fraction(java.lang.Float.intBitsToFloat(it)) }
            // Lists of ids start with the position of the node that has the id.
            RcoValue.Id, RcoValue.IdLink -> textAt(IDS, start + 4)
            RcoValue.HashId, RcoValue.HashIdLink -> part(HASHED_IDS, start + 4, 4).let { hex32(areas[HASHED_IDS].i32le(it)) }
            RcoValue.File -> {
                if (start > filesSize || count > filesSize - start) throw damaged()
                return RcoAttribute(name, type, "", start, count)
            }
            null -> ""
        }
        return RcoAttribute(name, type, text)
    }

    private fun values(area: Int, first: Long, count: Long, format: (Int) -> String): String {
        val start = part(area, first * 4, count * 4)
        return (0 until count.toInt()).joinToString(",") { format(areas[area].i32le(start + it * 4)) }
    }

    /** Checks that a part is inside of an area and returns its start. */
    private fun part(area: Int, offset: Long, size: Long): Int {
        if (offset + size > areas[area].size) throw damaged()
        return offset.toInt()
    }

    private fun textAt(area: Int, offset: Long): String {
        val data = areas[area]
        if (offset >= data.size) throw damaged()
        return data.zeroTerminated(offset.toInt(), data.size)
    }

    companion object {
        private const val HEADER_SIZE = 0x50
        private const val NODE_SIZE = 28
        private const val ATTRIBUTE_SIZE = 16
        private const val MAX_DEPTH = 100
        private const val NONE = 0xFFFFFFFFL
        private const val MAX_TABLES = 128L shl 20

        // The areas in the order of the header.
        private const val TREE = 0
        private const val IDS = 1
        private const val HASHED_IDS = 2
        private const val TEXT = 3
        private const val WIDE_TEXT = 4
        private const val HASHES = 5
        private const val NUMBERS = 6
        private const val FRACTIONS = 7
        private const val FILES = 8

        fun isDocument(data: ByteArray): Boolean = data.size >= HEADER_SIZE && (data.hasAt(0, "RCOF") || data.hasAt(0, "RCSF"))

        fun parse(data: ByteArray): RcoDocument = parse(MemorySource(data))

        fun parse(source: RandomSource): RcoDocument {
            if (!isDocument(source.readUpTo(0, HEADER_SIZE))) throw FormatException(t("This is not a PS Vita, PS4 or PS5 resource file."))
            return RcoDocument(source)
        }

        private fun damaged() = FormatException(t("The resource file is damaged. It points outside of the file."))

        /** A fraction with as few digits as it needs, such as 0.5, 12 or 1E-05. The desktop version writes the same texts. */
        internal fun fraction(value: Float): String {
            if (value.isNaN()) return "NaN"
            if (value.isInfinite()) return if (value > 0) "Infinity" else "-Infinity"
            val sign = if (java.lang.Float.floatToRawIntBits(value) < 0) "-" else ""
            if (value == 0f) return sign + "0"
            val exact = BigDecimal(Math.abs(value).toDouble())
            val short = (1..9).firstNotNullOf { digits -> exact.round(MathContext(digits, RoundingMode.HALF_EVEN)).takeIf { digits == 9 || it.toFloat() == Math.abs(value) } }.stripTrailingZeros()
            val digits = short.unscaledValue().toString()
            // Place of the point, counted from the first digit.
            val point = digits.length - short.scale()
            if (point > maxOf(digits.length, 9) || point < -3) {
                val rest = if (digits.length > 1) "." + digits.substring(1) else ""
                return "$sign${digits[0]}${rest}E${if (point > 0) "+" else "-"}${Math.abs(point - 1).toString().padStart(2, '0')}"
            }
            return sign + short.toPlainString()
        }
    }
}

/** Names and values in XML. */
internal object XmlNames {
    private val escaped = Regex("_[xX]([0-9a-fA-F]{4}|[0-9a-fA-F]{8})_")

    /** A name that XML allows: every sign that is no Latin letter becomes its number, a space for example "_x0020_". */
    fun encode(name: String): String {
        if (name.isEmpty()) return "_"
        if (name.indices.all { isNamePart(name[it], it == 0) } && !name.contains("_x", ignoreCase = true)) return name
        // Names that look like an encoded sign are encoded, too.
        val starts = escaped.findAll(name).mapTo(HashSet()) { it.range.first }
        val text = StringBuilder()
        var i = 0
        while (i < name.length) {
            val c = name[i]
            if (isNamePart(c, i == 0) && i !in starts) {
                text.append(c)
            } else if (c.isHighSurrogate() && i + 1 < name.length && name[i + 1].isLowSurrogate()) {
                text.append("_x").append(name.codePointAt(i).toString(16).uppercase().padStart(8, '0')).append('_')
                i++
            } else {
                text.append("_x").append(c.code.toString(16).uppercase().padStart(4, '0')).append('_')
            }
            i++
        }
        return text.toString()
    }

    private fun isNamePart(c: Char, isFirst: Boolean): Boolean = when (c) {
        in 'a'..'z', in 'A'..'Z', '_', in '\u00C0'..'\u00D6', in '\u00D8'..'\u00F6', in '\u00F8'..'\u00FF' -> true
        in '0'..'9', '-', '.', '\u00B7' -> !isFirst
        else -> false
    }

    /** Adds the value of an attribute. Signs that XML does not know become a question mark in a box. */
    fun appendValue(text: StringBuilder, value: String) {
        val hasUnknown = value.any { !isKnown(it) && !it.isSurrogate() }
        for (c in value) {
            when {
                c == '&' -> text.append("&amp;")
                c == '<' -> text.append("&lt;")
                c == '>' -> text.append("&gt;")
                c == '"' -> text.append("&quot;")
                c == '\t' -> text.append("&#x9;")
                c == '\n' -> text.append("&#xA;")
                c == '\r' -> text.append("&#xD;")
                hasUnknown && !isKnown(c) -> text.append('\uFFFD')
                else -> text.append(c)
            }
        }
    }

    private fun isKnown(c: Char): Boolean = c in ' '..'\uD7FF' || c in '\uE000'..'\uFFFD' || c == '\t' || c == '\n' || c == '\r'
}
