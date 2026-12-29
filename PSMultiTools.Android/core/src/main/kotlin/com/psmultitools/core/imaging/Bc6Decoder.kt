package com.psmultitools.core.imaging

import com.psmultitools.core.io.u8
import kotlin.math.pow
import kotlin.math.round

/** BC6: light values with 16 bits. They are turned into the colors of a normal picture, brighter parts than white become white. */
internal class Bc6Decoder(private val isSigned: Boolean) : BlockDecoder {
    /**
     * One of the 14 ways to store the four colors w, x, y and z.
     * @property colorBits Length of the first color.
     * @property otherBits Length of the other colors for red, green and blue.
     * @property isDifference True when the other colors are the difference to the first one.
     * @property order Where the bits of the block belong. Each number has the color (0 to 11, three for each of w, x, y and z) times 16 and the number of the bit.
     */
    private class Mode(val colorBits: Int, val otherBits: IntArray, val isDifference: Boolean, order: String) {
        val order: IntArray = order.split(' ').flatMap { part ->
            val target = "rgb".indexOf(part[0]) + 3 * "wxyz".indexOf(part[1])
            val (from, to) = part.substring(2).split('-').map { it.toInt() }.let { it.first() to it.last() }
            (if (from <= to) from..to else from downTo to).map { target * 16 + it }
        }.toIntArray()

        /** Only the modes with two pairs of colors use y and z. */
        val hasTwoParts: Boolean = this.order.any { it / 16 >= 6 }
    }

    private val bits = BlockBits()
    private val ends = IntArray(12)

    override fun decode(data: ByteArray, offset: Int, pixels: IntArray) {
        bits.start(data, offset)
        // The first two modes have two bits, all others five.
        val start = data.u8(offset)
        val mode = MODES[if (start and 2 == 0) start and 1 else start and 31]
        if (mode == null) {
            pixels.fill(DAMAGED_BLOCK)
            return
        }
        bits.read(if (start and 2 == 0) 2 else 5)
        ends.fill(0)
        for (place in mode.order) ends[place / 16] = ends[place / 16] or (bits.read(1) shl (place and 15))
        val partition = if (mode.hasTwoParts) bits.read(5) else 0
        prepareEnds(mode)

        val size = if (mode.hasTwoParts) 3 else 4
        val weights = BlockTables.WEIGHTS[size]
        val second = if (mode.hasTwoParts) BlockTables.TWO_ANCHORS[partition] else 0
        for (i in 0 until 16) {
            val weight = weights[bits.read(if (i == 0 || i == second) size - 1 else size)]
            val at = if (mode.hasTwoParts) ((BlockTables.TWO_PARTS[partition] ushr i) and 1) * 6 else 0
            pixels[i] = (0xFF shl 24) or (colorOf(at, weight) shl 16) or (colorOf(at + 1, weight) shl 8) or colorOf(at + 2, weight)
        }
    }

    private fun prepareEnds(mode: Mode) {
        val size = mode.colorBits
        val mask = (1 shl size) - 1
        for (i in ends.indices) {
            val channel = i % 3
            if (i < 3) {
                if (isSigned) ends[i] = extend(ends[i], size)
                continue
            }
            if (mode.isDifference) {
                ends[i] = (ends[channel] + extend(ends[i], mode.otherBits[channel])) and mask
                if (isSigned) ends[i] = extend(ends[i], size)
            } else if (isSigned) {
                ends[i] = extend(ends[i], mode.otherBits[channel])
            }
        }
        for (i in ends.indices) ends[i] = if (isSigned) scaleSigned(ends[i], size) else scale(ends[i], size)
    }

    /** Copies the sign of a short number into all higher bits. */
    private fun extend(value: Int, size: Int): Int = (value shl (32 - size)) shr (32 - size)

    /** Spreads a number over the full range of 16 bits. */
    private fun scale(value: Int, size: Int): Int = when {
        size >= 15 || value == 0 -> value
        value == (1 shl size) - 1 -> 0xFFFF
        else -> ((value shl 15) + 0x4000) ushr (size - 1)
    }

    private fun scaleSigned(value: Int, size: Int): Int {
        if (size >= 16 || value == 0) return value
        val positive = if (value < 0) -value else value
        val scaled = if (positive >= (1 shl (size - 1)) - 1) 0x7FFF else ((positive shl 15) + 0x4000) ushr (size - 1)
        return if (value < 0) -scaled else scaled
    }

    private fun colorOf(at: Int, weight: Int): Int {
        val value = (ends[at] * (64 - weight) + ends[at + 3] * weight + 32) shr 6
        // Negative light is black.
        val half = if (isSigned) (value * 31) shr 5 else (value * 31) ushr 6
        return if (half <= 0) 0 else if (half >= BRIGHTNESS.size) 255 else BRIGHTNESS[half].toInt() and 0xFF
    }

