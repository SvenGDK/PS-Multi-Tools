/*
 * The numbers in this file and the arithmetic of the whole JPEG XR decoder follow jxrlib, the reference program for this format:
 *
 * Copyright © Microsoft Corp.
 * All rights reserved.
 *
 * Redistribution and use in source and binary forms, with or without
 * modification, are permitted provided that the following conditions are met:
 *
 * - Redistributions of source code must retain the above copyright notice,
 *   this list of conditions and the following disclaimer.
 * - Redistributions in binary form must reproduce the above copyright notice,
 *   this list of conditions and the following disclaimer in the documentation
 *   and/or other materials provided with the distribution.
 *
 * THIS SOFTWARE IS PROVIDED BY THE COPYRIGHT HOLDERS AND CONTRIBUTORS "AS IS"
 * AND ANY EXPRESS OR IMPLIED WARRANTIES, INCLUDING, BUT NOT LIMITED TO, THE
 * IMPLIED WARRANTIES OF MERCHANTABILITY AND FITNESS FOR A PARTICULAR PURPOSE
 * ARE DISCLAIMED. IN NO EVENT SHALL THE COPYRIGHT HOLDER OR CONTRIBUTORS BE
 * LIABLE FOR ANY DIRECT, INDIRECT, INCIDENTAL, SPECIAL, EXEMPLARY, OR
 * CONSEQUENTIAL DAMAGES (INCLUDING, BUT NOT LIMITED TO, PROCUREMENT OF
 * SUBSTITUTE GOODS OR SERVICES; LOSS OF USE, DATA, OR PROFITS; OR BUSINESS
 * INTERRUPTION) HOWEVER CAUSED AND ON ANY THEORY OF LIABILITY, WHETHER IN
 * CONTRACT, STRICT LIABILITY, OR TORT (INCLUDING NEGLIGENCE OR OTHERWISE)
 * ARISING IN ANY WAY OUT OF THE USE OF THIS SOFTWARE, EVEN IF ADVISED OF THE
 * POSSIBILITY OF SUCH DAMAGE.
 */
package com.psmultitools.core.imaging

/** Code tables, orders and positions of the JPEG XR format. */
internal object JpegXrTables {
    /** Bits that [runs] looks at. */
    const val RUN_BITS = 7

    /**
     * The codes by number of symbols, one or more tables each. Every symbol has two numbers: the code and its length.
     * The changes tell how a symbol moves the balance that selects the next table.
     */
    val codes4 = JpegXrCodes(arrayOf(intArrayOf(1, 1, 1, 2, 0, 3, 1, 3)), emptyArray())

    val codes5 = JpegXrCodes(arrayOf(intArrayOf(1, 1, 1, 2, 1, 3, 0, 4, 1, 4), intArrayOf(1, 1, 0, 3, 1, 3, 2, 3, 3, 3)), arrayOf(intArrayOf(0, -1, 0, 1, 1)))

    val codes6 = JpegXrCodes(
        arrayOf(
            intArrayOf(1, 1, 0, 5, 1, 3, 1, 5, 1, 2, 1, 4), intArrayOf(1, 2, 0, 4, 2, 2, 1, 4, 3, 2, 1, 3),
            intArrayOf(0, 4, 1, 4, 1, 2, 2, 2, 3, 2, 1, 3), intArrayOf(0, 5, 1, 5, 1, 2, 1, 1, 1, 4, 1, 3),
        ),
        arrayOf(intArrayOf(-1, 1, 1, 1, 0, 1), intArrayOf(-2, 0, 0, 2, 0, 0), intArrayOf(-1, -1, 0, 1, -2, 0)),
    )

    val codes7 = JpegXrCodes(
        arrayOf(intArrayOf(1, 2, 2, 2, 3, 2, 1, 3, 1, 4, 0, 5, 1, 5), intArrayOf(1, 1, 1, 2, 1, 3, 1, 4, 1, 5, 0, 6, 1, 6)), arrayOf(intArrayOf(1, 0, -1, -1, -1, -1, -1)),
    )

