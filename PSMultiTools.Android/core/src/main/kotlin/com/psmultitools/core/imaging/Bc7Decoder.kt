package com.psmultitools.core.imaging

/** BC7: eight modes with one to three pairs of colors for each block. */
internal class Bc7Decoder : BlockDecoder {
    /**
     * @property parts Number of color pairs.
     * @property partBits Number of bits for the pattern that gives every pixel its pair.
     * @property turnBits Number of bits for the color that changes its place with alpha.
     * @property choiceBits 1 when a bit tells which indices are for the colors.
     * @property sharedBits 1 when the two colors of a pair have a common lowest bit.
     * @property ownBits 1 when every color has its own lowest bit.
     * @property alphaIndexBits Length of the second indices, 0 when there are none.
     */
    private class Mode(
        val parts: Int,
        val partBits: Int,
        val turnBits: Int,
        val choiceBits: Int,
        val colorBits: Int,
        val alphaBits: Int,
        val ownBits: Int,
        val sharedBits: Int,
        val indexBits: Int,
        val alphaIndexBits: Int,
    )

    private val bits = BlockBits()

    /** Red, green, blue and alpha of up to three pairs. */
    private val ends = IntArray(6 * 4)
    private val indices = IntArray(16)
    private val alphaIndices = IntArray(16)

    override fun decode(data: ByteArray, offset: Int, pixels: IntArray) {
        val number = Integer.numberOfTrailingZeros(data[offset].toInt() or 0x100)
        if (number > 7) {
            pixels.fill(DAMAGED_BLOCK)
            return
        }
        val mode = MODES[number]
        bits.start(data, offset)
        bits.read(number + 1)
        val partition = bits.read(mode.partBits)
        val turn = bits.read(mode.turnBits)
        val isSwapped = bits.read(mode.choiceBits) == 1
        readEnds(mode)

        readIndices(mode.indexBits, mode.parts, partition, indices)
        if (mode.alphaIndexBits > 0) readIndices(mode.alphaIndexBits, 1, 0, alphaIndices)
        val colorIndices = if (isSwapped) alphaIndices else indices
        val otherIndices = if (mode.alphaIndexBits == 0 || isSwapped) indices else alphaIndices
        val weights = BlockTables.WEIGHTS[if (isSwapped) mode.alphaIndexBits else mode.indexBits]
        val otherWeights = BlockTables.WEIGHTS[if (mode.alphaIndexBits == 0 || isSwapped) mode.indexBits else mode.alphaIndexBits]

        for (i in 0 until 16) {
            val at = partOf(mode.parts, partition, i) * 8
            val weight = weights[colorIndices[i]]
            val red = mix(ends[at], ends[at + 4], weight)
            val green = mix(ends[at + 1], ends[at + 5], weight)
            val blue = mix(ends[at + 2], ends[at + 6], weight)
            val alpha = mix(ends[at + 3], ends[at + 7], otherWeights[otherIndices[i]])
            pixels[i] = when (turn) {
                0 -> (alpha shl 24) or (red shl 16) or (green shl 8) or blue
                1 -> (red shl 24) or (alpha shl 16) or (green shl 8) or blue
                2 -> (green shl 24) or (red shl 16) or (alpha shl 8) or blue
                else -> (blue shl 24) or (red shl 16) or (green shl 8) or alpha
            }
        }
    }

    /** The colors stand one after the other: red of all, green of all, blue of all, alpha of all, then the lowest bits. */
    private fun readEnds(mode: Mode) {
        val count = mode.parts * 2
        for (channel in 0 until 3) for (i in 0 until count) ends[i * 4 + channel] = bits.read(mode.colorBits)
        for (i in 0 until count) ends[i * 4 + 3] = bits.read(mode.alphaBits)
        val extra = mode.ownBits or mode.sharedBits
        var lowest = 0
        for (i in 0 until count) {
            if (mode.ownBits == 1 || (mode.sharedBits == 1 && i and 1 == 0)) lowest = bits.read(1)
            for (channel in 0 until 4) {
                val size = if (channel == 3) mode.alphaBits else mode.colorBits
                val value = if (extra == 1) (ends[i * 4 + channel] shl 1) or lowest else ends[i * 4 + channel]
                ends[i * 4 + channel] = if (size == 0) 255 else expand(value, size + extra)
            }
        }
    }

    /** The highest bits fill the missing low ones. */
    private fun expand(value: Int, size: Int): Int {
        val high = value shl (8 - size)
        return high or (high ushr size)
    }

    private fun readIndices(size: Int, parts: Int, partition: Int, target: IntArray) {
        // The highest bit of one index in each part is always zero and not stored.
        val second = if (parts == 2) BlockTables.TWO_ANCHORS[partition] else if (parts == 3) BlockTables.THREE_ANCHORS_SECOND[partition] else 0
        val third = if (parts == 3) BlockTables.THREE_ANCHORS_THIRD[partition] else 0
        for (i in 0 until 16) target[i] = bits.read(if (i == 0 || i == second || i == third) size - 1 else size)
    }

    private fun partOf(parts: Int, partition: Int, pixel: Int): Int = when (parts) {
        1 -> 0
        2 -> (BlockTables.TWO_PARTS[partition] ushr pixel) and 1
        else -> (BlockTables.THREE_PARTS[partition] ushr (pixel * 2)).toInt() and 3
    }

    private fun mix(first: Int, second: Int, weight: Int): Int = (first * (64 - weight) + second * weight + 32) ushr 6

    private companion object {
        val MODES = arrayOf(
            Mode(3, 4, 0, 0, 4, 0, 1, 0, 3, 0),
            Mode(2, 6, 0, 0, 6, 0, 0, 1, 3, 0),
            Mode(3, 6, 0, 0, 5, 0, 0, 0, 2, 0),
            Mode(2, 6, 0, 0, 7, 0, 1, 0, 2, 0),
            Mode(1, 0, 2, 1, 5, 6, 0, 0, 2, 3),
            Mode(1, 0, 2, 0, 7, 8, 0, 0, 2, 2),
            Mode(1, 0, 0, 0, 7, 7, 1, 0, 4, 0),
            Mode(2, 6, 0, 0, 5, 5, 1, 0, 2, 0),
        )
    }
}
