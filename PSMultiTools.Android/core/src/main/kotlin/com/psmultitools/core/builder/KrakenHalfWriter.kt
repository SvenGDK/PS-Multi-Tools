// Ported from LibProsperoPkg - A library for building and inspecting PS5 packages.
// Copyright (C) 2026 SvenGDK
// License: GNU General Public License, version 3
package com.psmultitools.core.builder

/** The commands of a half and how their arrays are stored. */
internal class KrakenHalf(
    val commands: KrakenCommands,
    /** True when the literals are stored as differences. */
    val differences: Boolean,
    /** The codes of the four arrays, null for stored ones. */
    val codes: List<KrakenArrayCode?>,
    val size: Int,
    /** The size and the price of the time that decoding takes. The lowest score is the best. */
    val score: Float,
)

/** Turns the commands of a half into bytes. Most results are only compared, so their size is calculated first and only the best one is written. */
internal class KrakenHalfWriter(private val block: KrakenBlock) {
    private val codeLengths = KrakenCodeLengths()

    // The arrays of the commands that were collected last.
    private val literals = ByteArray(KrakenFormat.HALF_SIZE)
    private val differences = ByteArray(KrakenFormat.HALF_SIZE)
    private val commandBytes = ByteArray(KrakenFormat.HALF_SIZE / 2)
    private val distanceBytes = ByteArray(KrakenFormat.HALF_SIZE / 2)
    private val lengthBytes = ByteArray(KrakenFormat.HALF_SIZE / 2)
    private var literalCount = 0
    private var distanceCount = 0
    private var lengthCount = 0

    // The bits behind the arrays.
    private val distanceBits = KrakenTwoWayBits()
    private val lengthBits = KrakenTwoWayBits()

    private var start = 0
    private var end = 0

    /** The first literal. The bytes in front of it are stored as they are. */
    var firstLiteral = 0
        private set

    /** Size of the half. */
    val length get() = end - start

    fun select(start: Int, end: Int) {
        this.start = start
        this.end = end
        firstLiteral = if (start == 0) KrakenFormat.BYTES_IN_FRONT else start
    }

    /**
     * Finds the best way to store the arrays of the commands.
     * @param quick See [KrakenCodeLengths.createCode].
     */
    fun compare(commands: KrakenCommands, quick: Boolean): KrakenHalf {
        collect(commands)
        val (areDifferences, literalCode) = chooseLiterals(quick)
        val codes = listOf(literalCode, findCode(commandBytes, commands.count, quick), findCode(distanceBytes, distanceCount, quick), findCode(lengthBytes, lengthCount, quick))
        val size = firstLiteral - start + sizeOfHeader + distanceBits.size + lengthBits.size +
            sizeOf(literalCount, codes[0]) + sizeOf(commands.count, codes[1]) + sizeOf(distanceCount, codes[2]) + sizeOf(lengthCount, codes[3])

        // Only the time for the literals counts.
        var time = literalCode?.time ?: KrakenArrayCode.timeOfCopy(literalCount)
        if (areDifferences) time += literalCount / 64f
        val score = size + KrakenArrayCode.PRICE_OF_TIME * maxOf(time, 0.125f * length + 90f)
        return KrakenHalf(commands, areDifferences, codes, size, score)
    }

    /** Size of the bytes that tell how large the last part is. */
    private val sizeOfHeader get() = if (lengthBits.size > 31) 2 else 1

    private fun sizeOf(count: Int, code: KrakenArrayCode?) = code?.size ?: (count + KrakenCodeLengths.STORED_HEADER)

    /** Finds the code for an array. Null when the array is better stored. */
    private fun findCode(array: ByteArray, size: Int, quick: Boolean): KrakenArrayCode? {
        if (size <= KrakenCodeLengths.LONGEST_STORED) return null
        return codeLengths.createCode(KrakenCodeLengths.count(array, 0, size), size, quick).takeIf { it.isWorthwhile(Float.MAX_VALUE) }
    }

    /** Decides whether the literals are stored as they are or as differences. Differences are only used when their array is coded. */
    private fun chooseLiterals(quick: Boolean): Pair<Boolean, KrakenArrayCode?> {
        val count = literalCount
        if (count <= KrakenCodeLengths.LONGEST_STORED_LITERALS) return false to null

        // An array that takes longer than this is stored.
        val longestTime = 0.57f * length - 15f

        // Decoding differences needs a little more time.
        val extra = KrakenArrayCode.PRICE_OF_TIME * count / 64

        val counts = KrakenCodeLengths.count(literals, 0, count)
        val differenceCounts = KrakenCodeLengths.count(differences, 0, count)
        val code: KrakenArrayCode
        if (quick) {
            val size = KrakenCodeLengths.estimateBits(counts, count) * 0.125f
            val differenceSize = KrakenCodeLengths.estimateBits(differenceCounts, count) * 0.125f
            if (differenceSize + extra < size) {
                val other = codeLengths.createCode(differenceCounts, count, true)
                if (other.isWorthwhile(longestTime) && other.score + (extra - 5f) <= count + KrakenCodeLengths.STORED_HEADER) return true to other
            }
            code = codeLengths.createCode(counts, count, true)
        } else {
            code = codeLengths.createCode(counts, count, false)
            val other = codeLengths.createCode(differenceCounts, count, false)
            val score = other.score + (extra - 5f)
            if (other.isWorthwhile(longestTime) && score <= count + KrakenCodeLengths.STORED_HEADER && (code.time > longestTime || code.estimate >= score)) {
                return true to other
            }
        }
        return false to code.takeIf { it.isWorthwhile(longestTime) }
    }

