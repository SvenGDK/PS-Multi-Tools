// Ported from LibProsperoPkg - A library for building and inspecting PS5 packages.
// Copyright (C) 2026 SvenGDK
// License: GNU General Public License, version 3
package com.psmultitools.core.builder

/** The bytes of a block together with the matches of every position. A match never leaves its block. All arrays are used for every block again. */
internal class KrakenBlock {
    /** The caller fills it before [findMatches]. */
    val data = ByteArray(KrakenFormat.BLOCK_SIZE)

    var size = 0
        private set

    /** The four bytes from each position on, because comparing single bytes takes too long. There are zeros behind the block. */
    val words = IntArray(KrakenFormat.BLOCK_SIZE)

    /** Pairs of length and distance, [NUMBERS] for each position. A length of 0 ends the list. The lengths do not stop at the end of a half. */
    val matches = IntArray(KrakenFormat.BLOCK_SIZE * NUMBERS)

    private val matcher = KrakenMatcher(this)

    fun findMatches(size: Int) {
        this.size = size
        var word = 0
        for (i in size - 1 downTo 0) {
            word = (word shl 8) or (data[i].toInt() and 0xFF)
            words[i] = word
        }
        matcher.run()
    }

    /** Number of bytes at [position] that are the same as the ones [distance] bytes before them. Stops at [limit]. */
    fun countEqual(position: Int, distance: Int, limit: Int): Int {
        var earlier = position - distance
        if (earlier < 0) return 0
        val words = words
        var at = position
        while (at < limit) {
            val difference = words[at] xor words[earlier]
            if (difference != 0) return minOf(at + (difference.countTrailingZeroBits() shr 3), limit) - position
            at += 4
            earlier += 4
        }
        return limit - position
    }

    companion object {
        /** At most this many matches are known for a position, the longest one first. */
        const val MATCHES = 4

        /** Numbers in the table for each position: a length and a distance for each match. */
        const val NUMBERS = 2 * MATCHES

        /** Distances below 8 cannot be stored. A multiple of the distance repeats the same bytes, so the match uses the first one that can be stored. */
        private val LARGER = intArrayOf(0, 8, 8, 9, 8, 10, 12, 14)

        /** The distance to store for a match of the table. */
        fun storedDistance(distance: Int) = if (distance < KrakenFormat.SMALLEST_DISTANCE) LARGER[distance] else distance
    }
}