    val codes8 = JpegXrCodes(arrayOf(intArrayOf(2, 2, 1, 3, 1, 5, 1, 4, 3, 2, 2, 3, 0, 5, 3, 3)), emptyArray())

    val codes9 = JpegXrCodes(
        arrayOf(intArrayOf(2, 3, 0, 5, 2, 4, 1, 5, 2, 5, 1, 1, 3, 3, 3, 5, 3, 4), intArrayOf(1, 1, 1, 3, 2, 3, 1, 4, 1, 6, 3, 3, 1, 5, 0, 7, 1, 7)),
        arrayOf(intArrayOf(2, 2, 1, 1, -1, -2, -2, -2, -3)),
    )

    val codes12 = JpegXrCodes(
        arrayOf(
            intArrayOf(1, 5, 1, 6, 0, 7, 1, 7, 4, 5, 2, 3, 5, 5, 1, 1, 6, 5, 1, 4, 7, 5, 3, 3),
            intArrayOf(2, 4, 2, 5, 0, 6, 1, 6, 3, 4, 2, 3, 3, 5, 3, 2, 3, 3, 4, 3, 1, 5, 5, 3),
            intArrayOf(3, 2, 1, 3, 0, 7, 1, 7, 1, 5, 2, 3, 2, 7, 3, 3, 4, 3, 5, 3, 3, 7, 1, 4),
            intArrayOf(1, 3, 3, 2, 0, 7, 1, 5, 2, 5, 2, 3, 1, 7, 3, 3, 3, 5, 4, 3, 1, 6, 5, 3),
            intArrayOf(2, 3, 1, 1, 1, 7, 1, 4, 2, 7, 3, 3, 0, 8, 2, 4, 3, 7, 3, 4, 1, 8, 1, 5),
        ),
        arrayOf(
            intArrayOf(1, 1, 1, 1, 1, 0, 0, -1, 2, 1, 0, 0),
            intArrayOf(2, 2, -1, -1, -1, 0, -2, -1, 0, 0, -2, -1),
            intArrayOf(-1, 1, 0, 2, 0, 0, 0, 0, -2, 0, 1, 1),
            intArrayOf(0, 1, 0, 1, -2, 0, -1, -1, -2, -1, -2, -2),
        ),
    )

    /** Number of zeros before the next coefficient by the free places (0 to 14) and the next 7 bits: the length of the code in the lowest byte, above it the number. */
    val runs = buildRuns()

    /** Start of a level by its symbol, and the number of bits that are added to it. Symbol 6 has its own code. */
    val levelStart = intArrayOf(2, 3, 4, 6, 10, 14)

    val levelBits = intArrayOf(0, 0, 1, 2, 2, 2)

    /** First order of the coefficients in a block (position by number), for both directions and for the low frequencies. */
    val horizontalScan = intArrayOf(0, 5, 10, 12, 1, 2, 8, 4, 6, 9, 3, 14, 13, 7, 11, 15)

    val verticalScan = intArrayOf(0, 10, 2, 12, 5, 9, 4, 8, 1, 13, 6, 15, 14, 3, 11, 7)

    val lowScan = intArrayOf(0, 1, 4, 5, 2, 8, 6, 9, 3, 12, 10, 7, 13, 11, 14, 15)

    /** The low frequencies of both small chroma planes in one order, the second plane starts at 16. The number of free places belongs to the code, so the order ends at place 15. */
    val lowScan420 = intArrayOf(0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 1, 17, 2, 18, 3, 19)

    val lowScan422 = intArrayOf(0, 0, 4, 20, 1, 17, 2, 18, 3, 19, 5, 21, 6, 22, 7, 23)

    /** Order of the coefficients 1 to 15 for the lowest bits, which are stored without a code. */
    val plainOrder = intArrayOf(5, 1, 6, 10, 12, 8, 14, 2, 4, 3, 7, 9, 13, 11, 15)

    /** Place of a low frequency of a macroblock in the coefficients of all its blocks. */
    val lowPlaces = intArrayOf(0, 128, 64, 208, 32, 240, 48, 224, 16, 192, 80, 144, 112, 176, 96, 160)

