// Part of LibAtrac9 by Alex Barney (MIT License, see LICENSE.txt), https://github.com/Thealexbarney/LibAtrac9
package com.psmultitools.core.sound.atrac9

/** Turns the frequencies of a frame into samples. Neighbouring frames overlap, so it keeps one half of the last result. */
internal class Mdct(private val bits: Int) {
    private val size = 1 shl bits
    private val window = Tables.window(bits, size)
    private val previous = DoubleArray(size)
    private val transformed = DoubleArray(size)
    private val work = DoubleArray(size)

    /** Forgets the last frame. */
    fun reset() = previous.fill(0.0)

    fun inverse(input: DoubleArray, output: DoubleArray, start: Int) {
        dct4(input, transformed)
        val half = size / 2
        for (i in 0 until half) {
            output[start + i] = window[i] * transformed[i + half] + previous[i]
            output[start + i + half] = window[i + half] * -transformed[size - 1 - i] - previous[i + half]
            previous[i] = window[size - 1 - i] * -transformed[half - i - 1]
            previous[i + half] = window[half - i - 1] * transformed[i]
        }
    }

    /** Discrete cosine transform of type 4. */
    private fun dct4(input: DoubleArray, output: DoubleArray) {
        val work = work
        var sines = sineTables[bits]
        var cosines = cosineTables[bits]
        for (i in 0 until size / 2) {
            val a = input[i * 2]
            val b = input[size - 1 - i * 2]
            val sine = sines[i]
            val cosine = cosines[i]
            work[i * 2] = a * cosine + b * sine
            work[i * 2 + 1] = a * sine - b * cosine
        }
        for (step in 0 until bits - 1) {
            val blockSize = 1 shl (bits - 1 - step)
            sines = sineTables[bits - 2 - step]
            cosines = cosineTables[bits - 2 - step]
            for (block in 0 until (1 shl step)) {
                val start = block * blockSize * 2
                for (i in 0 until blockSize / 2) {
                    val front = start + i * 2
                    val back = front + blockSize
                    val a = work[front] - work[back]
                    val b = work[front + 1] - work[back + 1]
                    val sine = sines[i]
                    val cosine = cosines[i]
                    work[front] += work[back]
                    work[front + 1] += work[back + 1]
                    work[back] = a * cosine + b * sine
                    work[back + 1] = a * sine - b * cosine
                }
            }
        }
        val order = orders[bits]
        for (i in 0 until size) output[i] = work[order[i]]
    }

    private companion object {
        const val MAX_BITS = 8

        val sineTables = Array(MAX_BITS + 1) { bits -> DoubleArray(1 shl bits) { StrictMath.sin(angle(it, 1 shl bits)) } }
        val cosineTables = Array(MAX_BITS + 1) { bits -> DoubleArray(1 shl bits) { StrictMath.cos(angle(it, 1 shl bits)) } }

        /** Where the result of the butterflies has each number. */
        val orders = Array(MAX_BITS + 1) { bits -> IntArray(1 shl bits) { if (bits == 0) 0 else Integer.reverse(it xor (it / 2)) ushr (32 - bits) } }

        fun angle(index: Int, size: Int): Double = Math.PI * (4 * index + 1) / (4 * size)
    }
}
