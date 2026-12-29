package com.psmultitools.core.imaging

import kotlin.math.pow

/**
 * Makes ordinary sRGB pixels of light, where 1 is white. A picture without anything brighter than white stays exactly as it is.
 * In HDR pictures a curve compresses the bright parts: dark and middle tones keep their brightness, and the sky or a lamp keeps its details and its color.
 */
internal class JpegXrTone private constructor(brightest: Double, scale: Double) {
    /** What light has to be multiplied with before [toPixel]. */
    val scale = scale.toFloat()

    private val knee: Float
    private val firstStep: Int

    /** The light after the curve for each step of the light before it, from the knee to the peak. */
    private val curve: FloatArray

    init {
        val peak = minOf(brightest, MOST_NITS / WHITE_NITS)
        if (peak <= ALMOST_WHITE) {
            knee = 1f
            firstStep = 0
            curve = FloatArray(0)
        } else {
            // The curve of BT.2390: a straight line up to the knee, after it a bend that ends at white. It works with the numbers of the PQ curve, because the eye sees equal steps there.
            val top = toPq(peak * WHITE_NITS)
            val white = toPq(WHITE_NITS) / top
            val start = 1.5 * white - 0.5
            firstStep = stepOf((fromPq(start * top) / WHITE_NITS).toFloat())
            knee = Float.fromBits(firstStep shl STEP_BITS)
            curve = FloatArray(stepOf(peak.toFloat()) - firstStep + 1) {
                val light = middleOf(firstStep + it)
                val place = toPq(light * WHITE_NITS) / top
                val t = ((place - start) / (1 - start)).coerceIn(0.0, 1.0)
                val t2 = t * t
                val t3 = t2 * t
                val bent = (2 * t3 - 3 * t2 + 1) * start + (t3 - 2 * t2 + t) * (1 - start) + (3 * t2 - 2 * t3) * white
                (if (place <= start) light else fromPq(bent * top) / WHITE_NITS).toFloat()
            }
        }
    }

    /** A pixel of linear light with the colors of BT.709 as alpha, red, green and blue. */
    fun toPixel(red: Float, green: Float, blue: Float): Int {
        var r = red
        var g = green
        var b = blue
        val low = if (r < g) (if (b < r) b else r) else if (b < g) b else g
        if (low < 0) {
            // A color that sRGB does not have. It moves in the direction of gray until it fits, that keeps brightness and hue.
            val gray = grayOf(r, g, b)
            if (gray <= 0) return OPAQUE
            val part = gray / (gray - low)
            r = gray + (r - gray) * part
            g = gray + (g - gray) * part
            b = gray + (b - gray) * part
        }

        // All colors get the same factor, so the hue does not change.
        val high = if (r > g) (if (b > r) b else r) else if (b > g) b else g
        if (high > knee) {
            val step = stepOf(high) - firstStep
            val gain = (if (step in curve.indices) curve[step] else 1f) / high
            r *= gain
            g *= gain
            b *= gain
        }
        return OPAQUE or (toSrgb(r) shl 16) or (toSrgb(g) shl 8) or toSrgb(b)
    }

