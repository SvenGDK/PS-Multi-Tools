// The codes in the packed blocks of PS5 packages (Kraken).
//
// Ported from LibProsperoPkg - A library for building and inspecting PS5 packages.
// Copyright (C) 2026 SvenGDK. License: GPL-3.0
// Its decoder is a translation of "ooz" by Powzix, https://github.com/powzix/ooz. License: GPL-3.0
package com.psmultitools.core.extract

/**
 * The codes of an array. Its first bits tell which symbols it has and how many bits their codes have. Codes have up to 11 bits, and shorter
 * codes have smaller numbers.
 */
internal class HuffmanCodes {
    /** The code at the start of any 11 bits: its length in the high byte and its symbol in the low one. */
    val table = ShortArray(TABLE_SIZE)

    /** Place of the first byte behind the lengths of the codes. */
    val end: Int get() = position - (24 - missing shr 3)

    /** The symbol of an array that has only one. */
    val onlySymbol: Byte get() = symbols[0]

    /** The symbols in the order of their codes. [FIRST] has the place for each length. */
    private val symbols = ByteArray(FIRST[MOST_BITS] + 256)

    /** Place for the next symbol of each length. */
    private val next = IntArray(MOST_BITS + 1)

    /** The lengths of the codes, and behind them the sizes of the gaps between the symbols. */
    private val numbers = IntArray(512)
    private val rangeStarts = IntArray(128)
    private val rangeSizes = IntArray(128)

    // The highest bit of a byte comes first. The next bits are the highest ones of [bits], and [missing] tells how many more have space there: at
    // least 24 bits are valid when it is not positive. Behind the last byte are zeros.
    private var data = ByteArray(0)
    private var position = 0
    private var bound = 0
    private var bits = 0
    private var missing = 0

    /** Reads the lengths of the codes from a part of the packed bytes. Returns the number of symbols, or a negative number when they are damaged. */
    fun read(packed: ByteArray, from: Int, end: Int): Int {
        data = packed
        position = from
        bound = end
        bits = 0
        missing = 24
        refill()
        FIRST.copyInto(next)
        symbols[0] = 0
        if (take(1) == 0) return if (take(1) != 0) readDifferences() else readList()
        return if (take(1) == 0) readRuns() else DAMAGED
    }

    /** Fills [table]. Returns false when the codes do not cover all bits. */
    fun fillTable(): Boolean {
        var number = 0
        for (length in 1..MOST_BITS) {
            val first = FIRST[length]
            val count = next[length] - first
            val width = TABLE_SIZE ushr length
            if (number + count * width > TABLE_SIZE) return false
            for (i in first until first + count) {
                // The streams have the first bit of a code in the lowest bit, so the places are the numbers with their bits in reverse.
                val entry = (length shl 8 or (symbols[i].toInt() and 0xFF)).toShort()
                var place = REVERSED[number].toInt()
                while (place < TABLE_SIZE) {
                    table[place] = entry
                    place += 1 shl length
                }
                number += width
            }
        }
        return number == TABLE_SIZE
    }

    /** Groups of symbols, with the difference of each length to the average of the ones in front of it. */
    private fun readDifferences(): Int {
        var symbol = 0
        var count = 0
        var average = 32
        val extraBits = take(2)
        refill()
        var isInside = take(1) != 0
        while (true) {
            if (!isInside) {
                if (bits.countLeadingZeroBits() > 7) return DAMAGED
                symbol += take(2 * (bits.countLeadingZeroBits() + 1)) - 1
                if (symbol >= 256) break
            }
            isInside = false
            refill()
            if (bits.countLeadingZeroBits() > 7) return DAMAGED
            val group = take(2 * (bits.countLeadingZeroBits() + 1)) - 1
            if (symbol + group > 256) return DAMAGED
            refill()
            count += group
            for (i in 0 until group) {
                val zeros = bits.countLeadingZeroBits()
                if (zeros > 20 shr extraBits) return DAMAGED
                val number = take(zeros + extraBits + 1) + (zeros - 1 shl extraBits)
                val length = signed(number) + (average + 2 shr 2)
                if (length !in 1..MOST_BITS) return DAMAGED
                average = length + (3 * average + 2 shr 2)
                refill()
                symbols[next[length]++] = symbol++.toByte()
            }
            if (symbol == 256) break
        }
        return if (symbol == 256 && count >= 2) count else DAMAGED
    }

