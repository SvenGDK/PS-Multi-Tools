// Ported from LibProsperoPkg - A library for building and inspecting PS5 packages.
// Copyright (C) 2026 SvenGDK
// License: GNU General Public License, version 3
// The library names "ooz" by Powzix as the source of this part, https://github.com/powzix/ooz. License: GPL-3.0
package com.psmultitools.core.builder

/**
 * The codes of one array: how large the coded array gets, whether that pays, and how it is written.
 *
 *     5 bytes     kind 2 (4 bits), original size less 1 (18 bits), size of the rest (18 bits)
 *     bits        the length of the code of each byte value, at most 11 bits
 *     2 bytes     size of the first stream
 *     streams     the codes of the bytes 0, 3, 6 ..., then of 2, 5, 8 ..., then of 1, 4, 7 ... in reverse
 *
 * An array with only one byte value has 8 bytes: the first 5 and the value.
 */
internal class KrakenArrayCode {
    private val count: Int
    private val onlyValue: Int

    /** The length of the code of each byte value, 0 for values that do not occur. Null when there is only one value. */
    private val lengths: ByteArray?
    private val headerBits: Int
    private val firstStream: Int
    private val secondStream: Int
    private val thirdStream: Int

    /** Size of the coded array in bytes. */
    val size: Int

    /** How long decoding takes. There is no unit, the number is only for comparisons. */
    val time: Float

    /** The size and the price of the time. */
    val score: Float

    /** A score with a rough size. The packing tool decides with it whether coding pays. */
    val estimate: Float

    /** An array with only one byte value. */
    constructor(count: Int, onlyValue: Int) {
        this.count = count
        this.onlyValue = onlyValue
        lengths = null
        headerBits = 0
        firstStream = 0
        secondStream = 0
        thirdStream = 0
        size = SMALLEST_SIZE
        time = timeOfCopy(count)
        score = PRICE_OF_TIME * time + size
        estimate = score
    }

    /** @param counts How often each value occurs in the three streams. */
    constructor(count: Int, lengths: ByteArray, counts: IntArray) {
        this.count = count
        this.lengths = lengths
        onlyValue = 0

        var first = 0
        var second = 0
        var third = 0
        var values = 0
        var runs = 0
        for (i in lengths.indices) {
            val length = lengths[i].toInt()
            if (length == 0) continue
            values++
            if (i == 0 || lengths[i - 1].toInt() == 0) runs++
            first += counts[i] * length
            second += counts[i + lengths.size] * length
            third += counts[i + 2 * lengths.size] * length
        }
        firstStream = first + 7 shr 3
        secondStream = second + 7 shr 3
        thirdStream = third + 7 shr 3
        headerBits = writeLengths(lengths, null)
        val headerSize = headerBits + 7 shr 3
        val bits = first + second + third
        size = HEADER + headerSize + 2 + firstStream + secondStream + thirdStream

        // Codes with more than 6 bits on average are slower to decode. The order of these steps matters for the last bits of the numbers.
        val slower = (bits.toFloat() / count - 6.0f).coerceIn(0.0f, 1.0f)
        time = (0.25f + slower * 0.125f) * count + 20.0f + values * 1.0f + runs * 4.0f
        val extra = PRICE_OF_TIME * time + 5.0f
        score = size + extra
        estimate = (bits + 7 shr 3) + 13 + headerSize + extra
    }

    /** Place of the two bytes with the size of the first stream, or 0 when the array has no streams. See [PackedBlock.bytesInFront]. */
    val streamSizeAt get() = if (lengths == null) 0 else HEADER + (headerBits + 7 shr 3)

    /** True when the coded array is better than the stored one and not too slow. */
    fun isWorthwhile(longestTime: Float) = time <= longestTime && estimate < count + KrakenCodeLengths.STORED_HEADER

    /** Writes the coded array, [size] bytes at [start]. The array begins at [offset] of [data]. */
    fun write(data: ByteArray, offset: Int, target: ByteArray, start: Int) {
        val sizes = (2L shl 36) or ((count - 1).toLong() shl 18) or (size - HEADER).toLong()
        for (i in 0 until HEADER) target[start + i] = (sizes shr 32 - 8 * i).toByte()
        var at = start + HEADER
        if (lengths == null) {
            target[at] = 0
            target[at + 1] = (0x40 or (onlyValue shr 2)).toByte()
            target[at + 2] = (onlyValue shl 6).toByte()
            return
        }

        val bits = KrakenBitWriter()
        writeLengths(lengths, bits)
        at = bits.copyTo(target, at)
        target[at++] = firstStream.toByte()
        target[at++] = (firstStream shr 8).toByte()

        val codes = findCodes(lengths)
        val end = offset + count
        writeStream(data, offset, end, codes, target, at, at + firstStream)
        at += firstStream
        writeStream(data, offset + 2, end, codes, target, at, at + thirdStream)
        at += thirdStream
        writeStream(data, offset + 1, end, codes, target, at, at + secondStream)
        target.reverse(at, at + secondStream)
    }

