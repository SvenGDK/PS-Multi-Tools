// Part of LibAtrac9 by Alex Barney (MIT License, see LICENSE.txt), https://github.com/Thealexbarney/LibAtrac9
package com.psmultitools.core.sound.atrac9

/** Works out how many bits the values of each unit have. Nothing of this is in the stream, it follows from the scale factors and a curve, the gradient. */
internal object BitAllocation {
    fun createGradient(block: Block) {
        val gradient = block.gradient
        val startUnit = block.gradientStartUnit
        val endUnit = block.gradientEndUnit
        if (endUnit > gradient.size) throw Atrac9Exception("The gradient is too long.")
        gradient.fill(block.gradientStartValue, 0, endUnit)
        if (endUnit <= block.unitCount) gradient.fill(block.gradientEndValue, endUnit, block.unitCount + 1)
        val units = endUnit - startUnit
        val values = block.gradientEndValue - block.gradientStartValue
        if (units <= 0 || values == 0) return
        val curve = Tables.gradientCurves[units - 1]
        if (values < 0) {
            val scale = (-values - 1) / 31.0
            for (i in 0 until units) gradient[startUnit + i] = block.gradientStartValue - 1 - (curve[i] * scale).toInt()
        } else {
            val scale = (values - 1) / 31.0
            for (i in 0 until units) gradient[startUnit + i] = block.gradientStartValue + 1 + (curve[i] * scale).toInt()
        }
    }

    /** Units that are louder than a neighbour get more bits. */
    fun calculateMask(channel: Channel) {
        val mask = channel.precisionMask
        val factors = channel.scaleFactors
        mask.fill(0)
        for (i in 1 until channel.block.unitCount) {
            val change = factors[i] - factors[i - 1]
            if (change > 1) mask[i] += minOf(change - 1, 5) else if (change < -1) mask[i - 1] += minOf(-change - 1, 5)
        }
    }

    fun calculatePrecisions(channel: Channel) {
        val block = channel.block
        val precisions = channel.precisions
        for (i in 0 until block.unitCount) {
            var precision = channel.scaleFactors[i] - block.gradient[i]
            if (block.gradientMode != 0) {
                precision += channel.precisionMask[i]
                if (precision > 0) {
                    precision = when (block.gradientMode) {
                        1 -> precision / 2
                        2 -> 3 * precision / 8
                        else -> precision / 4
                    }
                }
            }
            precisions[i] = maxOf(precision, 1)
        }
        for (i in 0 until block.gradientBoundary) precisions[i]++
        for (i in 0 until block.unitCount) {
            channel.finePrecisions[i] = maxOf(precisions[i] - MAX_PRECISION, 0)
            precisions[i] = minOf(precisions[i], MAX_PRECISION)
        }
    }

    private const val MAX_PRECISION = 15
}
