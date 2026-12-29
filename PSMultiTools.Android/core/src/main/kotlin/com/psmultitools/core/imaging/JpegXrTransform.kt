package com.psmultitools.core.imaging

import kotlin.math.abs

/**
 * Turns the coefficients of a plane into samples. First the 16 low frequencies of each macroblock become the DC values of its blocks, then each block of 4 x 4 is transformed.
 * Filters that overlap the borders follow both steps. A filter needs the lines on both sides of a border, so the functions get the places of the macroblock lines above and below it,
 * [NONE] for a missing one: the picture or an independent tile ends there. Every step only touches its own samples, so several threads can work on different borders.
 * @param borders For each macroblock of a line and one more: the filter stops at its left side.
 * @param isOld Files of the time before the standard, their filter is different.
 */
internal class JpegXrTransform(planes: JpegXrPlanes, channel: Int, private val borders: BooleanArray, private val isOld: Boolean) {
    private val columns = borders.size - 1
    private val isFull = channel == 0 || !planes.hasSmallChroma
    private val isScaledChroma = planes.isScaled && channel > 0
    private val is420 = !isFull && planes.layout == JpegXrLayout.Yuv420

    /** Blocks side by side in a macroblock. */
    val across = if (isFull) 4 else 2

    /** Lines of blocks in a macroblock. */
    val blockLines = if (is420) 2 else 4

    /** The first line of blocks that needs the filter at the lower side of its macroblock before it can be transformed. */
    val firstLowerLine = if (isFull) 2 else if (is420) 1 else 3

    /** Distance between two blocks that lie side by side. */
    val blockStep = blockLines * 16

    /** Number of coefficients of a macroblock. */
    val size = across * blockStep

    /** First step for a line of macroblocks: the low frequencies become the DC values of the blocks. */
    fun transformLow(v: IntArray, line: Int) {
        for (at in line until line + columns * size step size) {
            if (isFull) {
                odd(v, at + 32, at + 48, at + 96, at + 112)
                odd(v, at + 128, at + 192, at + 144, at + 208)
                oddOdd(v, at + 160, at + 224, at + 176, at + 240)
                even(v, at, at + 64, at + 16, at + 80, 1)
                even(v, at, at + 192, at + 48, at + 240)
                even(v, at + 64, at + 128, at + 112, at + 176)
                even(v, at + 16, at + 208, at + 32, at + 224)
                even(v, at + 80, at + 144, at + 96, at + 160)
            } else if (is420) even(v, at, at + 32, at + 16, at + 48)
            else {
                v[at] -= (v[at + 32] + 1) shr 1
                v[at + 32] += v[at]
                even(v, at, at + 64, at + 16, at + 80)
                even(v, at + 32, at + 96, at + 48, at + 112)
            }
            if (isScaledChroma) for (block in at until at + size step 16) v[block] *= 2
        }
    }

    /** The filter between the DC values. */
    fun filterLow(v: IntArray, above: Int, below: Int) {
        val hasAbove = above != NONE
        val hasBelow = below != NONE
        val single = if (isFull || isOld || (hasAbove && hasBelow)) NONE else if (hasBelow) below else above + blockStep - 16
        if (single != NONE) correctCorners(v, single, true)
        val corner = if (isFull) IntArray(16) else null
        for (x in 0..columns) {
            val up = if (hasAbove) above + x * size else NONE
            val down = if (hasBelow) below + x * size else NONE
            if (corner == null) {
                if (borders[x]) filterLowChromaBorder(v, x > 0, x < columns, up, down) else filterLowChroma(v, up, down)
            } else if (borders[x]) {
                if (x > 0) filterLowBorder(v, if (hasAbove) up - size + 128 else NONE, if (hasBelow) down - size + 128 else NONE)
                if (x < columns) filterLowBorder(v, up, down)
            } else if (!hasAbove) filterLowEdge(v, down - size + 128, down)
            else if (!hasBelow) filterLowEdge(v, up - size + 160, up + 32)
            else filterLowCorner(v, up - size, up, down - size, down, corner)
        }
        if (single != NONE) correctCorners(v, single, false)
    }

