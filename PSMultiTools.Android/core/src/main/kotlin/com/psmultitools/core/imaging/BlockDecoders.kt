package com.psmultitools.core.imaging

import com.psmultitools.core.io.i32le
import com.psmultitools.core.io.i64le
import com.psmultitools.core.io.u16le
import com.psmultitools.core.io.u8
import kotlin.math.round
import kotlin.math.sqrt

/** Decodes one block of 4 x 4 pixels. An object keeps its work space, so every thread needs its own. */
internal interface BlockDecoder {
    /** @param pixels Gets 16 pixels with alpha, red, green and blue from the highest to the lowest byte. */
    fun decode(data: ByteArray, offset: Int, pixels: IntArray)
}

private const val OPAQUE = 0xFF shl 24

/** The color of blocks with a mode that does not exist: magenta. */
internal const val DAMAGED_BLOCK = 0xFFFF00FF.toInt()

/** Two colors with 16 bits and an index of two bits for each pixel. */
private class ColorPart {
    private val colors = IntArray(4)

    /** @param canBeClear The order of the two colors tells whether the last one is transparent. Formats with their own alpha values do not use this. */
    fun decode(data: ByteArray, offset: Int, pixels: IntArray, canBeClear: Boolean) {
        val first = data.u16le(offset)
        val second = data.u16le(offset + 2)
        colors[0] = expand(first)
        colors[1] = expand(second)
        if (canBeClear && first <= second) {
            colors[2] = mix(colors[0], colors[1], 1, 2)
            colors[3] = 0
        } else {
            colors[2] = mix(colors[0], colors[1], 1, 3)
            colors[3] = mix(colors[0], colors[1], 2, 3)
        }
        var indices = data.i32le(offset + 4)
        for (i in 0 until 16) {
            pixels[i] = colors[indices and 3]
            indices = indices ushr 2
        }
    }

    /** 5 bits red, 6 bits green and 5 bits blue. The highest bits fill the missing low ones. */
    private fun expand(color: Int): Int {
        val red = color ushr 11
        val green = (color ushr 5) and 0x3F
        val blue = color and 0x1F
        return OPAQUE or (((red shl 3) or (red ushr 2)) shl 16) or (((green shl 2) or (green ushr 4)) shl 8) or (blue shl 3) or (blue ushr 2)
    }

    private fun mix(first: Int, second: Int, part: Int, parts: Int): Int =
        OPAQUE or (mixByte(first, second, 16, part, parts) shl 16) or (mixByte(first, second, 8, part, parts) shl 8) or mixByte(first, second, 0, part, parts)

    private fun mixByte(first: Int, second: Int, shift: Int, part: Int, parts: Int): Int =
        (((first ushr shift) and 0xFF) * (parts - part) + ((second ushr shift) and 0xFF) * part) / parts
}

/** Two values with 8 bits and an index of three bits for each pixel. */
private class ValuePart {
    private val values = IntArray(8)

    /** Puts 16 values from 0 to 255 into [result]. */
    fun decode(data: ByteArray, offset: Int, result: IntArray) {
        val first = data.u8(offset)
        val second = data.u8(offset + 1)
        values[0] = first
        values[1] = second
        if (first > second) {
            for (i in 1..6) values[i + 1] = (first * (7 - i) + second * i + 3) / 7
        } else {
            for (i in 1..4) values[i + 1] = (first * (5 - i) + second * i + 2) / 5
            values[6] = 0
            values[7] = 255
        }
        var indices = data.i64le(offset) ushr 16
        for (i in 0 until 16) {
            result[i] = values[(indices and 7).toInt()]
            indices = indices ushr 3
        }
    }
}

internal class Bc1Decoder : BlockDecoder {
    private val colors = ColorPart()

    override fun decode(data: ByteArray, offset: Int, pixels: IntArray) = colors.decode(data, offset, pixels, canBeClear = true)
}

