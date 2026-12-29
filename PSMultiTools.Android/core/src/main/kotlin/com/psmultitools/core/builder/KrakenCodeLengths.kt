// Ported from LibProsperoPkg - A library for building and inspecting PS5 packages.
// Copyright (C) 2026 SvenGDK
// License: GNU General Public License, version 3
// The library names "ooz" by Powzix as the source of this part, https://github.com/powzix/ooz. License: GPL-3.0
package com.psmultitools.core.builder

import kotlin.math.log2
import kotlin.math.round

/** Finds the lengths of the codes for an array, so that frequent bytes need fewer bits. [KrakenArrayCode] writes the array with them. */
internal class KrakenCodeLengths {
    // The byte values that occur, their counts, and the lengths of their codes.
    private val values = IntArray(VALUES)
    private val sorted = IntArray(VALUES)
    private val lengths = IntArray(VALUES)
    private val countSort = KrakenCountSort(sorted, values)

    // For limit().
    private var sums = IntArray(2 * VALUES)
    private var earlierSums = IntArray(2 * VALUES)
    private val isPair = BooleanArray(LONGEST_CODE * 2 * VALUES)

    /**
     * Finds the codes for an array.
     * @param counts The counts of [count].
     * @param size Size of the array.
     * @param quick True for the quick way to keep the codes within 11 bits. It is good enough to compare results.
     */
    fun createCode(counts: IntArray, size: Int, quick: Boolean): KrakenArrayCode {
        var used = 0
        for (i in 0 until VALUES) {
            val count = counts[i] + counts[i + VALUES] + counts[i + 2 * VALUES]
            if (count == 0) continue
            values[used] = i
            sorted[used++] = count
        }
        if (used == 1) return KrakenArrayCode(size, values[0])

        if (size > MOST_COUNTS) scale(used, size)
        sortByCount(used)
        sorted.copyInto(lengths, 0, 0, used)
        findIdealLengths(used)
        if (lengths[0] > LONGEST_CODE) if (quick) limitQuickly(used) else limit(used)
        val result = ByteArray(VALUES)
        for (i in 0 until used) result[values[i]] = lengths[i].toByte()
        return KrakenArrayCode(size, result, counts)
    }

    /** Lowers the counts so that their sum is at most 65,535. None of them becomes 0. */
    private fun scale(used: Int, size: Int) {
        val factor = MOST_COUNTS.toFloat() / size
        var sum = 0
        var most = 0
        for (i in 1 until used) if (sorted[i] > sorted[most]) most = i
        for (i in 0 until used) {
            sorted[i] = maxOf(1, (sorted[i] * factor + 0.5f).toInt())
            sum += sorted[i]
        }
        if (sum > MOST_COUNTS) sorted[most] -= sum - MOST_COUNTS
    }

    /**
     * Sorts the values by their counts, the rarest first. The order of values with the same count decides which one gets the shorter code. With few
     * values it comes from the way the sorting works.
     */
    private fun sortByCount(used: Int) {
        if (used <= 32) {
            countSort.sort(used)
            return
        }
        for (i in 0 until used) sorted[i] = (sorted[i] shl 8) or values[i]
        sorted.sort(0, used)
        for (i in 0 until used) {
            values[i] = sorted[i] and 0xFF
            sorted[i] = sorted[i] shr 8
        }
    }

    /**
     * Replaces the rising counts in [lengths] with the lengths of the ideal codes, without a limit. This is the method of Moffat and Katajainen,
     * which needs no other memory.
     */
    private fun findIdealLengths(n: Int) {
        val counts = lengths
        counts[0] += counts[1]
        var root = 0
        var leaf = 2
        for (next in 1 until n - 1) {
            if (leaf < n && counts[leaf] <= counts[root]) {
                counts[next] = counts[leaf++]
            } else {
                counts[next] = counts[root]
                counts[root++] = next
            }
            if (leaf < n && (next <= root || counts[leaf] <= counts[root])) {
                counts[next] += counts[leaf++]
            } else {
                counts[next] += counts[root]
                counts[root++] = next
            }
        }

        counts[n - 2] = 0
        for (i in n - 3 downTo 0) counts[i] = counts[counts[i]] + 1

        var depth = 0
        var node = n - 2
        leaf = n - 1
        var free = 1
        while (free > 0) {
            var nodes = 0
            while (node >= 0 && counts[node] == depth) {
                nodes++
                node--
            }
            while (free > nodes) {
                counts[leaf--] = depth
                free--
            }
            free = nodes * 2
            depth++
        }
    }

    /**
     * Finds the best codes with at most 11 bits. For each bit there is a list with all values and pairs of entries of the list before, rising by their
     * counts. A value gets one bit for each list that uses it.
     */
    private fun limit(count: Int) {
        val size = 2 * count - 2
        isPair.fill(false, 0, LONGEST_CODE * size)
        var used = 0
        for (list in 0 until LONGEST_CODE) {
            val earlier = sums
            sums = earlierSums
            earlierSums = earlier
            var value = 0
            var pair = 0
            val entries = used
            used = 0
            while (used < size) {
                if (pair + 1 < entries && (value == count || earlier[pair] + earlier[pair + 1] <= sorted[value])) {
                    sums[used] = earlier[pair] + earlier[pair + 1]
                    pair += 2
                    isPair[list * size + used] = true
                } else if (value < count) {
                    sums[used] = sorted[value++]
                } else {
                    break
                }
                used++
            }
        }

        lengths.fill(0, 0, count)
        for (list in LONGEST_CODE - 1 downTo 0) {
            var pairs = 0
            for (i in list * size until list * size + used) if (isPair[i]) pairs++
            for (i in 0 until used - pairs) lengths[i]++
            used = pairs * 2
        }
    }