    /**
     * Writes the lengths of the codes. The complex form has the groups of values in a row, and each length as the difference to an average of the ones
     * before it.
     * @param bits Gets the bits, null to count them only.
     * @return Number of bits.
     */
    private fun writeLengths(lengths: ByteArray, bits: KrakenBitWriter?): Int {
        val values = lengths.count { it.toInt() != 0 }
        if (values < FEW_VALUES) {
            val size = 32 - (lengths.maxOf { it.toInt() } - 1).countLeadingZeroBits()
            if (bits != null) {
                bits.write(0, 2)
                bits.write(values, 8)
                bits.write(size, 3)
                for (i in lengths.indices) {
                    if (lengths[i].toInt() == 0) continue
                    bits.write(i, 8)
                    bits.write(lengths[i] - 1, size)
                }
            }
            return 13 + values * (8 + size)
        }

        // The differences can be written in four ways: with 0, 1, 2 or 3 low bits. The shortest one wins.
        val differences = IntArray(lengths.size)
        val sizes = IntArray(4)
        var groups = 0
        var average = 32
        var i = 0
        var behind = 0
        while (i < lengths.size) {
            if (lengths[i].toInt() == 0) {
                i++
                continue
            }
            val start = i
            while (i < lengths.size && lengths[i].toInt() != 0) {
                val difference = lengths[i] - (average + 2 shr 2)
                differences[i] = (difference shl 1) xor (difference shr 31)
                average = lengths[i] + (3 * average + 2 shr 2)
                for (low in sizes.indices) sizes[low] += (differences[i] shr low) + 1 + low
                i++
            }
            if (start > 0) groups += KrakenBitWriter.bitsOfNumber(start - behind + 1, 2)
            groups += KrakenBitWriter.bitsOfNumber(i - start + 1, 2)
            behind = i
        }
        var lowBits = 0
        for (low in 1 until sizes.size) if (sizes[low] < sizes[lowBits]) lowBits = low
        val end = behind
        if (end < lengths.size) groups += KrakenBitWriter.bitsOfNumber(lengths.size - end + 1, 2)
        if (bits == null) return 5 + groups + sizes[lowBits]

        bits.write(1, 2)
        bits.write(lowBits, 2)
        bits.write(if (lengths[0].toInt() != 0) 1 else 0, 1)
        i = 0
        behind = 0
        while (i < end) {
            var start = i
            while (lengths[start].toInt() == 0) start++
            if (start > 0) bits.writeNumber(start - behind + 1, 2)
            i = start
            while (i < end && lengths[i].toInt() != 0) i++
            bits.writeNumber(i - start + 1, 2)
            for (k in start until i) {
                bits.write(1, (differences[k] shr lowBits) + 1)
                bits.write(differences[k] and (1 shl lowBits) - 1, lowBits)
            }
            behind = i
        }
        if (end < lengths.size) bits.writeNumber(lengths.size - end + 1, 2)
        return headerBits
    }

    /**
     * Gives each value its code: the short codes first, and values with the same length in their order. The streams start with the lowest bit, so the
     * codes are reversed. The upper half of a number is the length of the code.
     */
    private fun findCodes(lengths: ByteArray): IntArray {
        val codes = IntArray(lengths.size)
        var next = 0
        for (length in 1..KrakenCodeLengths.LONGEST_CODE) {
            for (i in codes.indices) {
                if (lengths[i].toInt() != length) continue
                var code = 0
                for (bit in 0 until length) code = code or ((next shr KrakenCodeLengths.LONGEST_CODE - 1 - bit and 1) shl bit)
                codes[i] = (length shl 16) or code
                next += 1 shl KrakenCodeLengths.LONGEST_CODE - length
            }
        }
        return codes
    }

    /** Writes the codes of every third byte. */
    private fun writeStream(data: ByteArray, from: Int, end: Int, codes: IntArray, target: ByteArray, start: Int, targetEnd: Int) {
        var bits = 0L
        var waiting = 0
        var at = start
        for (i in from until end step 3) {
            val code = codes[data[i].toInt() and 0xFF]
            bits = bits or ((code and 0xFFFF).toLong() shl waiting)
            waiting += code shr 16
            if (waiting < 32) continue
            val word = bits.toInt()
            target[at] = word.toByte()
            target[at + 1] = (word shr 8).toByte()
            target[at + 2] = (word shr 16).toByte()
            target[at + 3] = (word shr 24).toByte()
            at += 4
            bits = bits ushr 32
            waiting -= 32
        }
        while (at < targetEnd) {
            target[at++] = bits.toByte()
            bits = bits ushr 8
        }
    }

    companion object {
        /** The price of a slow result. This many bytes are added for each unit of time that decoding takes. */
        const val PRICE_OF_TIME = 0.04f

        /** Bytes in front of a coded array. */
        private const val HEADER = 5

        /** Size of an array with only one byte value. */
        const val SMALLEST_SIZE = HEADER + 3

        /** With fewer byte values than this, the lengths of the codes are a simple list. */
        private const val FEW_VALUES = 5

        /** How long it takes to copy a stored array. */
        fun timeOfCopy(count: Int) = count * 0.0625f
    }
}