    /** Second step: transforms some lines of blocks. */
    fun transformBlocks(v: IntArray, line: Int, first: Int, end: Int) {
        for (column in 0 until columns * across) for (block in first until end) transformBlock(v, line + column * blockStep + block * 16)
    }

    /**
     * The filter between two lines of blocks. It gets the first block of both lines.
     * @param steps Only for old files with more than 10 bits: size of a step of the high frequencies for each macroblock and one more, from [firstStep] on.
     */
    fun filterBlocks(v: IntArray, above: Int, below: Int, steps: IntArray?, firstStep: Int) {
        val hasAbove = above != NONE
        val hasBelow = below != NONE
        for (column in 0..columns * across) {
            val up = if (hasAbove) above + column * blockStep else NONE
            val down = if (hasBelow) below + column * blockStep else NONE
            val leftUp = up - blockStep
            val leftDown = down - blockStep
            if (column % across == 0 && borders[column / across]) {
                if (column > 0) filterRight(v, if (hasAbove) leftUp else NONE, if (hasBelow) leftDown else NONE)
                if (column < columns * across) filterLeft(v, up, down)
            } else if (!hasAbove) {
                filterLine(v, leftDown + 5, leftDown + 4, down, down + 1)
                filterLine(v, leftDown + 7, leftDown + 6, down + 2, down + 3)
            } else if (!hasBelow) {
                filterLine(v, leftUp + 15, leftUp + 14, up + 10, up + 11)
                filterLine(v, leftUp + 13, leftUp + 12, up + 8, up + 9)
            } else {
                filterCorner(v, leftUp + 12, up + 8, leftDown + 4, down, false)
                if (steps != null) compensate(v, leftUp + 12, up + 8, leftDown + 4, down, steps[firstStep + (column + across / 2) / across])
            }
        }
    }

    private fun filterLeft(v: IntArray, up: Int, down: Int) {
        if (up != NONE && down != NONE) {
            filterLine(v, up + 10, up + 8, down, down + 2)
            filterLine(v, up + 11, up + 9, down + 1, down + 3)
        } else if (isOld) return
        else if (down != NONE) filterLine(v, down, down + 1, down + 2, down + 3)
        else filterLine(v, up + 10, up + 11, up + 8, up + 9)
    }

    private fun filterRight(v: IntArray, up: Int, down: Int) {
        if (up != NONE && down != NONE) {
            filterLine(v, up + 14, up + 12, down + 4, down + 6)
            filterLine(v, up + 15, up + 13, down + 5, down + 7)
        } else if (isOld) return
        else if (down != NONE) filterLine(v, down + 5, down + 4, down + 7, down + 6)
        else filterLine(v, up + 15, up + 14, up + 13, up + 12)
    }

    private fun filterLowBorder(v: IntArray, up: Int, down: Int) {
        if (up != NONE && down != NONE) {
            filterLine(v, up + 32, up + 48, down, down + 16)
            filterLine(v, up + 96, up + 112, down + 64, down + 80)
        } else if (isOld) return
        else if (down != NONE) filterLine(v, down, down + 64, down + 16, down + 80)
        else filterLine(v, up + 32, up + 96, up + 48, up + 112)
    }

    private fun filterLowEdge(v: IntArray, left: Int, right: Int) {
        filterLine(v, left, left + 64, right, right + 64)
        filterLine(v, left + 16, left + 80, right + 16, right + 80)
    }

