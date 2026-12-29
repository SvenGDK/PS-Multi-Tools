package com.psmultitools.core.imaging

import com.psmultitools.core.io.Operation
import java.util.stream.IntStream

/**
 * Receives a line of the picture: one array for each color channel and one for the transparency when it is stored between them.
 * The first pixel is at the given place in each array. Several threads call it.
 */
internal fun interface JpegXrLineHandler {
    fun take(y: Int, lines: Array<IntArray>, from: Int)
}

/**
 * Decodes a JPEG XR stream. It works on a few lines of macroblocks at a time, only their coefficients are in memory.
 * @param reduction 1, 2, 4, 8 or 16: how much smaller the picture gets.
 */
internal class JpegXrDecoder(data: ByteArray, private val header: JpegXrHeader, reduction: Int) {
    /** Size of the picture after the reduction. */
    val width = (header.width + reduction - 1) / reduction
    val height = (header.height + reduction - 1) / reduction

    private val columns = header.columns
    private val rows = header.rows
    private val tileColumns = header.tileLeft.size - 1
    private val detail = if (reduction < 4) BLOCK_SIZE else if (reduction < 16) 4 else 1
    private val size = BLOCK_SIZE / reduction
    private val channels = header.planes.channels
    private val sets = if (header.alpha == null) 1 else 2
    private val lineCount = minOf(BATCH_LINES, rows) + 1

    /** For each line of macroblocks and one more: the filter stops above it. */
    private val splits = BooleanArray(rows + 1) { it == 0 || it == rows || (header.hasHardTiles && it in header.tileTop) }

    /** The planes of the colors, after them the transparency when it is stored between them. */
    private val planes: Array<JpegXrPlane>
    private val values: Array<IntArray>
    private val tiles: Array<JpegXrTile>
    private val readers = Array(tileColumns * BANDS) { JpegXrBitReader(data) }
    private val lines: Array<JpegXrLines>

    /** Only for old files with more than 10 bits: size of a step of the high frequencies for colors and transparency, line of macroblocks and macroblock. */
    private val steps: IntArray?

    init {
        val borders = BooleanArray(columns + 1) { it == 0 || it == columns || (header.hasHardTiles && it in header.tileLeft) }
        planes = Array(channels + sets - 1) {
            JpegXrPlane(if (it < channels) header.planes else header.alpha!!, if (it < channels) it else 0, borders, header.isOldVersion, header.overlap, detail, lineCount)
        }
        values = Array(planes.size) { planes[it].values }
        val hasFewBits = when (header.depth) {
            JpegXrDepth.Bit1, JpegXrDepth.Bit5, JpegXrDepth.Bit565, JpegXrDepth.Bit8, JpegXrDepth.Bit10 -> header.colors != JpegXrColors.Rgbe
            else -> false
        }
        steps = if (header.isOldVersion && !hasFewBits) IntArray(sets * (lineCount + 1) * (columns + 1)) else null

        // Bands that are not needed for a small picture can only be left out when they have packets of their own.
        val withLow = detail > 1 || !header.isByFrequency
        val withHigh = detail > 4 || !header.isByFrequency
        tiles = Array(tileColumns * sets) {
            val column = it / sets
            JpegXrTile(if (it % sets == 0) header.planes else header.alpha!!, header.tileLeft[column + 1] - header.tileLeft[column], withLow, withHigh)
        }
        lines = Array(lineCount) { JpegXrLines(planes, columns, size) }
    }

    /** Decodes the whole picture. */
    fun decode(handler: JpegXrLineHandler, operation: Operation?) {
        for (first in 0 until rows step BATCH_LINES) {
            // Line 0 of the planes is the last one of the batch before, it waits for the filter at its lower side.
            val start = first - 1
            val count = minOf(BATCH_LINES, rows - first)
            val from = if (first == 0) 1 else 0
            val isLast = first + count == rows
            inParallel(tileColumns) { readTiles(it, start, count, operation) }
            if (steps != null) completeSteps(steps, count)

            if (detail > 1) {
                inParallel(planes.size * count) { planes[it / count].let { plane -> plane.transform.transformLow(plane.values, (it % count + 1) * plane.lineSize) } }
                val borders = if (isLast) count + 1 else count
                inParallel(planes.size * borders) { finishLow(planes[it / borders], it % borders + 1, start + it % borders + 1) }
                if (detail > 4 && header.overlap > 0) inParallel(planes.size * borders) { filterBlocks(it / borders, it % borders + 1, start + it % borders + 1) }
            }

            inParallel((if (isLast) count + 1 else count) - from) { write(from + it, start + from + it, handler) }
            if (!isLast) for (plane in planes) plane.moveToStart(count)
        }
    }

