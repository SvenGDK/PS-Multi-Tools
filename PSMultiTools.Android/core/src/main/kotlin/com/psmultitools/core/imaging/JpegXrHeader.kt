package com.psmultitools.core.imaging

import com.psmultitools.core.io.FormatException
import com.psmultitools.core.text.t

/** How the color planes are stored. [number] is the one of the file. */
internal enum class JpegXrLayout(val number: Int) { Gray(0), Yuv420(1), Yuv422(2), Yuv444(3), Yuvk(4), Separate(6) }

/** The colors that the planes give. [number] is the one of the file. */
internal enum class JpegXrColors(val number: Int) { Gray(0), Yuv420(1), Yuv422(2), Yuv444(3), Cmyk(4), Separate(6), Rgb(7), Rgbe(8) }

/** Kind of the numbers in the picture, in the order of the file. */
internal enum class JpegXrDepth { Bit1, Bit8, Bit16, Signed16, Half, Bit32, Signed32, Float, Bit5, Bit10, Bit565 }

/** Frequencies that a file has, in the order of the file. */
internal enum class JpegXrBands { All, NoPlainBits, NoHigh, OnlyDc }

internal fun damagedPicture() = FormatException(t("The picture is damaged."))

internal fun incompletePicture() = FormatException(t("The file ends too early. It is damaged or incomplete."))

/** The steps between two levels of a tile: one line for each set, one column for each channel. */
internal class JpegXrQuantizers(private val channels: Int) {
    /** The steps, the set number * channels + the channel. */
    val steps = IntArray(MAX_SETS * channels)

    var sets = 1
        private set

    /** Bits of the set number in each macroblock. */
    var indexBits = 0
        private set

    /** Reads the number of sets and all of them. */
    fun readSets(reader: JpegXrBitReader, isScaled: Boolean, isLow: Boolean) {
        sets = reader.read(4) + 1
        indexBits = if (sets < 2) 0 else if (sets < 4) 1 else if (sets < 6) 2 else if (sets < 10) 3 else 4
        for (set in 0 until sets) readSet(reader, set, isScaled, isLow)
    }

    fun readSet(reader: JpegXrBitReader, set: Int, isScaled: Boolean, isLow: Boolean) {
        // 0: one step for all channels, 1: one for the first and one for the others, 2 and 3: one for each.
        val kind = if (channels > 1) reader.read(2) else 0
        var index = 0
        for (channel in 0 until channels) {
            if (channel == 0 || kind > 1 || (kind == 1 && channel == 1)) index = reader.read(8)
            steps[set * channels + channel] = stepOf(index, isScaled, if (isLow && channel > 0) 0 else 1)
        }
    }

    fun copyFrom(other: JpegXrQuantizers) {
        sets = other.sets
        indexBits = 0
        other.steps.copyInto(steps)
    }

    private fun stepOf(index: Int, isScaled: Boolean, shift: Int): Int = when {
        index == 0 -> 1
        isScaled -> if (index < 16) index shl shift else (16 + (index and 15)) shl ((index shr 4) - 1 + shift)
        index < 32 -> (index + 3) shr 2
        index < 48 -> ((16 + (index and 15) + 1) shr 1) shl ((index shr 4) - 2)
        else -> (16 + (index and 15)) shl ((index shr 4) - 3)
    }

    private companion object {
        const val MAX_SETS = 16
    }
}

/** Description of one set of planes: the colors, or the transparency that is stored between them. */
internal class JpegXrPlanes(reader: JpegXrBitReader, depth: JpegXrDepth) {
    val layout: JpegXrLayout
    val channels: Int

    /** The numbers have three more bits than the picture. */
    val isScaled: Boolean
    val bands: JpegXrBands

    /** Bits that were cut off, or the length of the mantissa of floating point numbers. */
    val shift: Int
    val exponentBias: Int

    /** The steps for the whole picture, null when each tile has its own. */
    val dc: JpegXrQuantizers?
    val low: JpegXrQuantizers?
    val high: JpegXrQuantizers?

    val hasSmallChroma: Boolean get() = layout == JpegXrLayout.Yuv420 || layout == JpegXrLayout.Yuv422