    /**
     * Writes the packed half and returns the end of it in [target].
     * @param streamSizes Gets the places of the stream sizes in [target].
     */
    fun write(half: KrakenHalf, target: ByteArray, targetStart: Int, streamSizes: MutableList<Int>): Int {
        collect(half.commands)
        System.arraycopy(block.data, start, target, targetStart, firstLiteral - start)
        var at = targetStart + firstLiteral - start

        val more = lengthBits.size
        if (sizeOfHeader == 1) {
            target[at++] = (0x80 or more).toByte()
        } else {
            target[at++] = (0xA0 or (more and 31)).toByte()
            target[at++] = ((more shr 5) - 1).toByte()
        }

        at = writeArray(if (half.differences) differences else literals, literalCount, half.codes[0], target, at, streamSizes)
        at = writeArray(commandBytes, half.commands.count, half.codes[1], target, at, streamSizes)
        at = writeArray(distanceBytes, distanceCount, half.codes[2], target, at, streamSizes)
        at = writeArray(lengthBytes, lengthCount, half.codes[3], target, at, streamSizes)

        for (i in 0 until half.commands.count) {
            val command = half.commands[i]
            writeLength(KrakenCommand.literals(command) - KrakenFormat.MANY_LITERALS)
            if (KrakenCommand.slot(command) == KrakenFormat.NEW_DISTANCE) {
                val distance = KrakenCommand.distance(command)
                val lowBits = KrakenFormat.lowBitsOf(KrakenFormat.codeOf(distance))
                distanceBits.next().write(KrakenFormat.lowPartOf(distance, lowBits), lowBits)
            }
            writeLength(KrakenCommand.length(command) - KrakenFormat.LONG_MATCH)
        }
        distanceBits.copyTo(target, at)
        at += distanceBits.size
        lengthBits.copyTo(target, at)
        return at + more
    }

    private fun writeLength(length: Int) {
        if (length >= KrakenFormat.LONG_LENGTH) lengthBits.next().writeNumber(length - KrakenFormat.LONG_LENGTH + 64, 7)
    }

    private fun writeArray(array: ByteArray, size: Int, code: KrakenArrayCode?, target: ByteArray, start: Int, streamSizes: MutableList<Int>): Int {
        if (code != null) {
            if (code.streamSizeAt > 0) streamSizes += start + code.streamSizeAt
            code.write(array, 0, target, start)
            return start + code.size
        }
        target[start] = (size shr 16).toByte()
        target[start + 1] = (size shr 8).toByte()
        target[start + 2] = size.toByte()
        System.arraycopy(array, 0, target, start + KrakenCodeLengths.STORED_HEADER, size)
        return start + KrakenCodeLengths.STORED_HEADER + size
    }

    /** Makes the arrays of the commands. */
    private fun collect(commands: KrakenCommands) {
        literalCount = 0
        distanceCount = 0
        lengthCount = 0
        distanceBits.clear()
        lengthBits.clear()

        var at = firstLiteral
        var distance = KrakenFormat.SMALLEST_DISTANCE
        for (i in 0 until commands.count) {
            val command = commands[i]
            val count = KrakenCommand.literals(command)
            val length = KrakenCommand.length(command)
            val slot = KrakenCommand.slot(command)
            addLiterals(at, count, distance)
            commandBytes[i] = KrakenFormat.commandOf(count, length, slot).toByte()
            addLength(count - KrakenFormat.MANY_LITERALS)
            distance = KrakenCommand.distance(command)
            if (slot == KrakenFormat.NEW_DISTANCE) {
                val code = KrakenFormat.codeOf(distance)
                distanceBytes[distanceCount++] = code.toByte()
                distanceBits.add(KrakenFormat.lowBitsOf(code))
            }
            addLength(length - KrakenFormat.LONG_MATCH)
            at += count + length
        }
        addLiterals(at, end - at, distance)
    }

    private fun addLiterals(start: Int, count: Int, distance: Int) {
        val data = block.data
        val literals = literals
        val differences = differences
        var at = literalCount
        for (i in start until start + count) {
            literals[at] = data[i]
            differences[at++] = (data[i] - data[i - distance]).toByte()
        }
        literalCount = at
    }

    private fun addLength(length: Int) {
        if (length < 0) return
        lengthBytes[lengthCount++] = minOf(length, KrakenFormat.LONG_LENGTH).toByte()
        if (length >= KrakenFormat.LONG_LENGTH) lengthBits.add(KrakenBitWriter.bitsOfNumber(length - KrakenFormat.LONG_LENGTH + 64, 7))
    }
}