    private fun filterLowCorner(v: IntArray, leftUp: Int, up: Int, leftDown: Int, down: Int, corner: IntArray) {
        // The same filter as for the samples. The values lie apart and the last step takes them in another order.
        for (i in 0 until 4) {
            corner[i] = v[leftUp + LEFT_UP[i]]
            corner[4 + i] = v[up + RIGHT_UP[i]]
            corner[8 + i] = v[leftDown + LEFT_DOWN[i]]
            corner[12 + i] = v[down + RIGHT_DOWN[i]]
        }
        filterCorner(corner, 0, 4, 8, 12, true)
        for (i in 0 until 4) {
            v[leftUp + LEFT_UP[i]] = corner[i]
            v[up + RIGHT_UP[i]] = corner[4 + i]
            v[leftDown + LEFT_DOWN[i]] = corner[8 + i]
            v[down + RIGHT_DOWN[i]] = corner[12 + i]
        }
    }

    /** The corners of the small chroma planes have no filter. Their difference to the value beside them stays the same when that one changes. */
    private fun correctCorners(v: IntArray, line: Int, isBefore: Boolean) {
        for (x in 0 until columns) {
            val at = line + x * size
            val beside = at + blockStep
            if (!borders[x] && !borders[x + 1]) continue
            if (borders[x] && borders[x + 1]) {
                // The decoder of Windows doubles the value of a macroblock that has borders on both sides.
                if (!isBefore && is420) v[at] *= 2
            } else if (borders[x]) v[at] = if (isBefore) v[at] - v[beside] else v[at] + v[beside]
            // The value beside a tile with only one macroblock stays the same, all writers and readers do it like this.
            else if (x + 2 > columns || !borders[x + 2]) v[beside] = if (isBefore) v[beside] - v[at] else v[beside] + v[at]
        }
    }

    /** Filters the small chroma planes between two columns of macroblocks, for 4:2:2 also between the blocks inside of the lower line. */
    private fun filterLowChroma(v: IntArray, up: Int, down: Int) {
        val last = blockStep - 16
        val leftUp = up - size + blockStep
        val leftDown = down - size + blockStep
        if (up == NONE) filterPair(v, leftDown, down)
        else if (down == NONE) filterPair(v, leftUp + last, up + last)
        else filterSquare(v, leftUp + last, up + last, leftDown, down)
        if (down != NONE && !is420) filterSquare(v, leftDown + 16, down + 16, leftDown + 32, down + 32)
    }

    private fun filterLowChromaBorder(v: IntArray, hasLeft: Boolean, hasRight: Boolean, up: Int, down: Int) {
        val last = blockStep - 16
        val leftUp = up - size + blockStep
        val leftDown = down - size + blockStep
        if (up != NONE && down != NONE) {
            if (hasLeft) filterPair(v, leftUp + last, leftDown)
            if (hasRight) filterPair(v, up + last, down)
        }
        if (down == NONE || is420) return
        if (hasLeft) filterPair(v, leftDown + 16, leftDown + 32)
        if (hasRight) filterPair(v, down + 16, down + 32)
    }

    /** One transform: 16 coefficients become 4 x 4 samples in a special order, see [JpegXrLines]. All values are in local variables, that is much faster than the array. */
    private fun transformBlock(v: IntArray, p: Int) {
        var v0 = 0
        var v1 = 0
        var v2 = 0
        var v3 = 0
        var v4 = 0
        var v5 = 0
        var v6 = 0
        var v7 = 0
        var v8 = 0
        var v9 = 0
        var v10 = 0
        var v11 = 0
        var v12 = 0
        var v13 = 0
        var v14 = 0
        var v15 = 0
        even(v[p], v[p + 1], v[p + 2], v[p + 3], 1) { a, b, c, d -> v0 = a; v1 = b; v2 = c; v3 = d }
        odd(v[p + 5], v[p + 4], v[p + 7], v[p + 6]) { a, b, c, d -> v5 = a; v4 = b; v7 = c; v6 = d }
        odd(v[p + 10], v[p + 8], v[p + 11], v[p + 9]) { a, b, c, d -> v10 = a; v8 = b; v11 = c; v9 = d }
        oddOdd(v[p + 15], v[p + 14], v[p + 13], v[p + 12]) { a, b, c, d -> v15 = a; v14 = b; v13 = c; v12 = d }
        even(v0, v4, v8, v12, 0) { a, b, c, d -> v[p] = a; v[p + 4] = b; v[p + 8] = c; v[p + 12] = d }
        even(v1, v5, v9, v13, 0) { a, b, c, d -> v[p + 1] = a; v[p + 5] = b; v[p + 9] = c; v[p + 13] = d }
        even(v2, v6, v10, v14, 0) { a, b, c, d -> v[p + 2] = a; v[p + 6] = b; v[p + 10] = c; v[p + 14] = d }
        even(v3, v7, v11, v15, 0) { a, b, c, d -> v[p + 3] = a; v[p + 7] = b; v[p + 11] = c; v[p + 15] = d }
    }

