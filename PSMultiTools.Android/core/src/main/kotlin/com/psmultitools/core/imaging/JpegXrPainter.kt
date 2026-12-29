package com.psmultitools.core.imaging

import com.psmultitools.core.io.Operation
import java.util.stream.IntStream
import kotlin.math.sqrt

/**
 * Turns the numbers of a JPEG XR picture into upright pixels with 8 bits for each color. The lines come from several threads.
 * HDR pictures need two steps: the brightest light has to be known before the final colors can be calculated.
 * @param lineWidth Pixels in a line of the file, before the picture is turned.
 * @param lineCount Lines in the file, after the reduction.
 */
internal class JpegXrPainter(
    private val header: JpegXrHeader, private val lineWidth: Int, private val lineCount: Int, orientation: Int, isPq: Boolean, private val isPremultiplied: Boolean,
) : JpegXrLineHandler {
    private enum class Kind {
        /** The numbers are sRGB colors. */
        Numbers,

        /** Inks: cyan, magenta, yellow and black. */
        Inks,

        /** The numbers follow the PQ curve, the colors are those of BT.2020. */
        Pq,

        /** The numbers are light (scRGB). */
        Light,
    }

    private val depth = header.depth
    private val channels = header.planes.channels
    private val kind = when {
        header.colors == JpegXrColors.Cmyk && channels == 4 -> Kind.Inks
        header.colors == JpegXrColors.Rgbe || depth == JpegXrDepth.Half || depth == JpegXrDepth.Float || depth == JpegXrDepth.Signed16 || depth == JpegXrDepth.Signed32 -> Kind.Light
        isPq && (depth == JpegXrDepth.Bit10 || depth == JpegXrDepth.Bit16) -> Kind.Pq
        else -> Kind.Numbers
    }

    private val width: Int
    private val height: Int

    // The place of the first pixel, the distance to the next one in a line and the distance to the next line.
    private val start: Int
    private val step: Int
    private val lineStep: Int

    private val pixels = IntArray(lineWidth * lineCount)

    /** One for each pixel of the upright picture. */
    private var alpha = if (header.alpha != null) ByteArray(pixels.size) else null

    /** Three half floating point numbers for each pixel. */
    private val light = if (kind == Kind.Light) ShortArray(pixels.size * 3) else null

    init {
        val isTurned = orientation > 3
        val mirrorsX = orientation == 2 || orientation == 3 || orientation == 5 || orientation == 7
        val mirrorsY = orientation == 1 || orientation == 3 || orientation == 4 || orientation == 5
        width = if (isTurned) lineCount else lineWidth
        height = if (isTurned) lineWidth else lineCount
        val across = if (isTurned) width else 1
        val down = if (isTurned) 1 else width
        step = if (mirrorsX) -across else across
        lineStep = if (mirrorsY) -down else down
        start = (if (mirrorsX) across * (lineWidth - 1) else 0) + (if (mirrorsY) down * (lineCount - 1) else 0)
    }

    /** Reads the transparency from its own picture. This has to be done before the colors. */
    fun readAlpha(decoder: JpegXrDecoder, depth: JpegXrDepth, operation: Operation?) {
        val target = ByteArray(pixels.size)
        decoder.decode({ y, lines, from -> paintAlpha(target, y, lines[0], from, depth) }, operation)
        alpha = target
    }

    /** Takes a line of the picture. */
    override fun take(y: Int, lines: Array<IntArray>, from: Int) {
        val alpha = alpha
        if (header.alpha != null) paintAlpha(alpha!!, y, lines[channels], from, depth)
        // Pictures with other numbers of channels are gray, only the first one counts.
        val r = lines[0]
        val g = if (channels > 2) lines[1] else r
        val b = if (channels > 2) lines[2] else r
        when (kind) {
            Kind.Inks -> paintInks(y, lines, from)
            Kind.Light -> paintLight(light!!, y, r, g, b, from)
            else -> paintNumbers(y, r, g, b, from)
        }
    }

    /** Calculates the final colors of HDR pictures and adds the transparency. */
    fun finish(): Picture {
        if (kind == Kind.Pq) finishPq() else if (light != null) finishLight(light)
        alpha?.let { for (i in it.indices) pixels[i] = (pixels[i] and COLOR_MASK) or (it[i].toInt() shl 24) }
        return Picture(width, height, pixels)
    }

    private fun paintAlpha(target: ByteArray, y: Int, line: IntArray, from: Int, depth: JpegXrDepth) {
        toBytes(line, from, depth, JpegXrNumbers.highestOf(depth))
        var to = start + y * lineStep
        for (x in from until from + lineWidth) {
            target[to] = line[x].toByte()
            to += step
        }
    }

    private fun paintNumbers(y: Int, r: IntArray, g: IntArray, b: IntArray, from: Int) {
        val highest = JpegXrNumbers.highestOf(depth)
        val outer = if (depth == JpegXrDepth.Bit565 && r !== g) 31 else highest
        val alpha = alpha
        if (isPremultiplied && alpha != null) {
            divide(alpha, y, r, from, highest)
            if (r !== g) {
                divide(alpha, y, g, from, highest)
                divide(alpha, y, b, from, highest)
            }
        }

        val end = from + lineWidth
        var to = start + y * lineStep
        if (kind == Kind.Pq) {
            // Only 10 bits are real, the console fills up the rest. The order is the one that finishPq expects.
            if (depth == JpegXrDepth.Bit16) for (x in from until end) {
                pixels[to] = toTenBits(r[x]) or (toTenBits(g[x]) shl 10) or (toTenBits(b[x]) shl 20)
                to += step
            } else for (x in from until end) {
                pixels[to] = r[x] or (g[x] shl 10) or (b[x] shl 20)
                to += step
            }
            return
        }

        toBytes(r, from, depth, outer)
        if (r !== g) {
            toBytes(g, from, depth, highest)
            toBytes(b, from, depth, outer)
        }
        for (x in from until end) {
            pixels[to] = COLOR_MASK.inv() or (r[x] shl 16) or (g[x] shl 8) or b[x]
            to += step
        }
    }

    private fun toTenBits(number: Int): Int = (number * TEN_BITS + 32768) shr 16

    private fun paintInks(y: Int, lines: Array<IntArray>, from: Int) {
        for (i in 0 until 4) toBytes(lines[i], from, depth, JpegXrNumbers.highestOf(depth))
        var to = start + y * lineStep
        for (x in from until from + lineWidth) {
            val paper = 255 - lines[3][x]
            val r = ((255 - lines[0][x]) * paper + 127) / 255
            val g = ((255 - lines[1][x]) * paper + 127) / 255
            val b = ((255 - lines[2][x]) * paper + 127) / 255
            pixels[to] = COLOR_MASK.inv() or (r shl 16) or (g shl 8) or b
            to += step
        }
    }

    private fun paintLight(light: ShortArray, y: Int, r: IntArray, g: IntArray, b: IntArray, from: Int) {
        val alpha = if (isPremultiplied) alpha else null
        var to = start + y * lineStep
        for (x in from until from + lineWidth) {
            val factor = if (alpha == null) 1f else 255f / maxOf(1, alpha[to].toInt() and 255)
            light[to * 3] = toHalf(lightOf(r[x]) * factor)
            light[to * 3 + 1] = toHalf(lightOf(g[x]) * factor)
            light[to * 3 + 2] = toHalf(lightOf(b[x]) * factor)
            to += step
        }
    }

    /** Colors that were multiplied with the transparency get their own value back. */
    private fun divide(alpha: ByteArray, y: Int, line: IntArray, from: Int, highest: Int) {
        var to = start + y * lineStep
        for (x in from until from + lineWidth) {
            val part = alpha[to].toInt() and 255
            line[x] = if (part == 0) 0 else minOf(highest.toLong(), (line[x].toLong() * 255 + part / 2) / part).toInt()
            to += step
        }
    }

    /** Changes the numbers of a line to 0 to 255. */
    private fun toBytes(line: IntArray, from: Int, depth: JpegXrDepth, highest: Int) {
        val end = from + lineWidth
        when (depth) {
            JpegXrDepth.Bit8 -> return
            JpegXrDepth.Bit16 -> for (x in from until end) line[x] = (line[x] * 255 + 32895) shr 16
            JpegXrDepth.Bit32 -> for (x in from until end) line[x] = line[x] ushr 24
            JpegXrDepth.Bit1, JpegXrDepth.Bit5, JpegXrDepth.Bit565, JpegXrDepth.Bit10 -> for (x in from until end) line[x] = (line[x] * 255 + highest / 2) / highest
            else -> for (x in from until end) line[x] = (lightOf(line[x], depth).coerceIn(0f, 1f) * 255 + 0.5f).toInt()
        }
    }

    private fun lightOf(number: Int): Float = if (header.colors == JpegXrColors.Rgbe) sharedLightOf(number) else lightOf(number, depth)

    /** The light for a number of a picture with floating point or fixed point numbers. */
    private fun lightOf(number: Int, depth: JpegXrDepth): Float = when (depth) {
        JpegXrDepth.Half -> fromHalf(number)
        JpegXrDepth.Float -> Float.fromBits(number)
        JpegXrDepth.Signed16 -> number * (1 / 8192f)
        else -> number * (1 / 16777216f)
    }

    /** The format RGBE: a mantissa of 8 bits, the numbers have the highest one only for the smallest exponent. */
    private fun sharedLightOf(number: Int): Float {
        val exponent = minOf(number shr 7, 255)
        return if (number <= 0) 0f else if (exponent > 1) Math.scalb(((number and 0x7F) or 0x80).toFloat(), exponent - 136) else Math.scalb(number.toFloat(), 1 - 136)
    }

    private fun fromHalf(number: Int): Float {
        val size = number and 0x7FFF
        val light = if (size < 0x400) size * (1 / 16777216f) else if (size >= 0x7C00) 65504f else Float.fromBits((size shl 13) + 0x38000000)
        return if (number and 0x8000 != 0) -light else light
    }

    private fun toHalf(light: Float): Short {
        val bits = light.toRawBits()
        val size = bits and Int.MAX_VALUE
        if (size > 0x7F800000) return 0
        val half = if (size < SMALLEST_NORMAL) (Float.fromBits(size) * 16777216f + 0.5f).toInt() else minOf(LARGEST_HALF, (size - 0x38000000 + 0x1000) shr 13)
        return (half or ((bits shr 16) and 0x8000)).toShort()
    }

    /** Finds the brightest light with about half a million pixels. Nearly transparent ones do not count, their colors are not exact. */
    private inline fun findPeak(strongestOf: (Int) -> Float): Double {
        val alpha = alpha
        val peak = JpegXrPeak()
        val distance = maxOf(1, sqrt(width.toDouble() * height / ENOUGH_PIXELS).toInt())
        for (y in 0 until height step distance) for (i in y * width until (y + 1) * width step distance) {
            if (alpha == null || alpha[i].toInt() and 255 >= NEARLY_TRANSPARENT) peak.add(strongestOf(i))
        }
        return peak.find()
    }

    private fun finishPq() {
        val table = JpegXrTone.pqTable()
        val tone = JpegXrTone.forPq(findPeak {
            val r = table[pixels[it] and TEN_BITS]
            val g = table[(pixels[it] shr 10) and TEN_BITS]
            val b = table[pixels[it] ushr 20]
            JpegXrTone.strongestOf(redOf(r, g, b), greenOf(r, g, b), blueOf(r, g, b))
        })
        IntStream.range(0, height).parallel().forEach { y ->
            for (i in y * width until (y + 1) * width) {
                val number = pixels[i]
                val r = table[number and TEN_BITS]
                val g = table[(number shr 10) and TEN_BITS]
                val b = table[number ushr 20]
                pixels[i] = tone.toPixel(redOf(r, g, b), greenOf(r, g, b), blueOf(r, g, b))
            }
        }
    }

    private fun finishLight(light: ShortArray) {
        val tone = JpegXrTone.forScRgb(findPeak { JpegXrTone.strongestOf(fromHalf(light[it * 3].toInt()), fromHalf(light[it * 3 + 1].toInt()), fromHalf(light[it * 3 + 2].toInt())) })
        IntStream.range(0, height).parallel().forEach { y ->
            for (i in y * width until (y + 1) * width) {
                pixels[i] = tone.toPixel(fromHalf(light[i * 3].toInt()) * tone.scale, fromHalf(light[i * 3 + 1].toInt()) * tone.scale, fromHalf(light[i * 3 + 2].toInt()) * tone.scale)
            }
        }
    }

    // From the colors of BT.2020 to those of BT.709.
    private fun redOf(r: Float, g: Float, b: Float): Float = 1.660491f * r - 0.587641f * g - 0.07285f * b

    private fun greenOf(r: Float, g: Float, b: Float): Float = -0.12455f * r + 1.1329f * g - 0.008349f * b

    private fun blueOf(r: Float, g: Float, b: Float): Float = -0.018151f * r - 0.100579f * g + 1.11873f * b

    private companion object {
        const val TEN_BITS = 1023
        const val COLOR_MASK = 0xFFFFFF
        const val SMALLEST_NORMAL = 0x38800000
        const val LARGEST_HALF = 0x7BFF
        const val ENOUGH_PIXELS = 500_000
        const val NEARLY_TRANSPARENT = 32
    }
}