    /**
     * The quick way to keep all codes within the limit. Longer codes are cut, which takes too much of the code space. Then the codes that cost least
     * for the space they free get one bit more. When too much space is free, the codes that win most get one bit less.
     */
    private fun limitQuickly(count: Int) {
        // first[l] is the rarest value with a code of l bits, end[l] the one behind the most frequent.
        val first = IntArray(LONGEST_CODE + 2)
        val end = IntArray(LONGEST_CODE + 2)
        var excess = -(1 shl LONGEST_CODE)
        var i = 0
        for (length in LONGEST_CODE downTo 1) {
            first[length] = i
            while (i < count && lengths[i] >= length) {
                lengths[i++] = length
                excess += 1 shl LONGEST_CODE - length
            }
            end[length] = i
        }

        // One bit more for a code of l bits frees 2^(10-l) places, one bit less needs 2^(11-l). So the counts can be compared when they are shifted by
        // l. A step may be larger than the excess, but not twice as large.
        var wasTooLarge = false
        while (excess != 0) {
            var best = 0
            if (excess > 0) {
                var fits = false
                for (length in 1 until LONGEST_CODE) {
                    if (first[length] == end[length]) continue
                    val fitsToo = 1 shl LONGEST_CODE - 1 - length < 2 * excess
                    if (best == 0 || fitsToo && !fits || fitsToo == fits && shifted(first[length], length) < shifted(first[best], best)) {
                        best = length
                        fits = fitsToo
                    }
                }
                // After a step that is too large, the steps back have to be small, or this would never end.
                if (!fits) wasTooLarge = true
                excess -= 1 shl LONGEST_CODE - 1 - best
                lengths[first[best]++]++
                end[best + 1]++
                continue
            }

            for (length in 2..LONGEST_CODE) {
                val size = 1 shl LONGEST_CODE - length
                if (first[length] != end[length] && size < (if (wasTooLarge) 1 - excess else -2 * excess) &&
                    (best == 0 || shifted(end[length] - 1, length) > shifted(end[best] - 1, best))
                ) {
                    best = length
                }
            }
            excess += 1 shl LONGEST_CODE - best
            lengths[--end[best]]--
            first[best - 1]--
        }
    }

    private fun shifted(value: Int, bits: Int) = sorted[value].toLong() shl bits

    companion object {
        private const val VALUES = 256

        /** Arrays with at most this many bytes are not coded. */
        const val LONGEST_STORED = 32

        /** The same for the literals. They are coded from 32 bytes on. */
        const val LONGEST_STORED_LITERALS = 31

        /** Size of the bytes in front of a stored array. */
        const val STORED_HEADER = 3

        /** Longest code in bits. */
        const val LONGEST_CODE = 11
        private const val MOST_COUNTS = 0xFFFF

        /** Counts the bytes of an array, separately for its three streams. */
        fun count(data: ByteArray, start: Int, size: Int): IntArray {
            val counts = IntArray(3 * VALUES)
            val end = start + size
            var i = start
            while (i + 2 < end) {
                counts[data[i].toInt() and 0xFF]++
                counts[VALUES + (data[i + 1].toInt() and 0xFF)]++
                counts[2 * VALUES + (data[i + 2].toInt() and 0xFF)]++
                i += 3
            }
            if (i < end) counts[data[i].toInt() and 0xFF]++
            if (i + 1 < end) counts[VALUES + (data[i + 1].toInt() and 0xFF)]++
            return counts
        }

        /** A quick estimate of the size of a coded array in bits: the ideal length of all codes, and the counts of all byte values with the gaps between them. */
        fun estimateBits(counts: IntArray, size: Int): Int {
            val factor = (0x40000000 / size).toLong()
            var bits = 0L
            var header = 0
            var gap = 1
            for (i in 0 until VALUES) {
                val count = counts[i] + counts[i + VALUES] + counts[i + 2 * VALUES]
                if (count == 0) {
                    gap++
                    continue
                }
                bits += count.toLong() * BITS_OF_SHARE[(count * factor shr 17).toInt()]
                header += KrakenBitWriter.bitsOfNumber(count, 1) + KrakenBitWriter.bitsOfNumber(gap, 1)
                gap = 1
            }
            return (bits shr 13).toInt() + header + KrakenBitWriter.bitsOfNumber(gap, 1)
        }

        /**
         * The ideal length of a code in 1/8192 bit. The index is the share of the byte value in 1/8192, rounded down. Rare values have the index 0. The
         * official packer counts a little more than 14.2 bits for them, and the exact number decides whether literals are stored as differences.
         */
        internal val BITS_OF_SHARE = IntArray(8193).also { bits ->
            for (i in 1..8192) bits[i] = round(8192 * log2(8192.0 / i)).toInt()
            bits[0] = bits[1] + 10_000
        }
    }
}