    private companion object {
        /** The color for each number from 0 to 1 in the format with 16 bits (5 bits exponent, 10 bits value). */
        val BRIGHTNESS = ByteArray(0x3C01) { half ->
            val exponent = half ushr 10
            val value = half and 0x3FF
            val light = if (exponent == 0) value / 16777216f else (1024 + value) * 2f.pow(exponent - 25)
            round(255 * light.pow(1 / 2.2f)).toInt().toByte()
        }

        val MODES = arrayOfNulls<Mode>(32).also { modes ->
            val end = "gz4 gy0-3 gx0-4 bz0 gz0-3 bx0-4 bz1 by0-3 ry0-4 bz2 rz0-4 bz3"
            modes[0x00] = Mode(10, intArrayOf(5, 5, 5), true, "gy4 by4 bz4 rw0-9 gw0-9 bw0-9 rx0-4 $end")
            modes[0x01] = Mode(
                7, intArrayOf(6, 6, 6), true,
                "gy5 gz4-5 rw0-6 bz0-1 by4 gw0-6 by5 bz2 gy4 bw0-6 bz3 bz5 bz4 rx0-5 gy0-3 gx0-5 gz0-3 bx0-5 by0-3 ry0-5 rz0-5",
            )
            modes[0x02] = Mode(11, intArrayOf(5, 4, 4), true, "rw0-9 gw0-9 bw0-9 rx0-4 rw10 gy0-3 gx0-3 gw10 bz0 gz0-3 bx0-3 bw10 bz1 by0-3 ry0-4 bz2 rz0-4 bz3")
            modes[0x06] = Mode(11, intArrayOf(4, 5, 4), true, "rw0-9 gw0-9 bw0-9 rx0-3 rw10 gz4 gy0-3 gx0-4 gw10 gz0-3 bx0-3 bw10 bz1 by0-3 ry0-3 bz0 bz2 rz0-3 gy4 bz3")
            modes[0x0A] = Mode(11, intArrayOf(4, 4, 5), true, "rw0-9 gw0-9 bw0-9 rx0-3 rw10 by4 gy0-3 gx0-3 gw10 bz0 gz0-3 bx0-4 bw10 by0-3 ry0-3 bz1-2 rz0-3 bz4 bz3")
            modes[0x0E] = Mode(9, intArrayOf(5, 5, 5), true, "rw0-8 by4 gw0-8 gy4 bw0-8 bz4 rx0-4 $end")
            modes[0x12] = Mode(8, intArrayOf(6, 5, 5), true, "rw0-7 gz4 by4 gw0-7 bz2 gy4 bw0-7 bz3-4 rx0-5 gy0-3 gx0-4 bz0 gz0-3 bx0-4 bz1 by0-3 ry0-5 rz0-5")
            modes[0x16] = Mode(8, intArrayOf(5, 6, 5), true, "rw0-7 bz0 by4 gw0-7 gy5 gy4 bw0-7 gz5 bz4 rx0-4 gz4 gy0-3 gx0-5 gz0-3 bx0-4 bz1 by0-3 ry0-4 bz2 rz0-4 bz3")
            modes[0x1A] = Mode(8, intArrayOf(5, 5, 6), true, "rw0-7 bz1 by4 gw0-7 by5 gy4 bw0-7 bz5 bz4 rx0-4 gz4 gy0-3 gx0-4 bz0 gz0-3 bx0-5 by0-3 ry0-4 bz2 rz0-4 bz3")
            modes[0x1E] = Mode(
                6, intArrayOf(6, 6, 6), false,
                "rw0-5 gz4 bz0-1 by4 gw0-5 gy5 by5 bz2 gy4 bw0-5 gz5 bz3 bz5 bz4 rx0-5 gy0-3 gx0-5 gz0-3 bx0-5 by0-3 ry0-5 rz0-5",
            )
            modes[0x03] = Mode(10, intArrayOf(10, 10, 10), false, "rw0-9 gw0-9 bw0-9 rx0-9 gx0-9 bx0-9")
            modes[0x07] = Mode(11, intArrayOf(9, 9, 9), true, "rw0-9 gw0-9 bw0-9 rx0-8 rw10 gx0-8 gw10 bx0-8 bw10")
            modes[0x0B] = Mode(12, intArrayOf(8, 8, 8), true, "rw0-9 gw0-9 bw0-9 rx0-7 rw11-10 gx0-7 gw11-10 bx0-7 bw11-10")
            modes[0x0F] = Mode(16, intArrayOf(4, 4, 4), true, "rw0-9 gw0-9 bw0-9 rx0-3 rw15-10 gx0-3 gw15-10 bx0-3 bw15-10")
        }
    }
}
