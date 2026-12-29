package com.psmultitools.core.imaging

/**
 * The samples of one plane in a few lines of macroblocks. Line 0 is the last one of the lines before.
 * @param detail Samples of a macroblock in each direction: 16, 4 (the DC values of the blocks) or 1 (the DC value of the macroblock).
 */
internal class JpegXrPlane(planes: JpegXrPlanes, channel: Int, borders: BooleanArray, isOld: Boolean, overlap: Int, private val detail: Int, lines: Int) {
    val transform = JpegXrTransform(planes, channel, borders, isOld)
    private val columns = borders.size - 1

    /** Number of values in a line of macroblocks. */
    val lineSize = columns * transform.size

    /** Samples of a macroblock in both directions, in the chosen size. */
    val width = if (detail == 1) 1 else detail * transform.across / 4
    val height = if (detail == 1) 1 else detail * transform.blockLines / 4

    /** The values of all lines, behind them the last lines of samples before line 0. */
    val values = IntArray(lineSize * lines + columns * detail * KEPT)
    private val kept = lineSize * lines

    /** Only for reduced pictures: what a DC value has to be multiplied with, 65536 is one. */
    private val gain: Int

    init {
        // The transform and the filters change the size of the DC values. The numbers were measured with pictures of one color.
        val isSmall = transform.across < 4
        gain = if (detail == 4) (if (overlap == 0) 16384 else 23946)
        else (if (overlap == 0) 4096 else if (overlap == 1) 5987 else if (isSmall) 9978 else 8750) shl ((if (isSmall) 1 else 0) + (if (planes.isScaled && channel > 0) 1 else 0))
    }

    /** Moves the last line of macroblocks to line 0. The filter for small planes also needs two lines of samples before it. */
    fun moveToStart(last: Int) {
        if (height >= KEPT) for (i in 0 until KEPT) collectInside((last - 1) * lineSize, height - KEPT + i, values, kept + i * columns * width)
        values.copyInto(values, 0, last * lineSize, (last + 1) * lineSize)
    }

    /** Collects one line of samples. It can also be one of the next lines before or after the line of macroblocks. */
    fun collect(number: Int, y: Int, target: IntArray, to: Int = 0) {
        if (y < 0 && number == 0) {
            val from = kept + (KEPT + y) * columns * width
            values.copyInto(target, to, from, from + columns * width)
        } else if (y < 0) collectInside((number - 1) * lineSize, y + height, target, to)
        else if (y >= height) collectInside((number + 1) * lineSize, y - height, target, to)
        else collectInside(number * lineSize, y, target, to)
    }

    /** Collects one line of samples from the blocks of a line of macroblocks. */
    private fun collectInside(line: Int, y: Int, target: IntArray, start: Int) {
        val values = values
        var to = start
        if (detail == 16) {
            // Order of the samples in a block: 0 1 5 4, 2 3 7 6, 10 11 15 14, 8 9 13 12.
            var from = line + (y shr 2) * 16 + LINE_STARTS[y and 3]
            val step = transform.blockStep
            for (i in 0 until columns * transform.across) {
                target[to] = values[from]
                target[to + 1] = values[from + 1]
                target[to + 2] = values[from + 5]
                target[to + 3] = values[from + 4]
                from += step
                to += 4
            }
            return
        }
        val step = if (detail == 1) transform.size else transform.blockStep
        var from = line + y * 16
        for (i in 0 until columns * width) {
            target[to++] = ((values[from].toLong() * gain + 32768) shr 16).toInt()
            from += step
        }
    }

    private companion object {
        const val KEPT = 2

        /** Place of the first sample of each line in a block. */
        val LINE_STARTS = intArrayOf(0, 2, 10, 8)
    }
}

/**
 * Collects lines of samples and brings all planes to the same size. Every thread needs its own object.
 * @param size Samples of a macroblock in each direction after it: the size of the first plane, or half of it.
 */
internal class JpegXrLines(private val planes: Array<JpegXrPlane>, private val columns: Int, private val size: Int) {
    /** The finished line of each plane. */
    val targets = Array(planes.size) { IntArray(columns * 16) }

