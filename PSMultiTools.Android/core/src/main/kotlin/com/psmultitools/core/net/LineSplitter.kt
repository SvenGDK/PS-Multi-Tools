package com.psmultitools.core.net

import java.io.ByteArrayOutputStream

/** Makes complete lines of text that arrives in blocks, so letters and words that are cut in two stay whole. A line never gets longer than [maxLength] bytes. */
internal class LineSplitter(private val maxLength: Int = 16 shl 10) {
    private val rest = ByteArrayOutputStream()

    /** True while the last line has no end yet. */
    val hasRest: Boolean get() = rest.size() > 0

    fun add(data: ByteArray, count: Int): List<String> {
        val lines = ArrayList<String>()
        var start = 0
        while (start < count) {
            var end = start
            val limit = minOf(count, start + maxLength - rest.size())
            while (end < limit && data[end] != LINE_END) end++
            rest.write(data, start, end - start)
            if (end < count && data[end] == LINE_END) {
                lines += takeRest()
                end++
            } else if (rest.size() >= maxLength) lines += takeRest()
            start = end
        }
        return lines
    }

    /** The unfinished line. */
    fun takeRest(): String = rest.toString("UTF-8").trimEnd('\r').replace("\u0000", "").also { rest.reset() }

    private companion object {
        const val LINE_END = '\n'.code.toByte()
    }
}