    val lowPlaces420 = intArrayOf(0, 32, 16, 48)

    val lowPlaces422 = intArrayOf(0, 64, 16, 80, 32, 96, 48, 112)

    /** Start of the blocks of a macroblock in the order of the file: always four blocks that form a square. */
    val blocks = intArrayOf(0, 64, 16, 80, 128, 192, 144, 208, 32, 96, 48, 112, 160, 224, 176, 240)

    val blocks420 = intArrayOf(0, 32, 16, 48)

    val blocks422 = intArrayOf(0, 64, 16, 80, 32, 96, 48, 112)

    private fun buildRuns(): IntArray {
        val start = intArrayOf(1, 2, 3, 5, 7, 1, 2, 3, 5, 7, 1, 2, 3, 4, 5)
        val more = intArrayOf(0, 0, 1, 1, 3, 0, 0, 1, 1, 2, 0, 0, 0, 0, 1)
        val codes = codes5.lookups[0]
        val runs = IntArray(15 shl RUN_BITS)
        for (free in 1..14) for (next in 0 until (1 shl RUN_BITS)) {
            var length = 0
            var run = 1
            if (free < 5) {
                // One bit for each step, the last step needs none.
                while (run < free && next and (1 shl (RUN_BITS - 1 - length++)) == 0) run++
            } else {
                val entry = codes[next shl (8 - RUN_BITS)]
                val symbol = ((entry shr 8) and 255) + (if (free >= 11) 0 else if (free >= 7) 5 else 10)
                length = entry and 255
                run = start[symbol] + ((next shr (RUN_BITS - length - more[symbol])) and ((1 shl more[symbol]) - 1))
                length += more[symbol]
            }
            runs[(free shl RUN_BITS) or next] = (run shl 8) or length
        }
        // No place is free: only damaged files get here, the number leads out of the block.
        runs.fill(16 shl 8, 0, 1 shl RUN_BITS)
        return runs
    }
}

/**
 * The code tables for one number of symbols, ready for a lookup by the next 8 bits.
 * With more than two tables there is one balance for the step down and one for the step up.
 */
internal class JpegXrCodes(codes: Array<IntArray>, changes: Array<IntArray>) {
    val hasTwoBalances = codes.size > 2

    /** One table per code: length of the code in the lowest byte, then the symbol and the changes of both balances. */
    val lookups = Array(codes.size) { number ->
        val code = codes[number]
        val down = if (changes.isEmpty()) null else changes[(number - 1).coerceIn(0, changes.size - 1)]
        val up = if (changes.isEmpty()) null else changes[number.coerceIn(0, changes.size - 1)]
        val lookup = IntArray(256)
        for (symbol in 0 until code.size / 2) {
            val length = code[symbol * 2 + 1]
            val first = code[symbol * 2] shl (8 - length)
            lookup.fill(length or (symbol shl 8) or (((down?.get(symbol) ?: 0) and 255) shl 16) or ((up?.get(symbol) ?: 0) shl 24), first, first + (1 shl (8 - length)))
        }
        lookup
    }
}

/** A code that follows the picture: the balance of the symbols decides now and then which of its tables is used. */
internal class JpegXrAdaptiveCode(private val codes: JpegXrCodes) {
    private var number = 0

    @JvmField var lookup = codes.lookups[0]
    @JvmField var balance = 0
    @JvmField var secondBalance = 0

    fun reset() {
        select(if (codes.hasTwoBalances) 1 else 0)
    }

    fun adapt() {
        val up = if (codes.hasTwoBalances) secondBalance else balance
        if (number > 0 && balance < -LIMIT) select(number - 1)
        else if (number < codes.lookups.size - 1 && up > LIMIT) select(number + 1)
        else {
            balance = balance.coerceIn(-HIGHEST, HIGHEST)
            secondBalance = secondBalance.coerceIn(-HIGHEST, HIGHEST)
        }
    }

    private fun select(next: Int) {
        number = next
        lookup = codes.lookups[next]
        balance = 0
        secondBalance = 0
    }

    private companion object {
        const val LIMIT = 8
        const val HIGHEST = 64
    }
}