    /** Every symbol with the length of its code. */
    private fun readList(): Int {
        val count = take(8)
        if (count == 0) return DAMAGED
        if (count == 1) {
            symbols[0] = take(8).toByte()
            return 1
        }
        val lengthBits = take(3)
        if (lengthBits > 4) return DAMAGED
        for (i in 0 until count) {
            refill()
            val symbol = take(8)
            val length = take(lengthBits) + 1
            if (length > MOST_BITS) return DAMAGED
            symbols[next[length]++] = symbol.toByte()
        }
        return count
    }

    /** The lengths of all codes, then the gaps between the symbols. The numbers are stored as runs of zeros, and some of them have more bits behind the runs. */
    private fun readRuns(): Int {
        val extraBits = take(2)
        val count = take(8) + 1
        val gaps = readGapCount(count)
        for (i in 0 until count + gaps) {
            refill()
            var zeros = 0
            while (bits == 0) {
                if (position >= bound) return DAMAGED
                zeros += 24 - missing
                missing = 24
                refill()
            }
            val run = bits.countLeadingZeroBits()
            take(run + 1)
            numbers[i] = zeros + run
        }
        if (extraBits > 0) {
            for (i in 0 until count) {
                refill()
                numbers[i] = numbers[i] shl extraBits or take(extraBits)
            }
        }
        if (end > bound) return DAMAGED

        var average = 30
        for (i in 0 until count) {
            val difference = signed(numbers[i])
            val length = difference + (average shr 2) + 1
            if (length !in 1..MOST_BITS) return DAMAGED
            numbers[i] = length
            average += difference
        }

        val ranges = readRanges(count, gaps)
        var number = 0
        for (i in 0 until ranges) {
            var symbol = rangeStarts[i]
            for (j in 0 until rangeSizes[i]) symbols[next[numbers[number++]]++] = symbol++.toByte()
        }
        return if (ranges > 0) count else DAMAGED
    }

    /** How many numbers the gaps between the symbols have. The more gaps are possible, the more bits the number has. */
    private fun readGapCount(count: Int): Int {
        if (count == 256) return 0
        val most = 2 * minOf(count, 257 - count)
        val size = 32 - (most - 1).countLeadingZeroBits()
        val number = bits ushr (32 - size)
        val short = (1 shl size) - most
        if (number ushr 1 < short) {
            take(size - 1)
            return number ushr 1
        }
        take(size)
        return number - short
    }

    /** The symbols follow each other in ranges with gaps between them. Returns the number of ranges. */
    private fun readRanges(count: Int, gaps: Int): Int {
        var at = count
        var symbol = 0
        if (gaps and 1 != 0) {
            refill()
            val size = numbers[at++]
            if (size >= 8) return DAMAGED
            symbol = take(size + 1) + (2 shl size) - 1
        }
        var used = 0
        for (i in 0 until gaps / 2) {
            refill()
            val size = numbers[at++]
            val gapSize = numbers[at++]
            if (size >= 9 || gapSize >= 8) return DAMAGED
            rangeStarts[i] = symbol
            rangeSizes[i] = take(size) + (1 shl size)
            used += rangeSizes[i]
            symbol += rangeSizes[i] + take(gapSize + 1) + (2 shl gapSize) - 1
        }
        if (symbol >= 256 || used >= count || symbol + count - used > 256) return DAMAGED
        rangeStarts[gaps / 2] = symbol
        rangeSizes[gaps / 2] = count - used
        return gaps / 2 + 1
    }

    /** The lowest bit is the sign of a number. */
    private fun signed(number: Int): Int = -(number and 1) xor (number shr 1)

    private fun refill() {
        while (missing > 0) {
            if (position < bound) bits = bits or ((data[position].toInt() and 0xFF) shl missing)
            position++
            missing -= 8
        }
    }

    /** Reads up to 24 bits after a call of [refill]. */
    private fun take(count: Int): Int {
        val result = bits ushr 1 ushr (31 - count)
        bits = bits shl count
        missing += count
        return result
    }

    private companion object {
        const val MOST_BITS = 11
        const val TABLE_SIZE = 1 shl MOST_BITS
        const val DAMAGED = -1

        /** Short codes cannot have many symbols, so there is less space for them. */
        val FIRST = intArrayOf(0x0, 0x0, 0x2, 0x6, 0xE, 0x1E, 0x3E, 0x7E, 0xFE, 0x1FE, 0x2FE, 0x3FE)
        val REVERSED = ShortArray(TABLE_SIZE) { (Integer.reverse(it) ushr (32 - MOST_BITS)).toShort() }
    }
}
