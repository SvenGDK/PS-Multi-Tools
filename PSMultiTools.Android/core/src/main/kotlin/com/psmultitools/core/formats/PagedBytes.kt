package com.psmultitools.core.formats

import com.psmultitools.core.io.RandomSource
import com.psmultitools.core.io.i64le

/** Looks at any place of a large file. The parts that were used last stay in memory, so small jumps cost nothing. */
internal class PagedBytes(private val source: RandomSource) {
    val size: Long = source.size
    private val pages = arrayOfNulls<ByteArray>(PAGES)
    private val numbers = LongArray(PAGES) { -1 }

    /** The part with a position. The position in it is `position and MASK`. Bytes behind the end of the file are zero. */
    fun page(position: Long): ByteArray {
        val number = position ushr BITS
        val slot = number.toInt() and (PAGES - 1)
        if (numbers[slot] != number) load(number, slot)
        return pages[slot]!!
    }

    private fun load(number: Long, slot: Int) {
        // Some more bytes than needed, so eight bytes can be read at each position of a page.
        val page = pages[slot] ?: ByteArray(PAGE_SIZE + 8).also { pages[slot] = it }
        numbers[slot] = -1
        var filled = 0
        while (filled < page.size) {
            val read = source.read((number shl BITS) + filled, page, filled, page.size - filled)
            if (read <= 0) break
            filled += read
        }
        page.fill(0, filled, page.size)
        numbers[slot] = number
    }

    /** Eight bytes as number, the first one lowest. */
    fun long(position: Long): Long = page(position).i64le(position.toInt() and MASK)

    /** Passes a part on in pieces: a buffer, the place in it and the number of bytes. */
    inline fun forEachPiece(position: Long, count: Long, action: (ByteArray, Int, Int) -> Unit) {
        var at = position
        var left = count
        while (left > 0) {
            val inside = at.toInt() and MASK
            val part = minOf(left, (PAGE_SIZE - inside).toLong()).toInt()
            action(page(at), inside, part)
            at += part
            left -= part
        }
    }

    companion object {
        private const val BITS = 14
        const val PAGE_SIZE = 1 shl BITS
        const val MASK = PAGE_SIZE - 1

        /** Together 16 MB. */
        private const val PAGES = 1024
    }
}