internal class Bc2Decoder : BlockDecoder {
    private val colors = ColorPart()

    override fun decode(data: ByteArray, offset: Int, pixels: IntArray) {
        colors.decode(data, offset + 8, pixels, canBeClear = false)
        val alpha = data.i64le(offset)
        for (i in 0 until 16) pixels[i] = (pixels[i] and 0xFFFFFF) or ((((alpha ushr (i * 4)) and 15).toInt() * 17) shl 24)
    }
}

internal class Bc3Decoder : BlockDecoder {
    private val colors = ColorPart()
    private val alpha = ValuePart()
    private val values = IntArray(16)

    override fun decode(data: ByteArray, offset: Int, pixels: IntArray) {
        colors.decode(data, offset + 8, pixels, canBeClear = false)
        alpha.decode(data, offset, values)
        for (i in 0 until 16) pixels[i] = (pixels[i] and 0xFFFFFF) or (values[i] shl 24)
    }
}

/** One value for each pixel, shown as grey. */
internal class Bc4Decoder : BlockDecoder {
    private val grey = ValuePart()

    override fun decode(data: ByteArray, offset: Int, pixels: IntArray) {
        grey.decode(data, offset, pixels)
        for (i in 0 until 16) pixels[i] = OPAQUE or (pixels[i] * 0x010101)
    }
}

/** Two directions of a surface. The third one follows from them. */
internal class Bc5Decoder : BlockDecoder {
    private val part = ValuePart()
    private val reds = IntArray(16)
    private val greens = IntArray(16)

    override fun decode(data: ByteArray, offset: Int, pixels: IntArray) {
        part.decode(data, offset, reds)
        part.decode(data, offset + 8, greens)
        for (i in 0 until 16) pixels[i] = OPAQUE or (reds[i] shl 16) or (greens[i] shl 8) or thirdDirection(reds[i], greens[i])
    }

    private fun thirdDirection(red: Int, green: Int): Int {
        val x = red / 127.5f - 1
        val y = green / 127.5f - 1
        return round((sqrt(maxOf(0f, 1 - x * x - y * y)) + 1) * 127.5f).toInt().coerceIn(0, 255)
    }
}

/** Takes numbers of any length out of a block, the lowest bits first. */
internal class BlockBits {
    private var low = 0L
    private var high = 0L

    fun start(data: ByteArray, offset: Int) {
        low = data.i64le(offset)
        high = data.i64le(offset + 8)
    }

    fun read(count: Int): Int {
        if (count == 0) return 0
        val value = (low and ((1L shl count) - 1)).toInt()
        low = (low ushr count) or (high shl (64 - count))
        high = high ushr count
        return value
    }
}

/** What BC6 and BC7 have in common. */
internal object BlockTables {
    /** The weight of the second color for indices with two, three and four bits, from 0 to 64. */
    val WEIGHTS = arrayOf(
        intArrayOf(),
        intArrayOf(),
        intArrayOf(0, 21, 43, 64),
        intArrayOf(0, 9, 18, 27, 37, 46, 55, 64),
        intArrayOf(0, 4, 9, 13, 17, 21, 26, 30, 34, 38, 43, 47, 51, 55, 60, 64),
    )

    /** Which pixels belong to the second pair of colors: one bit for each pixel. */
    val TWO_PARTS = intArrayOf(
        0xCCCC, 0x8888, 0xEEEE, 0xECC8, 0xC880, 0xFEEC, 0xFEC8, 0xEC80, 0xC800, 0xFFEC, 0xFE80, 0xE800, 0xFFE8, 0xFF00, 0xFFF0, 0xF000,
        0xF710, 0x008E, 0x7100, 0x08CE, 0x008C, 0x7310, 0x3100, 0x8CCE, 0x088C, 0x3110, 0x6666, 0x366C, 0x17E8, 0x0FF0, 0x718E, 0x399C,
        0xAAAA, 0xF0F0, 0x5A5A, 0x33CC, 0x3C3C, 0x55AA, 0x9696, 0xA55A, 0x73CE, 0x13C8, 0x324C, 0x3BDC, 0x6996, 0xC33C, 0x9966, 0x0660,
        0x0272, 0x04E4, 0x4E40, 0x2720, 0xC936, 0x936C, 0x39C6, 0x639C, 0x9336, 0x9CC6, 0x817E, 0xE718, 0xCCF0, 0x0FCC, 0x7744, 0xEE22,
    )