    /** The filter for the corner of four blocks: four values of the left upper, the right upper, the left lower and the right lower one. */
    private fun filterCorner(v: IntArray, leftUp: Int, up: Int, leftDown: Int, down: Int, isLow: Boolean) {
        var a0 = 0
        var a1 = 0
        var a2 = 0
        var a3 = 0
        var b0 = 0
        var b1 = 0
        var b2 = 0
        var b3 = 0
        var c0 = 0
        var c1 = 0
        var c2 = 0
        var c3 = 0
        var d0 = 0
        var d1 = 0
        var d2 = 0
        var d3 = 0
        even(v[leftUp], v[up], v[leftDown], v[down], 0) { a, b, c, d -> a0 = a; b0 = b; c0 = c; d0 = d }
        even(v[leftUp + 1], v[up + 1], v[leftDown + 1], v[down + 1], 0) { a, b, c, d -> a1 = a; b1 = b; c1 = c; d1 = d }
        even(v[leftUp + 2], v[up + 2], v[leftDown + 2], v[down + 2], 0) { a, b, c, d -> a2 = a; b2 = b; c2 = c; d2 = d }
        even(v[leftUp + 3], v[up + 3], v[leftDown + 3], v[down + 3], 0) { a, b, c, d -> a3 = a; b3 = b; c3 = c; d3 = d }

        d3 += d0
        d2 -= d1
        val half3 = d3 shr 1
        val half2 = d2 shr 1
        d0 -= half3
        d1 += half2
        d0 -= (d1 * 3 + 6) shr 3
        d1 += (d0 * 3 + 2) shr 2
        d0 -= (d1 * 3 + 4) shr 3
        d1 -= half2
        d0 += half3
        d2 += d1
        d3 -= d0

        // Four rotations by an eighth of pi.
        c2 -= (c3 + 1) shr 1
        c3 += (c2 + 1) shr 1
        c0 -= (c1 + 1) shr 1
        c1 += (c0 + 1) shr 1
        b1 -= (b3 + 1) shr 1
        b3 += (b1 + 1) shr 1
        b0 -= (b2 + 1) shr 1
        b2 += (b0 + 1) shr 1

        if (isLow) {
            finishCorner(a0, c0, b0, d0) { a, b, c, d -> v[leftUp] = a; v[leftDown] = b; v[up] = c; v[down] = d }
            finishCorner(a1, c1, b1, d1) { a, b, c, d -> v[leftUp + 1] = a; v[leftDown + 1] = b; v[up + 1] = c; v[down + 1] = d }
            finishCorner(a2, c2, b2, d2) { a, b, c, d -> v[leftUp + 2] = a; v[leftDown + 2] = b; v[up + 2] = c; v[down + 2] = d }
            finishCorner(a3, c3, b3, d3) { a, b, c, d -> v[leftUp + 3] = a; v[leftDown + 3] = b; v[up + 3] = c; v[down + 3] = d }
        } else {
            finishCorner(a0, b0, c0, d0) { a, b, c, d -> v[leftUp] = a; v[up] = b; v[leftDown] = c; v[down] = d }
            finishCorner(a1, b1, c1, d1) { a, b, c, d -> v[leftUp + 1] = a; v[up + 1] = b; v[leftDown + 1] = c; v[down + 1] = d }
            finishCorner(a2, b2, c2, d2) { a, b, c, d -> v[leftUp + 2] = a; v[up + 2] = b; v[leftDown + 2] = c; v[down + 2] = d }
            finishCorner(a3, b3, c3, d3) { a, b, c, d -> v[leftUp + 3] = a; v[up + 3] = b; v[leftDown + 3] = c; v[down + 3] = d }
        }
    }