    private inline fun inParallel(count: Int, crossinline action: (Int) -> Unit) {
        if (count > 1 && columns * rows > SMALL_PICTURE) IntStream.range(0, count).parallel().forEach { action(it) }
        else for (i in 0 until count) action(i)
    }

    /**
     * Reads the coefficients of some lines of macroblocks in one tile column.
     * @param start Number of the line in the picture that belongs to line 0 of the planes.
     */
    private fun readTiles(column: Int, start: Int, count: Int, operation: Operation?) {
        val left = header.tileLeft[column]
        val width = header.tileLeft[column + 1] - left
        val colors = tiles[column * sets]
        val alpha = if (sets > 1) tiles[column * sets + 1] else null
        val places = IntArray(planes.size)
        for (number in 1..count) {
            operation?.throwIfCancelled()
            val row = header.tileTop.indexOf(start + number)
            if (row >= 0) startTile(column, row)

            for (i in planes.indices) {
                val size = planes[i].transform.size
                places[i] = number * planes[i].lineSize + left * size
                values[i].fill(0, places[i], places[i] + width * size)
            }
            for (x in 0 until width) {
                var set = colors.read(x, values, places, 0)
                if (steps != null) steps[stepsOf(0, number) + left + x] = colors.highStep(set)
                if (alpha != null) {
                    set = alpha.read(x, values, places, channels)
                    if (steps != null) steps[stepsOf(1, number) + left + x] = alpha.highStep(set)
                }
                for (i in planes.indices) places[i] += planes[i].transform.size
            }
            colors.endRow()
            alpha?.endRow()
        }
    }

    /** Finds the packets of a tile and reads the sizes of the steps, which are at the start of each band. */
    private fun startTile(column: Int, row: Int) {
        val first = (row * tileColumns + column) * header.packetsPerTile
        var trimmed = 0
        val dc = startPacket(readers[column * BANDS], header.packets[first]) ?: throw damagedPicture()
        if (!header.isByFrequency && header.hasTrimmedBits) trimmed = dc.read(4)

        var low: JpegXrBitReader? = dc
        var high: JpegXrBitReader? = dc
        var plain = if (header.planes.bands == JpegXrBands.All) dc else null
        if (header.isByFrequency) {
            val needsLow = header.packetsPerTile > 1 && detail > 1
            val needsHigh = header.packetsPerTile > 2 && detail > 4
            low = if (needsLow) startPacket(readers[column * BANDS + 1], header.packets[first + 1]) ?: throw damagedPicture() else null
            high = if (needsHigh) startPacket(readers[column * BANDS + 2], header.packets[first + 2]) ?: throw damagedPicture() else null
            // Without the packet of the lowest bits the picture is only less exact.
            plain = if (needsHigh && header.packetsPerTile > 3) startPacket(readers[column * BANDS + 3], header.packets[first + 3]) else null
            if (plain != null && header.hasTrimmedBits) trimmed = plain.read(4)
        }

        val packets = JpegXrReaders(dc, low, high, plain)
        val colors = tiles[column * sets]
        val alpha = if (sets > 1) tiles[column * sets + 1] else null
        // The transparency always has all bits.
        colors.start(packets, trimmed)
        alpha?.start(packets, 0)
        colors.readDcSteps()
        alpha?.readDcSteps()
        colors.readLowSteps()
        alpha?.readLowSteps()
        colors.readHighSteps()
        alpha?.readHighSteps()
    }

    /** Moves the reader behind the header of a packet. Null: there is no packet. */
    private fun startPacket(reader: JpegXrBitReader, place: Int): JpegXrBitReader? {
        if (place < 0 || !reader.tryStart(place) || reader.read(24) != 1) return null
        reader.read(8) // The lowest bits of the number of the tile and the kind of the packet.
        return reader
    }