    init {
        val layoutNumber = reader.read(3)
        layout = JpegXrLayout.entries.firstOrNull { it.number == layoutNumber } ?: throw damagedPicture()
        isScaled = reader.readFlag()
        bands = JpegXrBands.entries.getOrNull(reader.read(4)) ?: throw damagedPicture()
        channels = when (layout) {
            JpegXrLayout.Gray -> 1
            JpegXrLayout.Yuvk -> 4
            JpegXrLayout.Separate -> reader.read(4) + 1
            else -> 3
        }
        // The place of the small chroma samples and unused bits: no program uses other values than the usual ones.
        reader.read(if (layout == JpegXrLayout.Gray || layout == JpegXrLayout.Yuvk) 0 else if (layout == JpegXrLayout.Separate) 4 else 8)

        val isFloat = depth == JpegXrDepth.Float
        shift = if (isFloat || depth == JpegXrDepth.Bit16 || depth == JpegXrDepth.Signed16 || depth == JpegXrDepth.Bit32 || depth == JpegXrDepth.Signed32) reader.read(8) else 0
        exponentBias = if (isFloat) reader.read(8).toByte().toInt() else 0
        if (shift >= 32 || (isFloat && shift > 23)) throw damagedPicture()

        dc = if (reader.readFlag()) readQuantizers(reader, true) else null
        low = if (bands == JpegXrBands.OnlyDc) null else if (reader.readFlag()) dc else if (reader.readFlag()) readQuantizers(reader, true) else null
        high = if (bands == JpegXrBands.OnlyDc || bands == JpegXrBands.NoHigh) null else if (reader.readFlag()) low else if (reader.readFlag()) readQuantizers(reader, false) else null
        reader.align()
    }

    private fun readQuantizers(reader: JpegXrBitReader, isLow: Boolean) = JpegXrQuantizers(channels).apply { readSet(reader, 0, isScaled, isLow) }
}

/**
 * The start of a JPEG XR stream: size, tiles, kind of the numbers and the place of every packet.
 * The list of the packets is left out when only the description is needed.
 */
internal class JpegXrHeader(reader: JpegXrBitReader, offset: Int, withPackets: Boolean) {
    /** Size of the picture without the cut off borders. */
    val width: Int
    val height: Int

    /** Pixels that are cut off at the left and at the top. */
    val left: Int
    val top: Int

    /** Number of macroblocks of 16 x 16 pixels. */
    val columns: Int
    val rows: Int

    /** First macroblock of each tile column and tile row, at the end the number of all macroblocks. */
    val tileLeft: IntArray
    val tileTop: IntArray

    /** Each frequency band of a tile has its own packet. */
    val isByFrequency: Boolean

    /** The filter between the blocks: 0 none, 1 between small blocks, 2 between macroblocks, too. */
    val overlap: Int

    /** The filter stops at the borders of the tiles. */
    val hasHardTiles: Boolean

    /** Files of the time before the standard, they use a different filter. */
    val isOldVersion: Boolean

    /** The number of the cut off lowest bits is stored in each tile. */
    val hasTrimmedBits: Boolean
    val isRedBlueSwapped: Boolean

    /** Black and white pictures: 1 is black. */
    val isInverted: Boolean
    val colors: JpegXrColors
    val depth: JpegXrDepth
    val planes: JpegXrPlanes

    /** The transparency when it is stored together with the colors. */
    val alpha: JpegXrPlanes?

    /** Number of packets of a tile. */
    val packetsPerTile: Int

    /** Place of every packet in the file, -1 for a missing one. */
    val packets: IntArray