    /** The number of the pair of colors with two bits for each pixel. */
    val THREE_PARTS = longArrayOf(
        0xAA685050, 0x6A5A5040, 0x5A5A4200, 0x5450A0A8, 0xA5A50000, 0xA0A05050, 0x5555A0A0, 0x5A5A5050,
        0xAA550000, 0xAA555500, 0xAAAA5500, 0x90909090, 0x94949494, 0xA4A4A4A4, 0xA9A59450, 0x2A0A4250,
        0xA5945040, 0x0A425054, 0xA5A5A500, 0x55A0A0A0, 0xA8A85454, 0x6A6A4040, 0xA4A45000, 0x1A1A0500,
        0x0050A4A4, 0xAAA59090, 0x14696914, 0x69691400, 0xA08585A0, 0xAA821414, 0x50A4A450, 0x6A5A0200,
        0xA9A58000, 0x5090A0A8, 0xA8A09050, 0x24242424, 0x00AA5500, 0x24924924, 0x24499224, 0x50A50A50,
        0x500AA550, 0xAAAA4444, 0x66660000, 0xA5A0A5A0, 0x50A050A0, 0x69286928, 0x44AAAA44, 0x66666600,
        0xAA444444, 0x54A854A8, 0x95809580, 0x96969600, 0xA85454A8, 0x80959580, 0xAA141414, 0x96960000,
        0xAAAA1414, 0xA05050A0, 0xA0A5A5A0, 0x96000000, 0x40804080, 0xA9A8A9A8, 0xAAAAAA44, 0x2A4A5254,
    )

    /** The pixel of the second part of two whose index has one bit less. In the first part it is always the first pixel. */
    val TWO_ANCHORS = intArrayOf(
        15, 15, 15, 15, 15, 15, 15, 15, 15, 15, 15, 15, 15, 15, 15, 15, 15, 2, 8, 2, 2, 8, 8, 15, 2, 8, 2, 2, 8, 8, 2, 2,
        15, 15, 6, 8, 2, 8, 15, 15, 2, 8, 2, 2, 2, 15, 15, 6, 6, 2, 6, 8, 15, 15, 2, 2, 15, 15, 15, 15, 15, 2, 2, 15,
    )

    /** The same for the second part of three. */
    val THREE_ANCHORS_SECOND = intArrayOf(
        3, 3, 15, 15, 8, 3, 15, 15, 8, 8, 6, 6, 6, 5, 3, 3, 3, 3, 8, 15, 3, 3, 6, 10, 5, 8, 8, 6, 8, 5, 15, 15,
        8, 15, 3, 5, 6, 10, 8, 15, 15, 3, 15, 5, 15, 15, 15, 15, 3, 15, 5, 5, 5, 8, 5, 10, 5, 10, 8, 13, 15, 12, 3, 3,
    )

    /** The same for the last part of three. */
    val THREE_ANCHORS_THIRD = intArrayOf(
        15, 8, 8, 3, 15, 15, 3, 8, 15, 15, 15, 15, 15, 15, 15, 8, 15, 8, 15, 3, 15, 8, 15, 8, 3, 15, 6, 10, 15, 15, 10, 8,
        15, 3, 15, 10, 10, 8, 9, 10, 6, 15, 8, 15, 3, 6, 6, 8, 15, 3, 15, 15, 15, 15, 15, 15, 15, 15, 15, 15, 3, 15, 15, 8,
    )
}
