// Ported from LibProsperoPkg - A library for building and inspecting PS5 packages.
// Copyright (C) 2026 SvenGDK
// License: GNU General Public License, version 3
package com.psmultitools.core.builder

/**
 * Numbers of a packed half with matches. A half has up to 128 KB, and this is how it looks when it is packed:
 *
 *     8 bytes      the first bytes as they are, only in the first half of a block
 *     1-2 bytes    0x80 and the size of the last part. Sizes above 31 need a second byte.
 *     array        literals: the bytes, or their differences to the bytes at the last distance
 *     array        commands
 *     array        distances, only the new ones
 *     array        lengths that do not fit into a command
 *     bits         the low bits of the distances
 *     bits         lengths that do not fit into a byte of the array
 *
 * An array is stored (3 bytes for the size, then the bytes) or coded, see [KrakenCodeLengths]. Both bit parts are read from both ends: entries
 * with an even number from the front, the others from the back.
 *
 * A command is one byte: 2 bits for the number of literals (3: the lengths have the rest), 4 bits for the length of the match less 2 (15: the
 * lengths have the rest) and 2 bits for the slot of the distance.
 */
internal object KrakenFormat {
    const val BLOCK_SIZE = 0x40000

    /** Size of the first half of a block. Smaller blocks have only one. */
    const val HALF_SIZE = 0x20000

    /** The first half of a block starts with this many bytes as they are. */
    const val BYTES_IN_FRONT = 8

    /** No match reaches the last bytes of a half. */
    const val LITERALS_AT_END = 8

    /** No match starts in the last bytes of a half. */
    const val NO_START_AT_END = 16

    /** A command has room for fewer literals than this. The lengths take the rest. */
    const val MANY_LITERALS = 3

    /** A command has room for shorter matches than this. The lengths take the rest. */
    const val LONG_MATCH = 17

    /** The largest value in the array of lengths. It stands for a value in the last part. */
    const val LONG_LENGTH = 255

    /** The smallest distance the format can store. All last distances have it at the start of a half. */
    const val SMALLEST_DISTANCE = 8

    /** The slot of a distance that the command brings along. The other slots are the last three distances. */
    const val NEW_DISTANCE = 3

    /** The byte of a command. */
    fun commandOf(literals: Int, length: Int, slot: Int) = minOf(literals, MANY_LITERALS) or (minOf(length, LONG_MATCH) - 2 shl 2) or (slot shl 6)

    /** The byte of a distance. It has the number of low bits less 4 in its upper half. */
    fun codeOf(distance: Int): Int {
        val value = distance + 248
        return (23 - value.countLeadingZeroBits() shl 4) or (value and 15)
    }

    /** Number of low bits that belong to a byte of [codeOf]. */
    fun lowBitsOf(code: Int) = (code shr 4) + 4

    fun lowPartOf(distance: Int, lowBits: Int) = (distance + 248 shr 4) and ((1 shl lowBits) - 1)
}

/**
 * Some literals and the match behind them in one number, because an object for each of them would need too much memory. A command starts where the
 * one before it ends.
 */
internal object KrakenCommand {
    private const val BITS = 18
    private const val MASK = (1 shl BITS) - 1
    private const val SLOT = 3 * BITS

    /** One more byte for the match of a command. */
    const val LONGER = 1L shl BITS

    /** The bits of a command. The ones above them are free. */
    const val ALL_BITS = (1L shl SLOT + 2) - 1

    fun of(literals: Int, length: Int, distance: Int, slot: Int) =
        literals.toLong() or (length.toLong() shl BITS) or (distance.toLong() shl 2 * BITS) or (slot.toLong() shl SLOT)

    fun literals(command: Long) = command.toInt() and MASK
    fun length(command: Long) = (command ushr BITS).toInt() and MASK
    fun distance(command: Long) = (command ushr 2 * BITS).toInt() and MASK
    fun slot(command: Long) = (command ushr SLOT).toInt() and 3
}

/** The commands of a half in their order. */
internal class KrakenCommands {
    private var values = LongArray(1 shl 12)

    var count = 0
        private set

    operator fun get(index: Int) = values[index]

    fun add(command: Long) {
        if (count == values.size) values = values.copyOf(2 * count)
        values[count++] = command
    }

    fun clear() {
        count = 0
    }

    /** Turns the order of the commands behind the first [start] ones around. */
    fun reverse(start: Int) = values.reverse(start, count)
}

/** The last three distances, the newest one first. */
internal class KrakenLastDistances {
    var first = 0
        private set
    var second = 0
        private set
    var third = 0
        private set

    fun reset() {
        first = KrakenFormat.SMALLEST_DISTANCE
        second = first
        third = first
    }

    /** Puts the distance of a command to the front. */
    fun use(slot: Int, distance: Int) {
        if (slot == 0) return
        if (slot != 1) third = second
        second = first
        first = distance
    }
}
