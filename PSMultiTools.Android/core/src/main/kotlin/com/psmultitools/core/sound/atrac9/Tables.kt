// Part of LibAtrac9 by Alex Barney (MIT License, see LICENSE.txt), https://github.com/Thealexbarney/LibAtrac9
package com.psmultitools.core.sound.atrac9

/** Numbers that the format defines. A unit is a group of neighbouring frequencies with one scale factor. */
internal object Tables {
    val sampleRates = intArrayOf(11025, 12000, 16000, 22050, 24000, 32000, 44100, 48000, 44100, 48000, 64000, 88200, 96000, 128000, 176400, 192000)
    val frameSamplesPower = intArrayOf(6, 6, 7, 7, 7, 8, 8, 8, 6, 6, 7, 7, 7, 8, 8, 8)

    /** Highest number of bands for each sample rate. */
    val maxBandCount = intArrayOf(8, 8, 12, 12, 12, 18, 18, 18, 8, 8, 12, 12, 12, 16, 16, 16)

    /** Number of units for a number of bands. */
    val bandsToUnits = intArrayOf(0, 4, 8, 10, 12, 13, 14, 15, 16, 18, 20, 21, 22, 23, 24, 25, 26, 28, 30)

    /** Frequencies in a unit. */
    val unitSize = intArrayOf(2, 2, 2, 2, 2, 2, 2, 2, 4, 4, 4, 4, 8, 8, 8, 8, 8, 8, 8, 8, 16, 16, 16, 16, 16, 16, 16, 16, 16, 16)

    /** First frequency of a unit, with the end of the last one. */
    val unitStart = intArrayOf(0, 2, 4, 6, 8, 10, 12, 14, 16, 20, 24, 28, 32, 40, 48, 56, 64, 72, 80, 88, 96, 112, 128, 144, 160, 176, 192, 208, 224, 240, 256)

    /** Code book of a unit, by its size. */
    val unitBook = intArrayOf(0, 0, 0, 0, 0, 0, 0, 0, 1, 1, 1, 1, 2, 2, 2, 2, 2, 2, 2, 2, 3, 3, 3, 3, 3, 3, 3, 3, 3, 3)

    // StrictMath gives the same result on every phone.
    val spectrumScale = DoubleArray(32) { StrictMath.pow(2.0, (it - 15).toDouble()) }
    val stepSize = DoubleArray(16) { 2.0 / ((1 shl (it + 1)) - 1) }
    val fineStepSize = DoubleArray(16) { stepSize[it] / 65535 }

    /** Windows for frames of 64, 128 and 256 samples. */
    private val windows = Array(3) { window(1 shl (it + 6)) }

    fun window(frameSamplesPower: Int, frameSamples: Int): DoubleArray = windows[frameSamplesPower - 6].also { check(it.size == frameSamples) }

    private fun window(size: Int): DoubleArray {
        val rise = DoubleArray(size) { (StrictMath.sin(((it + 0.5) / size - 0.5) * Math.PI) + 1.0) * 0.5 }
        return DoubleArray(size) { rise[it] / (rise[size - 1 - it] * rise[size - 1 - it] + rise[it] * rise[it]) }
    }

    private val longestCurve = intArrayOf(
        1, 1, 1, 1, 2, 2, 2, 2, 3, 3, 3, 4, 4, 5, 5, 6, 7, 8, 9, 10, 11, 12, 13, 15,
        16, 18, 19, 20, 21, 22, 23, 24, 25, 26, 26, 27, 27, 28, 28, 28, 29, 29, 29, 29, 30, 30, 30, 30,
    )

    /** Curves from one gradient value to the other, by the number of units between them minus one. */
    val gradientCurves = Array(longestCurve.size) { index -> IntArray(index + 1) { longestCurve[it * longestCurve.size / (index + 1)] } }
}
