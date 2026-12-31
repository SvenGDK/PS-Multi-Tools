package com.psmultitools.core.media

import com.psmultitools.core.io.putI32le
import java.io.ByteArrayOutputStream

/** Writes small resource files as the consoles use them. */
internal object SampleRco {
    /**
     * A part of the tree.
     * @property values Names with a text, a number, a file (bytes) or, for the name "id", an id.
     */
    class Node(val name: String, val values: List<Pair<String, Any>>, vararg val children: Node)

    private const val NONE = -1
    private const val HEADER_SIZE = 0x50

    fun build(root: Node): ByteArray {
        val areas = List(9) { ByteArrayOutputStream() }
        var tree = ByteArray(0)

        fun number(value: Int) = ByteArray(4).also { it.putI32le(0, value) }

        fun add(area: Int, data: ByteArray): Int = areas[area].run {
            while (area != 3 && size() % 4 != 0) write(0)
            size().also { write(data) }
        }

        fun text(text: String): Int = add(3, "$text\u0000".toByteArray())

        fun write(node: Node, parent: Int, previous: Int): Int {
            val at = tree.size
            for (value in listOf(text(node.name), node.values.size, parent, previous, NONE, NONE, NONE)) tree += number(value)
            for ((name, value) in node.values) {
                val (type, first, second) = when (value) {
                    is Int -> Triple(1, value, 0)
                    is ByteArray -> Triple(8, add(8, value), value.size)
                    else -> if (name == "id") Triple(9, add(1, number(at) + "$value\u0000".toByteArray()), 0) else Triple(3, text("$value"), "$value".length)
                }
                for (part in listOf(text(name), type, first, second)) tree += number(part)
            }
            var last = NONE
            for (child in node.children) {
                val next = write(child, at, last)
                tree.putI32le(if (last == NONE) at + 20 else last + 16, next)
                last = next
            }
            tree.putI32le(at + 24, last)
            return at
        }

        write(root, NONE, NONE)
        areas[0].write(tree)
        val head = ByteArrayOutputStream()
        head.write("RCOF".toByteArray() + byteArrayOf(0x10, 1, 0, 0))
        val content = ByteArrayOutputStream()
        for (area in areas) {
            head.write(number(HEADER_SIZE + content.size()) + number(area.size()))
            content.write(area.toByteArray())
            while (content.size() % 16 != 0) content.write(0)
        }
        return head.toByteArray() + content.toByteArray()
    }
}
