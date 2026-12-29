// Ported from LibProsperoPkg - A library for building and inspecting PS5 packages.
// Copyright (C) 2026 SvenGDK
// License: GNU General Public License, version 3
package com.psmultitools.core.builder

/**
 * Counts how often each byte occurs in the arrays of a half. The optimal parser starts with the counts of the best quick result, and adds its own
 * commands on the way.
 */
internal class KrakenStatistics {
    /** The counts of the five kinds in a row, see the constants. */
    val counts = IntArray(5 * VALUES)

    private val last = KrakenLastDistances()

    /** Counts all commands of a half and the literals behind the last one. Arrays that are too short for coding stay without counts. */
    fun count(commands: KrakenCommands, data: ByteArray, start: Int, end: Int) {
        counts.fill(0)
        last.reset()
        val behind = add(commands, 0, data, start, 1, last)
        addLiterals(data, behind, end, 1, last.first)

        for (kind in 0 until counts.size step VALUES) {
            var sum = 0
            for (i in kind until kind + VALUES) sum += counts[i]
            if (sum <= KrakenCodeLengths.LONGEST_STORED) counts.fill(0, kind, kind + VALUES)
        }
    }

    /**
     * Adds the commands from the one with the number [first] on. Returns the position behind them.
     * @param start Position of the first literal.
     * @param weight How much a value counts.
     * @param last The last distances in front of the commands. Afterwards the ones behind them.
     */
    fun add(commands: KrakenCommands, first: Int, data: ByteArray, start: Int, weight: Int, last: KrakenLastDistances): Int {
        val counts = counts
        var position = start
        for (i in first until commands.count) {
            val command = commands[i]
            val literals = KrakenCommand.literals(command)
            val length = KrakenCommand.length(command)
            val distance = KrakenCommand.distance(command)
            val slot = KrakenCommand.slot(command)
            addLiterals(data, position, position + literals, weight, last.first)
            counts[COMMANDS + KrakenFormat.commandOf(literals, length, slot)] += weight
            if (literals >= KrakenFormat.MANY_LITERALS) counts[LENGTHS + minOf(literals - KrakenFormat.MANY_LITERALS, KrakenFormat.LONG_LENGTH)] += weight
            if (length >= KrakenFormat.LONG_MATCH) counts[LENGTHS + minOf(length - KrakenFormat.LONG_MATCH, KrakenFormat.LONG_LENGTH)] += weight
            if (slot == KrakenFormat.NEW_DISTANCE) counts[DISTANCES + KrakenFormat.codeOf(distance)] += weight
            last.use(slot, distance)
            position += literals + length
        }
        return position
    }

    private fun addLiterals(data: ByteArray, start: Int, end: Int, weight: Int, distance: Int) {
        val counts = counts
        for (i in start until end) {
            counts[data[i].toInt() and 0xFF] += weight
            counts[DIFFERENCES + (data[i] - data[i - distance] and 0xFF)] += weight
        }
    }

    /** Lowers all counts, so the commands that follow soon count more. */
    fun fade() {
        for (i in counts.indices) counts[i] = (counts[i] shr 4) + 1
    }

    /**
     * Mixes the counts with the ones of the half in front of this one, and lowers them.
     * @param sameLiterals True when both halves store their literals the same way. Otherwise the literals are not mixed.
     */
    fun mix(earlier: KrakenStatistics, sameLiterals: Boolean) {
        for (i in counts.indices) {
            counts[i] = if (i < COMMANDS && !sameLiterals) (counts[i] shr 4) + 1 else (counts[i] + earlier.counts[i] shr 5) + 1
        }
    }

    companion object {
        const val VALUES = 256

        /** Literals as they are. */
        const val LITERALS = 0

        /** Literals as differences to the bytes at the last distance. */
        const val DIFFERENCES = VALUES
        const val COMMANDS = 2 * VALUES
        const val LENGTHS = 3 * VALUES

        /** The bytes of the new distances. */
        const val DISTANCES = 4 * VALUES
    }
}