    companion object {
        /** Light of white in HDR pictures (BT.2408) and of the number 1 in scRGB pictures, in candela per square meter. The PQ curve ends at [MOST_NITS]. */
        private const val WHITE_NITS = 203.0
        private const val SC_RGB_NITS = 80.0
        private const val MOST_NITS = 10000.0

        /** A bit more than white is only noise of the compression. */
        private const val ALMOST_WHITE = 1.05
        private const val OPAQUE = 0xFF shl 24

        // The tables have 512 steps for each power of two, the highest bits of a floating point number are the index.
        private const val MANTISSA_BITS = 23
        private const val STEP_BITS = 14
        private const val DARKEST_POWER = 13
        private const val DARKEST_STEP = (127 - DARKEST_POWER) shl (MANTISSA_BITS - STEP_BITS)

        // The curve of SMPTE ST 2084 between light and the numbers from 0 to 1.
        private const val M1 = 2610 / 16384.0
        private const val M2 = 2523 / 4096.0 * 128
        private const val C1 = 3424 / 4096.0
        private const val C2 = 2413 / 4096.0 * 32
        private const val C3 = 2392 / 4096.0 * 32

        private val srgb = IntArray(DARKEST_POWER shl (MANTISSA_BITS - STEP_BITS)) {
            val light = middleOf(DARKEST_STEP + it)
            ((if (light <= 0.0031308) light * 12.92 else 1.055 * light.pow(1 / 2.4) - 0.055) * 255 + 0.5).toInt()
        }

        /** For pictures with the PQ curve. The peak is the brightest light, 1 is white. */
        fun forPq(peak: Double) = JpegXrTone(peak, 1.0)

        /**
         * For scRGB pictures. An ordinary picture ends at 1, there this is white. HDR pictures are made for a white of 203 candela, a number of about 2.5.
         * Between both the brightest light becomes white.
         */
        fun forScRgb(peak: Double): JpegXrTone {
            val white = if (peak <= ALMOST_WHITE) 1.0 else minOf(peak, WHITE_NITS / SC_RGB_NITS)
            return JpegXrTone(peak / white, 1 / white)
        }

        /** The light for each number of a picture with the PQ curve and 10 bits, 1 is white. */
        fun pqTable() = FloatArray(1024) { (fromPq(it / 1023.0) / WHITE_NITS).toFloat() }

        /** The strongest color of a pixel. When sRGB does not have the color, it is the one after the change in [toPixel]. */
        fun strongestOf(r: Float, g: Float, b: Float): Float {
            val low = minOf(r, g, b)
            val high = maxOf(r, g, b)
            if (low >= 0) return high
            val gray = grayOf(r, g, b)
            return if (gray <= 0) 0f else gray + (high - gray) * (gray / (gray - low))
        }

        private fun grayOf(r: Float, g: Float, b: Float): Float = 0.2126f * r + 0.7152f * g + 0.0722f * b

        private fun toSrgb(light: Float): Int {
            val step = stepOf(light) - DARKEST_STEP
            return if (step < 0) 0 else if (step >= srgb.size) 255 else srgb[step]
        }

        private fun stepOf(light: Float): Int = light.toRawBits() shr STEP_BITS

        private fun middleOf(step: Int): Double = Float.fromBits((step shl STEP_BITS) or (1 shl (STEP_BITS - 1))).toDouble()

        private fun toPq(nits: Double): Double {
            val power = (nits / MOST_NITS).pow(M1)
            return ((C1 + C2 * power) / (1 + C3 * power)).pow(M2)
        }

        private fun fromPq(number: Double): Double {
            val power = number.pow(1 / M2)
            return MOST_NITS * (maxOf(power - C1, 0.0) / (C2 - C3 * power)).pow(1 / M1)
        }
    }
}

/** Counts how bright the pixels of a picture are and finds the brightest light that matters. A few very bright pixels do not count, they would make everything else darker. */
internal class JpegXrPeak {
    private val counts = IntArray(LAST_STEP - FIRST_STEP)
    private var all = 0

    /** Adds the strongest color of a pixel. */
    fun add(light: Float) {
        counts[((light.toRawBits() shr STEP_BITS) - FIRST_STEP).coerceIn(0, counts.size - 1)]++
        all++
    }

    fun find(): Double {
        var left = (all * IGNORED_PART).toInt()
        var step = counts.size - 1
        while (step > 0 && counts[step] <= left) left -= counts[step--]
        return Float.fromBits((FIRST_STEP + step) shl STEP_BITS).toDouble()
    }

    private companion object {
        // 64 steps for each power of two.
        const val STEP_BITS = 17
        const val FIRST_STEP = (127 - 10) shl (23 - STEP_BITS)
        const val LAST_STEP = (127 + 17) shl (23 - STEP_BITS)
        const val IGNORED_PART = 0.0005
    }
}
