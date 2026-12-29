// Ported from LibProsperoPkg - A library for building and inspecting PS5 packages.
// Copyright (C) 2026 SvenGDK
// License: GNU General Public License, version 3
package com.psmultitools.core.builder

/**
 * The quick way to split a half into literals and matches. It takes the best match of a position, but looks one and two positions ahead for a better
 * one first. The encoder uses it with three different shortest lengths. The best of the three results is the start for [KrakenOptimalParser].
 */
internal class KrakenGreedyParser(private val block: KrakenBlock) {
    private var limit = 0
    private var shortest = 0
    private val last = KrakenLastDistances()

    // The match that find() found last. Without a match the length is 0.
    private var length = 0
    private var distance = 0
    private var slot = 0

    /**
     * Splits the bytes from [start] to [end].
     * @param start The first byte that is not stored in front of the commands.
     * @param shortest The shortest match with a new distance.
     */
    fun parse(start: Int, end: Int, shortest: Int, commands: KrakenCommands) {
        this.shortest = shortest
        limit = end - KrakenFormat.LITERALS_AT_END
        last.reset()
        commands.clear()

        val lastStart = end - KrakenFormat.NO_START_AT_END
        var literals = start
        var position = start
        while (position < lastStart) {
            find(position, position - literals)
            if (length == 0) {
                position++
                continue
            }

            var bestLength = length
            var bestDistance = distance
            var bestSlot = slot
            var bestValue = valueOfMatch()
            while (position + 1 < lastStart) {
                find(position + 1, position + 1 - literals)
                var value = valueOfMatch()
                if (value >= bestValue + 5) {
                    position++
                } else {
                    if (position + 2 >= lastStart) break
                    find(position + 2, position + 2 - literals)
                    value = valueOfMatch()
                    if (value < bestValue + 8) break
                    position += 2
                }
                bestLength = length
                bestDistance = distance
                bestSlot = slot
                bestValue = value
            }

            // At the start of the half all last distances are the same. The second one is used then.
            if (position == start && bestSlot == 0) bestSlot = 1
            commands.add(KrakenCommand.of(position - literals, bestLength, bestDistance, bestSlot))
            last.use(bestSlot, bestDistance)
            position += bestLength
            literals = position
        }
    }

    /** What the match is worth, roughly in quarters of a byte: 4 for each byte, less the bits that a new distance needs. */
    private fun valueOfMatch() = when {
        length == 0 -> Int.MIN_VALUE / 2
        slot < KrakenFormat.NEW_DISTANCE -> length * 4
        else -> length * 4 - (34 - distance.countLeadingZeroBits())
    }

    /** Finds the best match of a position. */
    private fun find(position: Int, literals: Int) {
        // The last distances first. Two bytes are enough because no distance has to be stored.
        distance = last.first
        slot = 0
        length = block.countEqual(position, distance, limit)
        tryKnown(position, last.second, 1)
        tryKnown(position, last.third, 2)
        if (length >= 4) return

        var shortest = shortest
        if (literals > MANY_LITERALS) {
            shortest++
            if (length < 3) length = 0
        }

        val matches = block.matches
        var bestLength = 0
        var bestDistance = 0
        var pair = position * KrakenBlock.NUMBERS
        val end = pair + KrakenBlock.NUMBERS
        while (pair < end && matches[pair] >= shortest) {
            val stored = KrakenBlock.storedDistance(matches[pair + 1])
            val count = if (stored == matches[pair + 1]) minOf(matches[pair], limit - position) else block.countEqual(position, stored, limit)
            if (count >= shortest && isNearEnough(count, stored) && isBetter(count, stored, bestLength, bestDistance)) {
                bestLength = count
                bestDistance = stored
            }
            pair += 2
        }

        // A new distance has to win some bytes, the more the farther it goes back.
        val more = if (bestDistance >= 0x10000) 4 else if (bestDistance >= 0x400) 3 else 2
        if (length < 2 || bestLength >= length + more) {
            length = bestLength
            distance = bestDistance
            slot = KrakenFormat.NEW_DISTANCE
        }
    }

    private fun tryKnown(position: Int, distance: Int, slot: Int) {
        val count = block.countEqual(position, distance, limit)
        if (count <= length) return
        length = count
        this.distance = distance
        this.slot = slot
    }

    /** A short match does not pay when its distance is large. */
    private fun isNearEnough(length: Int, distance: Int) = when (length) {
        3 -> distance < 0x4000
        4 -> distance < 0x20000
        else -> true
    }

    /**
     * The longer match is better, and the nearer one when both have the same length. One byte more is not worth a distance that is more than 128
     * times as large.
     */
    private fun isBetter(length: Int, distance: Int, bestLength: Int, bestDistance: Int) =
        length > bestLength + 1 || length == bestLength + 1 && distance shr 7 <= bestDistance || length == bestLength && distance < bestDistance

    private companion object {
        /** With more literals than this in front of it, a match has to be one byte longer. */
        const val MANY_LITERALS = 55
    }
}