    /** The last part of the filter for a corner: changes the sizes of two values and transforms all four. */
    private inline fun finishCorner(first: Int, second: Int, third: Int, fourth: Int, store: (Int, Int, Int, Int) -> Unit) {
        var a = first + fourth
        var d = (a shr 1) - fourth
        a += (d * 3) shr 3
        d += (a * 3) shr 4
        if (!isOld) {
            d += a shr 7
            d -= a shr 10
        }
        val b = second - third
        a += (d * 3 + 4) shr 3
        d -= b shr 1
        val c = ((a - b) shr 1) - third
        store(a - c, b + d, d, c)
    }

    /** The old filter changes the brightness of the corner a bit, this takes it back unless a real coefficient can be the reason. The decoder of Windows does not do it for small steps. */
    private fun compensate(v: IntArray, leftUp: Int, up: Int, leftDown: Int, down: Int, step: Int) {
        if (step <= SMALL_STEP) return
        for (i in 0 until 4) {
            val a = v[leftUp + i]
            val b = v[up + i]
            val c = v[leftDown + i]
            val d = v[down + i]
            val excess = (((a + b + c + d) shr 1) * 595 + 65536) shr 17
            if (abs(excess) >= step) continue
            val other = (a - c - b + d) shr 1
            val change = (if (excess > 0 && other > 0) minOf(excess, other) else if (excess < 0 && other < 0) maxOf(excess, other) else 0) shr 1
            v[leftUp + i] = a - change
            v[up + i] = b + change
            v[leftDown + i] = c + change
            v[down + i] = d - change
        }
    }

    /** The filter for four values in a line across a border, at the corners of the picture for a square. */
    private fun filterLine(v: IntArray, first: Int, second: Int, third: Int, fourth: Int) {
        var a = v[first] + v[fourth]
        var b = v[second] + v[third]
        var c = v[third] - ((b + 1) shr 1)
        var d = v[fourth] - ((a + 1) shr 1)
        if (isOld) {
            c -= (d + 1) shr 1
            d += (c + 1) shr 1
            d += (a + 1) shr 1
            c += (b + 1) shr 1
            a -= d - ((d * 3 + 16) shr 5)
            b -= c - ((c * 3 + 16) shr 5)
            d += (a * 3 + 8) shr 4
            c += (b * 3 + 8) shr 4
            a += (d * 3 + 16) shr 5
            b += (c * 3 + 16) shr 5
        } else {
            stretch(a, d) { x, y -> a = x; d = y }
            stretch(b, c) { x, y -> b = x; c = y }
            c -= (d + 1) shr 1
            d += (c + 1) shr 1
            d += (a + 1) shr 1
            c += (b + 1) shr 1
            a -= d
            b -= c
        }
        v[first] = a
        v[second] = b
        v[third] = c
        v[fourth] = d
    }

    /** The filter for two chroma values at a side of the picture. */
    private fun filterPair(v: IntArray, first: Int, second: Int) {
        if (!isOld) return turn(v[first], v[second]) { a, b -> v[first] = a; v[second] = b }
        var b = v[second] + ((v[first] + 4) shr 3)
        val a = v[first] + ((b + 2) shr 2)
        b += (a + 4) shr 3
        v[first] = a
        v[second] = b
    }

    /** The filter for one chroma value of each of four macroblocks. */
    private fun filterSquare(v: IntArray, first: Int, second: Int, third: Int, fourth: Int) {
        var a = v[first] + v[fourth]
        var b = v[second] + v[third]
        var d = v[fourth] - ((a + 1) shr 1)
        var c = v[third] - ((b + 1) shr 1)
        if (isOld) {
            b += (a + 2) shr 2
            a += (b + 1) shr 1
            b += (a + 2) shr 2
        } else turn(a, b) { x, y -> a = x; b = y }
        d += (a + 1) shr 1
        c += (b + 1) shr 1
        v[first] = a - d
        v[second] = b - c
        v[third] = c
        v[fourth] = d
    }