    /** Four lines for each plane that is stored in another size than the result. */
    private val spare = Array(planes.size) { plane -> if (planes[plane].height == size && planes[plane].width == size) emptyArray() else Array(TAPS) { IntArray(columns * 16) } }

    /**
     * Collects a line of all planes. The lines of a macroblock have to be read one after the other.
     * @param number Number of the line of macroblocks in the planes.
     * @param isFirst There is no line of macroblocks before it, [isLast] is the same for the end.
     */
    fun read(number: Int, y: Int, isFirst: Boolean, isLast: Boolean) {
        for (i in planes.indices) {
            val plane = planes[i]
            if (plane.height < size) enlarge(plane, spare[i], targets[i], number, y, isFirst, isLast)
            else if (plane.height > size) reduce(plane, spare[i], targets[i], number, y)
            else readLine(plane, number, y, targets[i])
        }
    }

    /** Reads a line of a plane and doubles its samples when it is a small chroma plane. */
    private fun readLine(plane: JpegXrPlane, number: Int, y: Int, target: IntArray) {
        if (plane.width == size) return plane.collect(number, y, target)

        // The source is the second half of the target, it is always read before a new sample gets there.
        val count = columns * plane.width
        plane.collect(number, y, target, count)
        val shift = if (plane.height < size) 0 else 5
        val rounding = if (shift == 0) 0 else 16
        val last = 2 * count - 1
        var a = target[count]
        var b = a
        var c = a
        var d = target[minOf(count + 1, last)]
        for (x in 0 until count) {
            val e = target[minOf(count + x + 2, last)]
            target[2 * x] = (-2 * a + 9 * b + 28 * c - 3 * d + rounding) shr shift
            target[2 * x + 1] = (-3 * b + 28 * c + 9 * d - 2 * e + rounding) shr shift
            a = b
            b = c
            c = d
            d = e
        }
    }

    /**
     * Makes a line between the lines of a small chroma plane. For even lines the filter needs two lines before and one after the line in the middle, for odd ones it is the other way round.
     */
    private fun enlarge(plane: JpegXrPlane, spare: Array<IntArray>, target: IntArray, number: Int, y: Int, isFirst: Boolean, isLast: Boolean) {
        val isOdd = y and 1 != 0
        val next = (y shr 1) + (if (isOdd) 2 else 1)
        val top = if (isFirst) 0 else -2
        val bottom = if (isLast) plane.height - 1 else next
        for (line in (if (y == 0) -2 else if (isOdd) next else next + 1)..next) readLine(plane, number, line.coerceAtMost(bottom).coerceAtLeast(top), spare[line and (TAPS - 1)])
        val a = spare[(next - 3) and (TAPS - 1)]
        val b = spare[(next - 2) and (TAPS - 1)]
        val c = spare[(next - 1) and (TAPS - 1)]
        val d = spare[next and (TAPS - 1)]
        val count = columns * size
        if (isOdd) for (x in 0 until count) target[x] = (-3 * a[x] + 28 * b[x] + 9 * c[x] - 2 * d[x] + 512) shr 10
        else for (x in 0 until count) target[x] = (-2 * a[x] + 9 * b[x] + 28 * c[x] - 3 * d[x] + 512) shr 10
    }

    /** Makes one line of two, for pictures in half of the size. The average cannot overflow, it is rounded down first and up afterwards. */
    private fun reduce(plane: JpegXrPlane, spare: Array<IntArray>, target: IntArray, number: Int, y: Int) {
        val first = spare[0]
        val second = spare[1]
        plane.collect(number, y * 2, first)
        plane.collect(number, y * 2 + 1, second)
        for (x in 0 until columns * plane.width) first[x] = (first[x] and second[x]) + ((first[x] xor second[x]) shr 1)
        if (plane.width <= size) {
            first.copyInto(target, 0, 0, columns * size)
            return
        }
        for (x in 0 until columns * size) {
            val a = first[2 * x]
            val b = first[2 * x + 1]
            target[x] = (a or b) - ((a xor b) shr 1)
        }
    }

    private companion object {
        /** Samples around a new one that the filter for small chroma planes looks at. */
        const val TAPS = 4
    }
}
