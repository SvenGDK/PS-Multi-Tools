// Ported from LibProsperoPkg - A library for building and inspecting PS5 packages.
// Copyright (C) 2026 SvenGDK
// License: GNU General Public License, version 3
package com.psmultitools.core.builder

import com.psmultitools.core.extract.KrakenDecoder

/**
 * Packs a block of at most 256 KB. Each half of 128 KB is stored in the best one of three ways: as literals and matches, as a single coded array, or
 * as it is. The encoder makes the same decisions as the publishing tools at their highest level, so the packed bytes are the same.
 *
 * One object belongs to one thread at a time. It needs about 25 MB, and its arrays are used for every block again.
 * @param packed Gets the packed blocks. It has room for a whole block.
 */
internal class KrakenEncoder(private val packed: ByteArray) {
    private val block = KrakenBlock()

    /** The block. The caller fills it before [encode]. */
    val data get() = block.data

    /** Packed size of the block. */
    var size = 0
        private set

    /** Packed size of the first half. */
    var firstSize = 0
        private set

    /** How the halves are stored: four bits for each one, see the constants of [KrakenDecoder]. */
    var flags = 0
        private set

    /** Places in the packed block where a coded array has the size of its first stream. The size has two bytes. */
    val streamSizes = ArrayList<Int>()

    private val writer = KrakenHalfWriter(block)
    private val greedyParser = KrakenGreedyParser(block)
    private val optimalParser = KrakenOptimalParser(block)
    private val codeLengths = KrakenCodeLengths()
    private var commands = KrakenCommands()
    private var bestCommands = KrakenCommands()
    private val optimalCommands = KrakenCommands()
    private val statistics = KrakenStatistics()

    // The commands of the first half are part of the statistics for the second one. This is only the case when the optimal parser found them.
    private val earlier = KrakenStatistics()
    private var hasEarlier = false
    private var earlierDifferences = false

    /** Packs the first [count] bytes of [data]. A half is stored when packing does not make it smaller. The caller decides whether the whole block is worth it. */
    fun encode(count: Int) {
        streamSizes.clear()
        hasEarlier = false
        // A block with one byte value only has nothing to compare, and it also has codes for short halves.
        val hasOneValue = isOneValue(0, count)
        if (!hasOneValue) block.findMatches(count)
        val shortest = if (hasOneValue) KrakenArrayCode.SMALLEST_SIZE + 1 else SHORTEST_PACKED

        flags = encodeHalf(0, minOf(count, KrakenFormat.HALF_SIZE), 0, shortest)
        firstSize = size
        if (count > KrakenFormat.HALF_SIZE) flags = flags or (encodeHalf(KrakenFormat.HALF_SIZE, count, firstSize, shortest) shl 4)
    }

    private fun isOneValue(start: Int, end: Int): Boolean {
        val value = data[start]
        for (i in start + 1 until end) if (data[i] != value) return false
        return true
    }

    /**
     * Packs one half of the block to the place [target], and sets [size] to the end of it. Returns how the half is stored.
     * @param shortest Halves with fewer bytes than this are always stored.
     */
    private fun encodeHalf(start: Int, end: Int, target: Int, shortest: Int): Int {
        val length = end - start
        if (length < shortest) return store(start, end, target)
        if (isOneValue(start, end)) {
            val code = KrakenArrayCode(length, data[start].toInt() and 0xFF)
            code.write(data, start, packed, target)
            size = target + code.size
            return KrakenDecoder.STARTS_NEW
        }

        val array = codeLengths.createCode(KrakenCodeLengths.count(data, start, length), length, false).takeIf { it.isWorthwhile(0.57f * length - 50f) }
        if (length > LONGEST_WITHOUT_MATCHES) {
            writer.select(start, end)
            val half = findCommands(end)
            if (half != null && half.size < length && half.score < length + KrakenArrayCode.PRICE_OF_TIME * KrakenArrayCode.timeOfCopy(length) &&
                (array == null || half.score + 3.6f < array.estimate)
            ) {
                size = writer.write(half, packed, target, streamSizes)
                // The matches of a second half go back into the first one.
                return KrakenDecoder.MATCHES or (if (start == 0) KrakenDecoder.STARTS_NEW else 0) or (if (half.differences) KrakenDecoder.DELTA_LITERALS else 0)
            }
        }

        if (array == null) return store(start, end, target)
        array.write(data, start, packed, target)
        streamSizes += target + array.streamSizeAt
        size = target + array.size
        return KrakenDecoder.STARTS_NEW
    }

    private fun store(start: Int, end: Int, target: Int): Int {
        System.arraycopy(data, start, packed, target, end - start)
        size = target + end - start
        return KrakenDecoder.STARTS_NEW or KrakenDecoder.STORED
    }

    /** Finds the best literals and matches for a half. Null when the first try is not smaller than the half. */
    private fun findCommands(end: Int): KrakenHalf? {
        val useEarlier = hasEarlier
        hasEarlier = false

        val start = writer.firstLiteral
        var best: KrakenHalf? = null
        for (shortest in SHORTEST_MATCHES) {
            greedyParser.parse(start, end, shortest, commands)
            val half = writer.compare(commands, true)
            if (best == null && half.size >= writer.length) return null
            if (best == null || half.score < best.score) {
                best = half
                commands = bestCommands
                bestCommands = half.commands
            }
        }
        if (best == null) return null

        statistics.count(best.commands, data, start, end)
        if (useEarlier) statistics.mix(earlier, best.differences == earlierDifferences) else statistics.fade()

        optimalParser.parse(start, end, statistics, best.differences, optimalCommands)
        if (optimalCommands.count == 0) return best
        val optimal = writer.compare(optimalCommands, false)
        if (optimal.score >= best.score) return best
        earlier.count(optimalCommands, data, start, end)
        hasEarlier = true
        earlierDifferences = optimal.differences
        return optimal
    }

    private companion object {
        /** Halves with at most this many bytes have no matches. */
        const val LONGEST_WITHOUT_MATCHES = 128

        /** Shorter halves are stored when the block has several byte values. */
        const val SHORTEST_PACKED = 32

        /** The shortest new matches of the quick results. */
        val SHORTEST_MATCHES = intArrayOf(4, 3, 8)
    }
}
