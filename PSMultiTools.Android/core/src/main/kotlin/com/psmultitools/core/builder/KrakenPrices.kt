// Ported from LibProsperoPkg - A library for building and inspecting PS5 packages.
// Copyright (C) 2026 SvenGDK
// License: GNU General Public License, version 3
package com.psmultitools.core.builder

/**
 * Estimates how many bits a literal, a distance or a command needs. The estimates come from the counts of the values so far. All prices are whole
 * numbers in 1/32 bit, so every device gets the same result.
 */
internal class KrakenPrices {
    /** True when the literals are stored as differences. */
    var differences = false

    private val literals = IntArray(VALUES)
    private val commands = IntArray(VALUES)
    private val lengths = IntArray(VALUES)
    private val distances = IntArray(VALUES)

    /** The prices of all commands with short matches. A row has the lengths from 2 on, and [rowOf] tells which one belongs to a command. */
    val table = IntArray(16 * LONGEST_IN_TABLE)

    /** Makes new prices from the counts. */
    fun update(statistics: KrakenStatistics) {
        val counts = statistics.counts
        update(literals, counts, if (differences) KrakenStatistics.DIFFERENCES else KrakenStatistics.LITERALS, 0)
        update(commands, counts, KrakenStatistics.COMMANDS, COMMAND_EXTRA)
        update(lengths, counts, KrakenStatistics.LENGTHS, LENGTH_EXTRA)
        update(distances, counts, KrakenStatistics.DISTANCES, DISTANCE_EXTRA)

        for (row in 0 until 16) {
            val first = row and 3 or (row shr 2 shl 6)
            var place = row * LONGEST_IN_TABLE
            for (length in 0 until KrakenFormat.LONG_MATCH - 2) table[place++] = commands[first or (length shl 2)]
            val price = commands[first or (15 shl 2)]
            for (rest in 0 until LONGEST_IN_TABLE - (KrakenFormat.LONG_MATCH - 2)) table[place++] = price + lengths[rest]
        }
    }

    /**
     * The price of a value is the number of bits its probability asks for. All values get the same price when they are nearly equally frequent.
     */
    private fun update(prices: IntArray, counts: IntArray, start: Int, extra: Int) {
        var total = 0
        for (i in start until start + VALUES) total += counts[i]
        total = total * 4 + VALUES

        val whole = logOfReciprocal(total)
        var sum = 0L
        for (i in prices.indices) {
            val count = counts[start + i] * 4 + 1
            val price = (logOfReciprocal(count) - whole) shr 8
            sum += price.toLong() * count
            prices[i] = price + extra
        }
        if (sum > (8L * BIT - 1) * total) prices.fill(8 * BIT + extra)
    }

    /** The price of the literal at [position]. */
    fun ofLiteral(data: ByteArray, position: Int, distance: Int) =
        literals[(if (differences) data[position] - data[position - distance] else data[position].toInt()) and 0xFF]

    /** The price of several literals. */
    fun ofLiterals(data: ByteArray, start: Int, count: Int, distance: Int): Int {
        var sum = 0
        for (i in start until start + count) sum += ofLiteral(data, i, distance)
        return sum
    }

    /** What the number of literals in front of a match costs besides the command. */
    fun ofLiteralCount(count: Int) = if (count < KrakenFormat.MANY_LITERALS) 0 else ofLength(count - KrakenFormat.MANY_LITERALS)

    /** The price of a new distance. */
    fun ofDistance(distance: Int): Int {
        val code = KrakenFormat.codeOf(distance)
        return distances[code] + KrakenFormat.lowBitsOf(code) * BIT
    }

    /** The price of a command. A new distance is not part of it. */
    fun ofCommand(literals: Int, length: Int, slot: Int): Int {
        val price = commands[KrakenFormat.commandOf(literals, length, slot)]
        return if (length < KrakenFormat.LONG_MATCH) price else price + ofLength(length - KrakenFormat.LONG_MATCH)
    }

    private fun ofLength(value: Int): Int {
        if (value < KrakenFormat.LONG_LENGTH) return lengths[value]
        val bits = 2 * log2((value - KrakenFormat.LONG_LENGTH shr 6) + 1) + 7
        return lengths[KrakenFormat.LONG_LENGTH] + bits * BIT
    }

    companion object {
        private const val VALUES = 256
        private const val BIT = 32

        // Every command and distance costs a bit more than its bits. That keeps the number of commands low.
        private const val COMMAND_EXTRA = 18
        private const val LENGTH_EXTRA = 12
        private const val DISTANCE_EXTRA = 36

        /** Matches with fewer bytes than this have their prices in the table. */
        const val LONGEST_IN_TABLE = 128

        /** The place in the table of the first price for commands with this number of literals and this slot. It belongs to a match of 2 bytes. */
        fun rowOf(literals: Int, slot: Int) = (slot shl 2 or minOf(literals, KrakenFormat.MANY_LITERALS)) * LONGEST_IN_TABLE

        private fun log2(value: Int) = 31 - value.countLeadingZeroBits()

        /** The binary logarithm of 2^32 / [value] in steps of 1/8192. */
        private fun logOfReciprocal(value: Int): Int {
            val zeros = value.countLeadingZeroBits()
            val fraction = value shl zeros shl 1
            val i = fraction ushr 26
            val part = fraction ushr 10 and 0xFFFF
            val low = LOGS[i]
            return (zeros + 1 shl 13) - low - ((LOGS[i + 1] - low) * part + 0x8000 shr 16)
        }

        /** The binary logarithms of 1, 1 1/64, 1 2/64 ... 2 in steps of 1/8192. */
        private val LOGS = intArrayOf(
            0x0000, 0x00B7, 0x016C, 0x021D, 0x02CC, 0x0379, 0x0423, 0x04CB, 0x0570, 0x0613, 0x06B4, 0x0752, 0x07EF, 0x088A, 0x0922, 0x09B9,
            0x0A4D, 0x0AE0, 0x0B71, 0x0C00, 0x0C8E, 0x0D1A, 0x0DA4, 0x0E2D, 0x0EB4, 0x0F39, 0x0FBD, 0x1040, 0x10C1, 0x1141, 0x11BF, 0x123C,
            0x12B8, 0x1332, 0x13AC, 0x1424, 0x149A, 0x1510, 0x1585, 0x15F8, 0x166A, 0x16DB, 0x174B, 0x17BA, 0x1828, 0x1895, 0x1901, 0x196C,
            0x19D6, 0x1A3F, 0x1AA7, 0x1B0E, 0x1B75, 0x1BDA, 0x1C3F, 0x1CA2, 0x1D05, 0x1D67, 0x1DC9, 0x1E29, 0x1E89, 0x1EE8, 0x1F46, 0x1FA3,
            0x2000,
        )
    }
}