    init {
        if (!reader.tryStart(offset)) throw incompletePicture()
        for (expected in SIGNATURE) if (reader.read(8) != expected.code) throw damagedPicture()
        val version = reader.read(4)
        val subversion = reader.read(4)
        if (version != 1 || (subversion != 0 && subversion != 1 && subversion != 9)) {
            val format = "$version.$subversion"
            throw FormatException(t("PS Multi Tools cannot read the JPEG XR format {0}.", format))
        }
        isOldVersion = subversion == 0
        hasHardTiles = subversion == 9

        val hasTiles = reader.readFlag()
        isByFrequency = reader.readFlag()
        reader.read(3) // The direction of the picture: only the one of the container counts.
        val hasIndex = reader.readFlag()
        overlap = reader.read(2)
        val isShort = reader.readFlag()
        reader.read(1) // More than 16 bits are needed: this decoder always has 32.
        val isCropped = reader.readFlag()
        hasTrimmedBits = reader.readFlag()
        val hasStretching = reader.readFlag()
        isRedBlueSwapped = reader.readFlag()
        reader.read(1) // Premultiplied alpha: the pixel format of the container tells it, too.
        val hasAlpha = reader.readFlag()
        val colorNumber = reader.read(4)
        colors = JpegXrColors.entries.firstOrNull { it.number == colorNumber } ?: throw damagedPicture()
        val depthNumber = reader.read(4)
        isInverted = depthNumber == INVERTED_BIT1
        depth = if (isInverted) JpegXrDepth.Bit1 else JpegXrDepth.entries.getOrNull(depthNumber) ?: throw damagedPicture()
        if (overlap > 2) throw damagedPicture()

        val sizeBits = if (isShort) 16 else 32
        val fullWidth = (reader.read(sizeBits).toLong() and 0xFFFFFFFFL) + 1
        val fullHeight = (reader.read(sizeBits).toLong() and 0xFFFFFFFFL) + 1
        Pictures.checkSize(fullWidth, fullHeight)
        val tileColumns = if (hasTiles) reader.read(12) + 1 else 1
        val tileRows = if (hasTiles) reader.read(12) + 1 else 1
        if (!hasIndex && (isByFrequency || tileColumns + tileRows > 2)) throw damagedPicture()
        tileLeft = readTiles(reader, tileColumns, isShort)
        tileTop = readTiles(reader, tileRows, isShort)
        if (hasStretching) {
            var count = tileColumns * tileRows
            while (count-- > 0 && !reader.isPastEnd) reader.read(8)
        }

        var visibleWidth = fullWidth.toInt()
        var visibleHeight = fullHeight.toInt()
        val inside = MACROBLOCK_SIZE - 1
        top = if (isCropped) reader.read(6) else 0
        left = if (isCropped) reader.read(6) else 0
        val bottom = if (isCropped) reader.read(6) else -visibleHeight and inside
        val right = if (isCropped) reader.read(6) else -visibleWidth and inside
        if (((visibleWidth + left + right) and inside) + ((visibleHeight + top + bottom) and inside) != 0) {
            // Some programs count the cut off pixels as part of the size.
            if ((visibleWidth and inside) + (visibleHeight and inside) + left + top != 0 || visibleWidth <= right || visibleHeight <= bottom) throw damagedPicture()
            visibleWidth -= right
            visibleHeight -= bottom
        }
        width = visibleWidth
        height = visibleHeight
        columns = (width + left + right) / MACROBLOCK_SIZE
        rows = (height + top + bottom) / MACROBLOCK_SIZE
        setEnd(tileLeft, columns)
        setEnd(tileTop, rows)
        reader.align()

        planes = JpegXrPlanes(reader, depth)
        alpha = if (hasAlpha) JpegXrPlanes(reader, depth) else null
        if (reader.isPastEnd) throw incompletePicture()
        if (alpha != null && (alpha.layout != JpegXrLayout.Gray || alpha.bands != planes.bands)) throw damagedPicture()
        if (depth == JpegXrDepth.Bit1 && planes.channels > 1) throw damagedPicture() // Black and white has only one plane.

        packetsPerTile = if (!isByFrequency) 1 else when (planes.bands) {
            JpegXrBands.OnlyDc -> 1
            JpegXrBands.NoHigh -> 2
            JpegXrBands.NoPlainBits -> 3
            JpegXrBands.All -> 4
        }
        packets = if (withPackets) readPackets(reader, tileColumns * tileRows * packetsPerTile, hasIndex) else IntArray(0)
    }

    private fun readTiles(reader: JpegXrBitReader, count: Int, isShort: Boolean): IntArray {
        val starts = IntArray(count + 1)
        for (i in 1 until count) starts[i] = starts[i - 1] + reader.read(if (isShort) 8 else 16)
        return starts
    }

    /** Every tile needs at least one macroblock. */
    private fun setEnd(starts: IntArray, end: Int) {
        starts[starts.size - 1] = end
        for (i in 1 until starts.size) if (starts[i] <= starts[i - 1]) throw damagedPicture()
    }

    private fun readPackets(reader: JpegXrBitReader, count: Int, hasIndex: Boolean): IntArray {
        // Every packet has at least one byte in the list.
        if (hasIndex && (reader.read(16) != 1 || count > reader.remaining)) throw damagedPicture()
        val places = LongArray(count)
        if (hasIndex) for (i in 0 until count) places[i] = readOffset(reader)
        // The packets start after one more number, the size of information that nobody needs.
        var start = maxOf(0, readOffset(reader))
        reader.align()
        start += reader.position
        return IntArray(count) { if (places[it] >= 0 && start + places[it] in 0..Int.MAX_VALUE) (start + places[it]).toInt() else -1 }
    }

    /** Reads a number with 2, 5 or 9 bytes. -1: there is none. */
    private fun readOffset(reader: JpegXrBitReader): Long {
        val first = reader.read(8)
        if (first < FOUR_BYTES) return ((first shl 8) or reader.read(8)).toLong()
        if (first > EIGHT_BYTES) return -1
        val high = if (first == EIGHT_BYTES) reader.read(32).toLong() shl 32 else 0
        return high or (reader.read(32).toLong() and 0xFFFFFFFFL)
    }

    companion object {
        const val SIGNATURE = "WMPHOTO\u0000"
        private const val MACROBLOCK_SIZE = 16
        private const val INVERTED_BIT1 = 15
        private const val FOUR_BYTES = 0xFB
        private const val EIGHT_BYTES = 0xFC
    }
}
