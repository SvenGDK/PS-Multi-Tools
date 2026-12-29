package com.psmultitools.core.imaging

/** Turns samples into the numbers of the picture: undoes the change of the color space, adds the middle value and removes what is out of range. */
internal object JpegXrNumbers {
    private const val SCALED_BITS = 3

    /** Largest number of each channel, 0 when all numbers are possible. */
    fun highestOf(depth: JpegXrDepth): Int = when (depth) {
        JpegXrDepth.Bit1 -> 1
        JpegXrDepth.Bit5 -> 31
        JpegXrDepth.Bit565 -> 63
        JpegXrDepth.Bit8 -> 255
        JpegXrDepth.Bit10 -> 1023
        JpegXrDepth.Bit16 -> 65535
        else -> 0
    }

    /** Converts a part of a line of all color planes in place. RGB pictures with only one plane are gray. */
    fun convert(header: JpegXrHeader, lines: Array<IntArray>, from: Int, count: Int) {
        val planes = header.planes
        val shift = if (planes.isScaled) SCALED_BITS else 0
        val middle = if (header.colors == JpegXrColors.Rgbe) 0 else middleOf(header.depth, planes.shift) shl shift
        val rounding = roundingOf(header.depth, planes)
        var channels = planes.channels
        val end = from + count
        if (header.depth == JpegXrDepth.Bit1) {
            val limit = if (planes.isScaled) 4 else 1
            val white = if (header.isInverted) 0 else 1
            val line = lines[0]
            for (x in from until end) line[x] = if (line[x] >= limit) white else 1 - white
            return
        }

        if (channels >= 3 && (header.colors == JpegXrColors.Rgb || header.colors == JpegXrColors.Rgbe)) {
            channels = 3
            toRgb(lines, from, end, middle + rounding, shift)
            // The names of the packed formats start with the lowest bits: blue. Without the mark in the file the first color is there.
            val isPacked = header.depth == JpegXrDepth.Bit5 || header.depth == JpegXrDepth.Bit565 || header.depth == JpegXrDepth.Bit10
            if (isPacked && !header.isRedBlueSwapped) swap(lines[0], lines[2], from, end)
        } else if (header.colors == JpegXrColors.Cmyk && channels == 4) toCmyk(lines, from, end, middle, rounding, shift)
        else for (channel in 0 until channels) {
            val line = lines[channel]
            for (x in from until end) line[x] = (line[x] + middle + rounding) shr shift
        }

        if (header.colors == JpegXrColors.Rgbe) return
        for (channel in 0 until channels) finish(lines[channel], from, end, header.depth, planes, channels > 1 && channel != 1)
    }

    /** Converts a part of a line of the transparency that is stored together with the colors. */
    fun convertAlpha(header: JpegXrHeader, planes: JpegXrPlanes, line: IntArray, from: Int, count: Int) {
        val shift = if (planes.isScaled) SCALED_BITS else 0
        val bias = (middleOf(header.depth, planes.shift) shl shift) + roundingOf(header.depth, planes)
        for (x in from until from + count) line[x] = (line[x] + bias) shr shift
        finish(line, from, from + count, header.depth, planes, false)
    }

    private fun middleOf(depth: JpegXrDepth, cutBits: Int): Int = when (depth) {
        JpegXrDepth.Bit5 -> 16
        JpegXrDepth.Bit565 -> 32
        JpegXrDepth.Bit8 -> 128
        JpegXrDepth.Bit10 -> 512
        JpegXrDepth.Bit16 -> 32768 shr cutBits
        JpegXrDepth.Bit32 -> Int.MIN_VALUE shr cutBits
        else -> 0
    }

    private fun roundingOf(depth: JpegXrDepth, planes: JpegXrPlanes): Int = if (!planes.isScaled) 0 else if (depth == JpegXrDepth.Bit16 || depth == JpegXrDepth.Bit32) 4 else 3

    private fun toRgb(lines: Array<IntArray>, from: Int, end: Int, bias: Int, shift: Int) {
        val first = lines[0]
        val second = lines[1]
        val third = lines[2]
        for (x in from until end) {
            var g = first[x] + bias
            var r = -second[x]
            var b = third[x]
            g -= r shr 1
            r -= ((b + 1) shr 1) - g
            b += r
            first[x] = r shr shift
            second[x] = g shr shift
            third[x] = b shr shift
        }
    }

    private fun swap(first: IntArray, second: IntArray, from: Int, end: Int) {
        for (x in from until end) {
            val value = first[x]
            first[x] = second[x]
            second[x] = value
        }
    }

    private fun toCmyk(lines: Array<IntArray>, from: Int, end: Int, middle: Int, rounding: Int, shift: Int) {
        for (x in from until end) {
            var m = middle - lines[0][x]
            var c = lines[1][x]
            var y = -lines[2][x]
            var k = lines[3][x] + rounding
            k -= (m + 1) shr 1
            m -= (c shr 1) - k
            c -= ((y + 1) shr 1) - m
            y += c
            lines[0][x] = c shr shift
            lines[1][x] = m shr shift
            lines[2][x] = y shr shift
            lines[3][x] = k shr shift
        }
    }

    private fun finish(line: IntArray, from: Int, end: Int, depth: JpegXrDepth, planes: JpegXrPlanes, isRedOrBlue: Boolean) {
        val cutBits = planes.shift
        when (depth) {
            JpegXrDepth.Bit565 -> if (isRedOrBlue) limit(line, from, end, 1, 0, 0, 31) else limit(line, from, end, 0, 0, 0, 63)
            JpegXrDepth.Signed16 -> limit(line, from, end, 0, cutBits, -32768, 32767)
            JpegXrDepth.Bit32, JpegXrDepth.Signed32 -> for (x in from until end) line[x] = line[x] shl cutBits
            // The numbers are the bits of the floating point number, negative ones count backwards.
            JpegXrDepth.Half -> for (x in from until end) {
                val value = line[x]
                val sign = value shr 31
                line[x] = (((value and 0x7FFF) xor sign) - sign) and 0xFFFF
            }
            JpegXrDepth.Float -> for (x in from until end) line[x] = toFloat(line[x], planes.exponentBias, cutBits)
            else -> limit(line, from, end, 0, if (depth == JpegXrDepth.Bit16) cutBits else 0, 0, highestOf(depth))
        }
    }

    private fun limit(line: IntArray, from: Int, end: Int, right: Int, left: Int, lowest: Int, highest: Int) {
        for (x in from until end) line[x] = maxOf(lowest, minOf(highest, (line[x] shr right) shl left))
    }

    /** Makes the bits of a floating point number from a shorter one with its own length of the mantissa and its own exponents. */
    private fun toFloat(number: Int, exponentBias: Int, mantissaBits: Int): Int {
        val sign = number shr 31
        val one = 1 shl mantissaBits
        val value = (number xor sign) - sign
        var exponent = value ushr mantissaBits
        var mantissa = value and (one - 1)
        if (exponent == 0) exponent = 1 else mantissa = mantissa or one
        exponent += FLOAT_BIAS - exponentBias
        while (mantissa in 1 until one && exponent > 1) {
            exponent--
            mantissa = mantissa shl 1
        }
        if (mantissa < one) exponent = 0 else mantissa = mantissa xor one
        return (sign and Int.MIN_VALUE) or (exponent shl FLOAT_BITS) or (mantissa shl (FLOAT_BITS - mantissaBits))
    }

    private const val FLOAT_BITS = 23
    private const val FLOAT_BIAS = 127
}
