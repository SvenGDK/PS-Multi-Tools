package com.psmultitools.core.builder

import java.io.OutputStream

/** Writes XML with an indentation of two blanks, element by element, so a long list does not have to be in memory. */
internal class XmlOutput(stream: OutputStream) {
    private val writer = stream.writer(Charsets.UTF_8).buffered(1 shl 16)
    private var depth = 0

    init {
        writer.write("<?xml version=\"1.0\" encoding=\"utf-8\"?>\n")
    }

    /** An element with a text. Attributes are names and values, one after the other. */
    fun text(name: String, value: Any, vararg attributes: Any) {
        start(name, attributes)
        writer.write(">")
        writeText(value.toString(), false)
        writer.write("</$name>\n")
    }

    /** An element without content. */
    fun empty(name: String, vararg attributes: Any) {
        start(name, attributes)
        writer.write("/>\n")
    }

    /** An element with other elements. It has at least one. */
    inline fun group(name: String, vararg attributes: Any, content: () -> Unit) {
        open(name, attributes)
        content()
        close(name)
    }

    fun open(name: String, attributes: Array<out Any>) {
        start(name, attributes)
        writer.write(">\n")
        depth++
    }

    fun close(name: String) {
        depth--
        writer.write("${indentation()}</$name>\n")
    }

    /** Writes everything that is still in memory. The stream stays open. */
    fun finish() = writer.flush()

    private fun start(name: String, attributes: Array<out Any>) {
        writer.write("${indentation()}<$name")
        for (i in attributes.indices step 2) {
            writer.write(" ${attributes[i]}=\"")
            writeText(attributes[i + 1].toString(), true)
            writer.write("\"")
        }
    }

    private fun indentation() = "  ".repeat(depth)

    /** Characters that XML does not allow are left out. */
    private fun writeText(text: String, isAttribute: Boolean) {
        var i = 0
        while (i < text.length) {
            val c = text[i++]
            when {
                c == '&' -> writer.write("&amp;")
                c == '<' -> writer.write("&lt;")
                c == '>' -> writer.write("&gt;")
                c == '"' && isAttribute -> writer.write("&quot;")
                c == '\t' -> writer.write(if (isAttribute) "&#x9;" else "\t")
                c == '\n' -> writer.write(if (isAttribute) "&#xA;" else "\n")
                c == '\r' -> {
                    if (isAttribute) writer.write("&#xD;")
                    // Both signs together are one line break.
                    else if (text.getOrNull(i) != '\n') writer.write("\n")
                }
                c < ' ' || c >= '\uFFFE' -> {}
                c.isSurrogate() -> {
                    if (c.isHighSurrogate() && text.getOrNull(i)?.isLowSurrogate() == true) {
                        writer.write(c.code)
                        writer.write(text[i++].code)
                    } else writer.write('\uFFFD'.code)
                }
                else -> writer.write(c.code)
            }
        }
    }
}