    private inline fun turn(first: Int, second: Int, store: (Int, Int) -> Unit) {
        var a = first
        var b = second + ((a + 2) shr 2)
        a += (b + 1) shr 1
        a += b shr 5
        a += b shr 9
        a += b shr 13
        b += (a + 2) shr 2
        store(a, b)
    }

    private inline fun stretch(first: Int, second: Int, store: (Int, Int) -> Unit) {
        var a = first + second
        var d = (a shr 1) - second
        a += (d * 3) shr 3
        d += (a * 3) shr 4
        d += a shr 7
        d -= a shr 10
        a += (d * 3 + 4) shr 3
        d -= a shr 1
        store(a + d, -d)
    }

    private fun even(v: IntArray, first: Int, second: Int, third: Int, fourth: Int, rounding: Int = 0) =
        even(v[first], v[second], v[third], v[fourth], rounding) { a, b, c, d -> v[first] = a; v[second] = b; v[third] = c; v[fourth] = d }

    private fun odd(v: IntArray, first: Int, second: Int, third: Int, fourth: Int) =
        odd(v[first], v[second], v[third], v[fourth]) { a, b, c, d -> v[first] = a; v[second] = b; v[third] = c; v[fourth] = d }

    private fun oddOdd(v: IntArray, first: Int, second: Int, third: Int, fourth: Int) =
        oddOdd(v[first], v[second], v[third], v[fourth]) { a, b, c, d -> v[first] = a; v[second] = b; v[third] = c; v[fourth] = d }

    /** The transform of 2 x 2 values. */
    private inline fun even(first: Int, second: Int, third: Int, fourth: Int, rounding: Int, store: (Int, Int, Int, Int) -> Unit) {
        val a = first + fourth
        val b = second - third
        val half = (a - b + rounding) shr 1
        val c = half - fourth
        val d = half - third
        store(a - d, b + c, c, d)
    }

    /** The transform of 2 x 2 values that are rotated in one direction. */
    private inline fun odd(first: Int, second: Int, third: Int, fourth: Int, store: (Int, Int, Int, Int) -> Unit) {
        var b = second + fourth
        var a = first - third
        var d = fourth - (b shr 1)
        var c = third + ((a + 1) shr 1)
        a -= (b * 3 + 4) shr 3
        b += (a * 3 + 4) shr 3
        c -= (d * 3 + 4) shr 3
        d += (c * 3 + 4) shr 3
        c -= (b + 1) shr 1
        d = ((a + 1) shr 1) - d
        store(a - d, b + c, c, d)
    }

    /** The transform of 2 x 2 values that are rotated in both directions. */
    private inline fun oddOdd(first: Int, second: Int, third: Int, fourth: Int, store: (Int, Int, Int, Int) -> Unit) {
        val d = fourth + first
        val c = third - second
        val halfD = d shr 1
        val halfC = c shr 1
        var a = first - halfD
        var b = second + halfC
        a -= (b * 3 + 3) shr 3
        b += (a * 3 + 3) shr 2
        a -= (b * 3 + 4) shr 3
        b -= halfC
        a += halfD
        store(a, -b, -(c + b), d - a)
    }

    companion object {
        /** There is no line above or below. */
        const val NONE = -1
        private const val SMALL_STEP = 96

        // Places of the DC values around a corner of four macroblocks.
        private val LEFT_UP = intArrayOf(240, 176, 224, 160)
        private val RIGHT_UP = intArrayOf(48, 112, 32, 96)
        private val LEFT_DOWN = intArrayOf(192, 128, 208, 144)
        private val RIGHT_DOWN = intArrayOf(0, 64, 16, 80)
    }
}
