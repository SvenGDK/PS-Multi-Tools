package com.psmultitools.core.packages

import com.psmultitools.core.io.FormatException
import com.psmultitools.core.io.quietly
import com.psmultitools.core.text.Texts
import com.psmultitools.core.text.t
import org.xml.sax.Attributes
import org.xml.sax.InputSource
import org.xml.sax.SAXException
import org.xml.sax.SAXParseException
import org.xml.sax.helpers.DefaultHandler
import java.io.IOException
import java.io.StringReader
import javax.xml.parsers.SAXParserFactory

/** An element while its content is read. [name] includes a prefix in front of a colon, [parent] is the element around it. */
internal class XmlElement(val name: String, val parent: XmlElement?, private val attributes: Map<String, String>) {
    /** Set it at the start of an element whose text is needed. */
    var keepsText: Boolean = parent?.keepsText ?: false

    /** The text with the one of all elements inside. Complete at the end of the element. */
    val text = StringBuilder()

    var hasElements = false

    /** Number of elements from the root to this one. */
    val level: Int = (parent?.level ?: 0) + 1

    fun attribute(name: String): String = attributes[name].orEmpty()

    /** True when the element is at this place below the root of the document. */
    fun isAt(vararg path: String): Boolean {
        var element: XmlElement? = this
        for (i in path.indices.reversed()) {
            if (element?.name != path[i]) return false
            element = element.parent
        }
        return element != null && element.parent == null
    }
}

/**
 * Reads XML element by element, because the lists of large packages do not fit into the memory of a phone as a tree.
 * Parts outside of the text are never loaded.
 */
internal object XmlText {
    /** No real file has so many elements inside of each other. */
    private const val MOST_LEVELS = 200

    /**
     * Fails with the text [problem] for damaged XML.
     * @param start Gets an element with its attributes.
     * @param end Gets an element with its text.
     */
    fun read(text: String, problem: () -> String, start: (XmlElement) -> Unit = {}, end: (XmlElement) -> Unit = {}) {
        if ("<!DOCTYPE" in text) throw FormatException(problem())
        try {
            val factory = SAXParserFactory.newInstance()
            // Android takes the prefixes away from the names unless it is told not to. Java keeps them.
            factory.isNamespaceAware = false
            quietly { factory.setFeature("http://xml.org/sax/features/external-general-entities", false) }
            quietly { factory.setFeature("http://xml.org/sax/features/external-parameter-entities", false) }
            factory.newSAXParser().parse(InputSource(StringReader(text)), Handler(start, end))
        } catch (error: SAXParseException) {
            throw FormatException(Texts.sentences(problem(), if (error.lineNumber > 0) t("Check line {0}.", error.lineNumber) else null), error)
        } catch (error: SAXException) {
            throw FormatException(problem(), error)
        } catch (error: IOException) {
            throw FormatException(problem(), error)
        }
    }

    private class Handler(private val start: (XmlElement) -> Unit, private val end: (XmlElement) -> Unit) : DefaultHandler() {
        private var current: XmlElement? = null

        override fun startElement(uri: String?, localName: String?, qualifiedName: String, attributes: Attributes) {
            current?.hasElements = true
            val element = XmlElement(qualifiedName, current, (0 until attributes.length).associate { attributes.getQName(it) to attributes.getValue(it) })
            if (element.level > MOST_LEVELS) throw SAXException()
            current = element
            start(element)
        }

        override fun characters(text: CharArray, offset: Int, count: Int) {
            current?.takeIf { it.keepsText }?.text?.append(text, offset, count)
        }

        override fun endElement(uri: String?, localName: String?, qualifiedName: String?) {
            val element = current ?: return
            end(element)
            current = element.parent
            element.parent?.takeIf { it.keepsText }?.text?.append(element.text)
        }

        override fun resolveEntity(publicId: String?, systemId: String?): InputSource = InputSource(StringReader(""))

        override fun fatalError(error: SAXParseException) = throw error
    }
}
