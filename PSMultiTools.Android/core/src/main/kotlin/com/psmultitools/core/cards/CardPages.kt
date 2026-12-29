package com.psmultitools.core.cards

import com.psmultitools.core.io.RandomSource
import com.psmultitools.core.io.RandomTarget
import com.psmultitools.core.io.readFully
import java.util.BitSet
import java.util.TreeMap

/** Error correction data of a page: three bytes for every 128 bytes, then zeros. It stands behind the page. */
internal object CardEcc {
    const val SIZE = 16
    private const val PART = 128
    private const val ODD = 0x80

    /** Parity of single bits, pairs and halves of each byte. The highest bit is the parity of the whole byte. */
    private val parity = IntArray(256) { value ->
        val masks = intArrayOf(0x55, 0x33, 0x0F, 0, 0xAA, 0xCC, 0xF0, 0xFF)
        masks.indices.sumOf { (Integer.bitCount(value and masks[it]) and 1) shl it }
    }

    /** Calculates the data for the page at an offset. */
    fun update(data: ByteArray, offset: Int) {
        var target = offset + CardImage.PAGE_SIZE
        for (part in offset until offset + CardImage.PAGE_SIZE step PART) {
            var columns = 0
            var lines = 0
            var inverted = 0
            for (i in 0 until PART) {
                val bits = parity[data[part + i].toInt() and 0xFF]
                columns = columns xor bits
                if (bits and ODD == 0) continue
                inverted = inverted xor i.inv()
                lines = lines xor i
            }
            data[target++] = (columns.inv() and 0x77).toByte()
            data[target++] = (inverted.inv() and 0x7F).toByte()
            data[target++] = (lines.inv() and 0x7F).toByte()
        }
        data.fill(0, target, offset + CardImage.PAGE_SIZE + SIZE)
    }

    /** The same for a page of a complete image. Pages that were never written keep the value of erased memory. */
    fun updateUnlessErased(data: ByteArray, offset: Int) {
        if ((offset until offset + CardImage.PAGE_SIZE).any { data[it] != CardImage.ERASED }) update(data, offset)
        else data.fill(CardImage.ERASED, offset + CardImage.PAGE_SIZE, offset + CardImage.PAGE_SIZE + SIZE)
    }
}

/**
 * The pages of a card image. Those that were used last stay in memory, and so do changed tables and folders. The image itself is only changed by [commit].
 * @property count Number of pages.
 */
internal class CardPages(private val file: RandomSource, val hasEcc: Boolean, val count: Int) {
    /** Size of a page in the file. */
    val stride = strideOf(hasEcc)
    private val cached = arrayOfNulls<ByteArray>(SLOTS)
    private val numbers = IntArray(SLOTS) { -1 }
    private val buffer = ByteArray(READ_AHEAD * stride)
    private val changed = TreeMap<Int, ByteArray>()
    private val isChanged = BitSet()

    /** Takes the new content of files, because there can be a lot of it. Null for a card that is only read. */
    var change: CardJournal.Change? = null

    /** The content of a page, only for reading. */
    fun read(page: Int): ByteArray = if (isChanged.get(page)) changed.getValue(page) else change?.read(page) ?: original(page)

    /** The content of a page in the file. */
    private fun original(page: Int): ByteArray {
        val slot = page and (SLOTS - 1)
        if (numbers[slot] != page) load(page)
        return cached[slot]!!
    }

    private fun load(page: Int) {
        val first = page and (READ_AHEAD - 1).inv()
        val pages = minOf(READ_AHEAD, count - first)
        file.readFully(first.toLong() * stride, buffer, 0, pages * stride)
        for (i in 0 until pages) {
            val slot = first + i and (SLOTS - 1)
            // New arrays, because the caller can still use one that was here before.
            cached[slot] = buffer.copyOfRange(i * stride, (i + 1) * stride)
            numbers[slot] = first + i
        }
    }

    /** The content of a page for changes. */
    fun edit(page: Int): ByteArray = if (isChanged.get(page)) changed.getValue(page) else keep(page, read(page).clone())

    /** An empty page that takes the place of the old one. */
    fun clear(page: Int): ByteArray = keep(page, ByteArray(stride))

    private fun keep(page: Int, data: ByteArray): ByteArray {
        isChanged.set(page)
        changed[page] = data
        return data
    }

    /** Writes a page with the content of a file. */
    fun write(page: Int, data: ByteArray) {
        if (isChanged.get(page)) {
            isChanged.clear(page)
            changed.remove(page)
        }
        change!!.put(page, original(page), data)
    }

    /** Writes all changes into the image. */
    fun commit() {
        val change = change!!
        for ((page, data) in changed) {
            if (hasEcc) CardEcc.update(data, 0)
            change.put(page, original(page), data)
        }
        change.commit()
    }

    companion object {
        /** Together 4 MB, enough for the allocation table of the largest card. */
        private const val SLOTS = 8192
        private const val READ_AHEAD = 16

        fun strideOf(hasEcc: Boolean): Int = CardImage.PAGE_SIZE + if (hasEcc) CardEcc.SIZE else 0
    }
}

/** Collects pages, so neighbours go into the file with one write. */
internal class PageWriter(private val target: RandomTarget, private val stride: Int) {
    val buffer = ByteArray(PAGES * stride)
    private var first = 0
    private var count = 0

    /** The place in [buffer] for the content of a page. The caller fills it completely. */
    fun next(page: Int): Int {
        if (count == PAGES || count > 0 && page != first + count) flush()
        if (count == 0) first = page
        return count++ * stride
    }

    fun flush() {
        if (count > 0) target.write(first.toLong() * stride, buffer, 0, count * stride)
        count = 0
    }

    private companion object {
        const val PAGES = 512
    }
}