    /** Place of the first step for a line of macroblocks. */
    private fun stepsOf(set: Int, number: Int): Int = (set * (lineCount + 1) + number) * (columns + 1)

    /** The filter at the right and at the lower side of the picture uses the steps of the last macroblock. */
    private fun completeSteps(steps: IntArray, count: Int) {
        for (set in 0 until sets) {
            for (number in 1..count) stepsOf(set, number).let { steps[it + columns] = steps[it + columns - 1] }
            val next = stepsOf(set, count + 1)
            steps.fill(steps[next - 1], next, next + columns + 1)
        }
    }

    /**
     * Completes the DC values at the upper side of a line of macroblocks and transforms the blocks that only waited for them.
     * @param number Number of the line in the planes, [y] is its number in the picture.
     */
    private fun finishLow(plane: JpegXrPlane, number: Int, y: Int) {
        val transform = plane.transform
        val above = if (y > 0) (number - 1) * plane.lineSize else JpegXrTransform.NONE
        val below = if (y < rows) number * plane.lineSize else JpegXrTransform.NONE
        if (header.overlap > 1) {
            if (!splits[y]) transform.filterLow(plane.values, above, below)
            else {
                if (y > 0) transform.filterLow(plane.values, above, JpegXrTransform.NONE)
                if (y < rows) transform.filterLow(plane.values, JpegXrTransform.NONE, below)
            }
        }
        if (detail <= 4) return
        if (y > 0) transform.transformBlocks(plane.values, above, transform.firstLowerLine, transform.blockLines)
        if (y < rows) transform.transformBlocks(plane.values, below, 0, transform.firstLowerLine)
    }

    /** Filters the borders between the blocks around the upper side of a line of macroblocks. */
    private fun filterBlocks(index: Int, number: Int, y: Int) {
        val plane = planes[index]
        val transform = plane.transform
        val v = plane.values
        val none = JpegXrTransform.NONE
        val above = (number - 1) * plane.lineSize
        val below = number * plane.lineSize
        val last = above + (transform.blockLines - 1) * BLOCK_SIZE
        val step = stepsOf(if (index < channels) 0 else 1, number)
        if (y > 0) for (block in transform.firstLowerLine until transform.blockLines) transform.filterBlocks(v, above + (block - 1) * BLOCK_SIZE, above + block * BLOCK_SIZE, steps, step)
        if (!splits[y]) transform.filterBlocks(v, last, below, steps, step)
        else {
            if (y > 0) transform.filterBlocks(v, last, none, steps, step)
            if (y < rows) transform.filterBlocks(v, none, below, steps, step)
        }
        if (y < rows) for (block in 1 until transform.firstLowerLine) transform.filterBlocks(v, below + (block - 1) * BLOCK_SIZE, below + block * BLOCK_SIZE, steps, step)
    }

    /** Hands over the finished pixels of a line of macroblocks. */
    private fun write(number: Int, y: Int, handler: JpegXrLineHandler) {
        // Whole lines of macroblocks can be outside of the visible part.
        if (y < header.top / BLOCK_SIZE || y > (header.top + header.height - 1) / BLOCK_SIZE) return
        val source = lines[number]
        val reduction = BLOCK_SIZE / size
        val left = header.left / reduction
        val top = header.top / reduction
        for (inner in 0 until size) {
            source.read(number, inner, y == 0, y == rows - 1)
            val line = y * size + inner - top
            if (line !in 0 until height) continue
            JpegXrNumbers.convert(header, source.targets, left, width)
            if (header.alpha != null) JpegXrNumbers.convertAlpha(header, header.alpha, source.targets[channels], left, width)
            handler.take(line, source.targets, left)
        }
    }

    private companion object {
        /** Lines of macroblocks that are decoded together. Enough work for all threads, but not too much for the caches of the processor. */
        const val BATCH_LINES = 8

        /** Number of macroblocks from which on several threads are worth it. */
        const val SMALL_PICTURE = 64
        const val BANDS = 4
        const val BLOCK_SIZE = 16
    }
}
