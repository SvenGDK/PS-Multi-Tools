// Ported from LibProsperoPkg - A library for building and inspecting PS5 packages.
// Copyright (C) 2026 SvenGDK
// License: GNU General Public License, version 3
package com.psmultitools.core.builder

import com.psmultitools.core.io.putI64le
import kotlin.math.abs

/**
 * Encodes blocks of 4 x 4 pixels in the texture format BC7. A block has 16 bytes. It stores two end colors, or more of them for groups of pixels, and for each
 * pixel an index of a color between them. There are eight block types: some have many colors on one line, others two or three groups with a line each, or an own
 * index for one of the channels. The encoder tries the ones that fit and takes the best result.
 *
 * Sums of colors are whole numbers. Several of them are in one number of 64 bits, so that one step works on all channels. An instance is not for several threads
 * at once.
 */
internal class Bc7Encoder {
    /** The lowest bit of the end colors. */
    private enum class LowBit {
        /** It is a normal part of the color. */
        None,

        /** Both end colors of a group have the same one for all channels. */
        PerGroup,

        /** Each end color has one for all channels. */
        PerColor,
    }

    /**
     * A block type.
     * @property groups Number of pixel groups.
     * @property groupingBits Bits for the number of the grouping.
     * @property colorBits Bits for each color channel, without the common low bit.
     * @property alphaBits Bits for alpha, or for the channel that has its own index.
     * @property indexBits Bits for the index of a pixel.
     */
    private class BlockType(val number: Int, val groups: Int, val groupingBits: Int, val colorBits: Int, val alphaBits: Int, val indexBits: Int, val lowBit: LowBit)

    /** The 16 pixels of a block. Without alpha it counts as zero. */
    private class Pixels {
        /** Red, green and blue with [LANE] bits each, red in the lowest ones. */
        val colors = LongArray(PIXELS)
        val alphas = IntArray(PIXELS)

        /** Sum of the squares of all channels. */
        val squares = IntArray(PIXELS)

        fun set(pixel: Int, red: Int, green: Int, blue: Int, alpha: Int) {
            colors[pixel] = red.toLong() or (green.toLong() shl LANE) or (blue.toLong() shl 2 * LANE)
            alphas[pixel] = alpha
            squares[pixel] = red * red + green * green + blue * blue + alpha * alpha
        }
    }

    private val pixels = Pixels()

    // The same pixels after one color changed places with alpha, and the channel that has its own index.
    private val otherColors = Pixels()
    private val ownValues = IntArray(PIXELS)

    // Two end colors for each group with four channels, and an index for each pixel. The last two end colors and the second half of the indices belong to the
    // channel with its own index.
    private val ends = IntArray(8 * 4)
    private val indices = ByteArray(2 * PIXELS)
    private val bestEnds = IntArray(8 * 4)
    private val bestIndices = ByteArray(2 * PIXELS)
    private val newIndices = ByteArray(PIXELS)

    // What the best result uses.
    private var type = TYPES[6]
    private var grouping = 0
    private var rotation = 0
    private var isSwapped = false
    private var error = 0

    // Memory for the single steps.
    private val palette = LongArray(PIXELS)
    private val paletteAlphas = IntArray(PIXELS)
    private val paletteSquares = IntArray(PIXELS)
    private val distances = FloatArray(4 * PIXELS)
    private val rowSums = LongArray(4 * 16 * SUMS)
    private val groupSums = LongArray(3 * SUMS)
    private val losses = FloatArray(GROUPINGS)
    private val order = ByteArray(GROUPINGS)

    // The line that [findLine] and [improve] return: red, green, blue and alpha of both ends.
    private var firstRed = 0f
    private var firstGreen = 0f
    private var firstBlue = 0f
    private var firstAlpha = 0f
    private var secondRed = 0f
    private var secondGreen = 0f
    private var secondBlue = 0f
    private var secondAlpha = 0f

    // The finished block.
    private var low = 0L
    private var high = 0L
    private var position = 0

    /** Encodes a block of 16 pixels with alpha, red, green and blue from the highest to the lowest byte. */
    fun encode(block: IntArray, target: ByteArray, offset: Int) {
        var isOpaque = true
        var isOneColor = true
        for (i in 0 until PIXELS) {
            val color = block[i]
            pixels.set(i, color shr 16 and 255, color shr 8 and 255, color and 255, color ushr 24)
            if (color ushr 24 != 255) isOpaque = false
            if (color != block[0]) isOneColor = false
        }
        error = Int.MAX_VALUE
        if (isOneColor) useOneColor(block[0]) else findBest(isOpaque)
        write()
        target.putI64le(offset, low)
        target.putI64le(offset + 8, high)
    }

    /** All pixels get the index 1 of type 5, whose colors can have every value. */
    private fun useOneColor(color: Int) {
        type = TYPES[5]
        grouping = 0
        rotation = 0
        isSwapped = false
        for (end in 0 until 2) {
            bestEnds[end * 4] = ENDS_OF_VALUE[2 * (color shr 16 and 255) + end].toInt()
            bestEnds[end * 4 + 1] = ENDS_OF_VALUE[2 * (color shr 8 and 255) + end].toInt()
            bestEnds[end * 4 + 2] = ENDS_OF_VALUE[2 * (color and 255) + end].toInt()
            bestEnds[end * 4 + 3] = 0
            bestEnds[OWN_ENDS + end * 4] = color ushr 24
        }
        bestIndices.fill(1, 0, PIXELS)
        bestIndices.fill(0, PIXELS, 2 * PIXELS)
    }

    /** Tries the block types until the result is good enough. */
    private fun findBest(isOpaque: Boolean) {
        tryGrouping(TYPES[6], 0)
        var turn = 0
        while (turn < 4 && error > GOOD_ERROR) {
            rotate(turn)
            tryOwnIndex(TYPES[5], turn, false)
            tryOwnIndex(TYPES[4], turn, false)
            tryOwnIndex(TYPES[4], turn, true)
            turn++
        }

        if (error > GOOD_ERROR) {
            rankGroupings(2)
            // The types with many bits for the colors have no alpha.
            tryGroupings(if (isOpaque) TYPES[1] else TYPES[7])
            if (isOpaque) tryGroupings(TYPES[3])
        }
        if (error > GOOD_ERROR && isOpaque) {
            rankGroupings(3)
            tryGroupings(TYPES[2])
            tryGroupings(TYPES[0])
        }
    }

    // ---- Block types with groups ----

    /** Tries the best groupings of [rankGroupings]. */
    private fun tryGroupings(type: BlockType) {
        var tried = 0
        var i = 0
        while (i < GROUPINGS && tried < GROUPINGS_TO_TRY && error > GOOD_ERROR) {
            val grouping = order[i++].toInt()
            if (grouping >= 1 shl type.groupingBits) continue
            tryGrouping(type, grouping)
            tried++
        }
    }

    private fun tryGrouping(type: BlockType, grouping: Int) {
        val members = MEMBERS[type.groups - 1][grouping]
        var sum = 0
        var group = 0
        while (group < type.groups && sum < error) {
            sum += fitLine(pixels, members[group], type.colorBits, type.lowBit, type.indexBits, type.alphaBits > 0, group * 8)
            group++
        }
        keep(type, grouping, 0, false, sum)
    }

    private fun keep(type: BlockType, grouping: Int, rotation: Int, isSwapped: Boolean, error: Int) {
        if (error >= this.error) return
        this.type = type
        this.grouping = grouping
        this.rotation = rotation
        this.isSwapped = isSwapped
        this.error = error
        ends.copyInto(bestEnds)
        indices.copyInto(bestIndices)
    }

    /**
     * Sorts the groupings by the distance of the pixels from the best line of their group. That is much faster than trying all of them.
     *
     * The products of the channels are added up for each group. All sums are small enough for three of them in one number. The sums of every selection of pixels in
     * a row are made first, so a group only needs one of them from each row.
     */
    private fun rankGroupings(groups: Int) {
        for (row in 0 until 4) {
            val at = row * 16 * SUMS
            for (column in 0 until 4) {
                val color = pixels.colors[row * 4 + column]
                val red = color and MASK
                val green = color shr LANE and MASK
                val blue = color shr 2 * LANE
                val alpha = pixels.alphas[row * 4 + column].toLong()
                val single = at + (1 shl column) * SUMS
                rowSums[single] = red * red or (red * green shl FIELD) or (red * blue shl 2 * FIELD)
                rowSums[single + 1] = red * alpha or (green * green shl FIELD) or (green * blue shl 2 * FIELD)
                rowSums[single + 2] = green * alpha or (blue * blue shl FIELD) or (blue * alpha shl 2 * FIELD)
                rowSums[single + 3] = alpha * alpha or (red shl FIELD) or (green shl 2 * FIELD)
                rowSums[single + 4] = blue or (alpha shl FIELD) or (1L shl 2 * FIELD)
                // All selections with this pixel and the ones in front of it.
                for (selection in 1 until (1 shl column)) {
                    for (k in 0 until SUMS) rowSums[single + selection * SUMS + k] = rowSums[single + k] + rowSums[at + selection * SUMS + k]
                }
            }
        }

        for (number in 0 until GROUPINGS) {
            // The first group has what the others leave of all pixels.
            addSums(0xFFFF, 0)
            if (groups == 2) {
                addSums(TWO_GROUPS[number], 1)
            } else {
                addSums(SECOND_GROUPS[number], 1)
                addSums(THIRD_GROUPS[number], 2)
            }
            for (group in 1 until groups) {
                for (k in 0 until SUMS) groupSums[k] -= groupSums[group * SUMS + k]
            }
            var loss = 0f
            for (group in 0 until groups) loss += lossOf(group * SUMS)
            losses[number] = loss
            order[number] = number.toByte()
        }
        PairSort.sort(losses, order)
    }

    private fun addSums(members: Int, group: Int) {
        val first = (members and 15) * SUMS
        val second = (16 + (members shr 4 and 15)) * SUMS
        val third = (32 + (members shr 8 and 15)) * SUMS
        val fourth = (48 + (members shr 12 and 15)) * SUMS
        // The selection without pixels has the sum 0.
        for (k in 0 until SUMS) groupSums[group * SUMS + k] = rowSums[first + k] + rowSums[second + k] + rowSums[third + k] + rowSums[fourth + k]
    }

    /** The squared distance of the pixels of a group from their best line. */
    private fun lossOf(at: Int): Float {
        val a = groupSums[at]
        val b = groupSums[at + 1]
        val c = groupSums[at + 2]
        val d = groupSums[at + 3]
        val e = groupSums[at + 4]
        val red = fieldOf(d, 1)
        val green = fieldOf(d, 2)
        val blue = fieldOf(e, 0)
        val alpha = fieldOf(e, 1)
        val count = fieldOf(e, 2)
        val redMean = red / count
        val greenMean = green / count
        val blueMean = blue / count
        val alphaMean = alpha / count

        // Row k of the matrix has the products with the channel k. Both halves of it differ a little, because the numbers are rounded.
        val rg = fieldOf(a, 1)
        val rb = fieldOf(a, 2)
        val ra = fieldOf(b, 0)
        val gb = fieldOf(b, 2)
        val ga = fieldOf(c, 0)
        val ba = fieldOf(c, 2)
        val m00 = fieldOf(a, 0) - red * redMean
        val m01 = rg - green * redMean
        val m02 = rb - blue * redMean
        val m03 = ra - alpha * redMean
        val m10 = rg - red * greenMean
        val m11 = fieldOf(b, 1) - green * greenMean
        val m12 = gb - blue * greenMean
        val m13 = ga - alpha * greenMean
        val m20 = rb - red * blueMean
        val m21 = gb - green * blueMean
        val m22 = fieldOf(c, 1) - blue * blueMean
        val m23 = ba - alpha * blueMean
        val m30 = ra - red * alphaMean
        val m31 = ga - green * alphaMean
        val m32 = ba - blue * alphaMean
        val m33 = fieldOf(d, 0) - alpha * alphaMean

        // The main direction of the colors. It starts with the row of the largest channel.
        val all = m00 + m11 + m22 + m33
        var x = m00
        var y = m01
        var z = m02
        var w = m03
        var largest = m00
        if (m11 > largest) {
            largest = m11
            x = m10
            y = m11
            z = m12
            w = m13
        }
        if (m22 > largest) {
            largest = m22
            x = m20
            y = m21
            z = m22
            w = m23
        }
        if (m33 > largest) {
            x = m30
            y = m31
            z = m32
            w = m33
        }
        for (round in 0 until 3) {
            val most = maxOf(maxOf(abs(x), abs(y)), maxOf(abs(z), abs(w)))
            if (most < SMALLEST_AXIS) return all
            val vx = x / most
            val vy = y / most
            val vz = z / most
            val vw = w / most
            x = (m00 * vx + m01 * vy) + (m02 * vz + m03 * vw)
            y = (m10 * vx + m11 * vy) + (m12 * vz + m13 * vw)
            z = (m20 * vx + m21 * vy) + (m22 * vz + m23 * vw)
            w = (m30 * vx + m31 * vy) + (m32 * vz + m33 * vw)
        }
        val length = (x * x + y * y) + (z * z + w * w)
        if (!(length > 0)) return all
        val px = (m00 * x + m01 * y) + (m02 * z + m03 * w)
        val py = (m10 * x + m11 * y) + (m12 * z + m13 * w)
        val pz = (m20 * x + m21 * y) + (m22 * z + m23 * w)
        val pw = (m30 * x + m31 * y) + (m32 * z + m33 * w)
        return maxOf(0f, all - ((px * x + py * y) + (pz * z + pw * w)) / length)
    }

    private fun fieldOf(sums: Long, number: Int): Float = (sums shr number * FIELD and FIELD_MASK).toInt().toFloat()

    // ---- Block types where one channel has its own index ----

    /** Exchanges alpha with red, green or blue, or with nothing. */
    private fun rotate(rotation: Int) {
        for (i in 0 until PIXELS) {
            val color = pixels.colors[i]
            val alpha = pixels.alphas[i]
            val red = (color and MASK).toInt()
            val green = (color shr LANE and MASK).toInt()
            val blue = (color shr 2 * LANE).toInt()
            otherColors.set(i, if (rotation == 1) alpha else red, if (rotation == 2) alpha else green, if (rotation == 3) alpha else blue, 0)
            ownValues[i] = when (rotation) {
                0 -> alpha
                1 -> red
                2 -> green
                else -> blue
            }
        }
    }

    private fun tryOwnIndex(type: BlockType, rotation: Int, isSwapped: Boolean) {
        val other = if (type.number == 4) 3 else 2
        var sum = fitLine(otherColors, ALL_PIXELS, type.colorBits, LowBit.None, if (isSwapped) other else type.indexBits, false, 0)
        if (sum < error) sum += fitValues(type.alphaBits, if (isSwapped) type.indexBits else other)
        keep(type, 0, rotation, isSwapped, sum)
    }

    // ---- The colors on a line ----

    /**
     * Finds two end colors and the best index of each pixel.
     * @param members The pixels of the group.
     * @param colorBits Bits of a channel without the common low bit.
     * @param hasAlpha False when alpha does not count.
     * @param endsAt Place of the end colors in [ends].
     * @return The squared error.
     */
    private fun fitLine(pixels: Pixels, members: ByteArray, colorBits: Int, lowBit: LowBit, indexBits: Int, hasAlpha: Boolean, endsAt: Int): Int {
        var best = Int.MAX_VALUE
        val weights = WEIGHTS[indexBits - 2]
        val bits = if (lowBit == LowBit.None) colorBits else colorBits + 1
        findLine(pixels, members, hasAlpha)
        var round = 0
        while (round < ROUNDS && best > 0) {
            val from: Long
            val to: Long
            if (lowBit == LowBit.None) {
                from = roundFirst(bits, 1, 0)
                to = roundSecond(bits, 1, 0)
            } else {
                val even = roundFirst(bits, 2, 0)
                val odd = roundFirst(bits, 2, 1)
                val otherEven = roundSecond(bits, 2, 0)
                val otherOdd = roundSecond(bits, 2, 1)
                val evenLoss = lossOfFirst(even, bits, hasAlpha)
                val oddLoss = lossOfFirst(odd, bits, hasAlpha)
                val otherEvenLoss = lossOfSecond(otherEven, bits, hasAlpha)
                val otherOddLoss = lossOfSecond(otherOdd, bits, hasAlpha)
                if (lowBit == LowBit.PerGroup) {
                    val isOdd = oddLoss + otherOddLoss < evenLoss + otherEvenLoss
                    from = if (isOdd) odd else even
                    to = if (isOdd) otherOdd else otherEven
                } else {
                    from = if (oddLoss < evenLoss) odd else even
                    to = if (otherOddLoss < otherEvenLoss) otherOdd else otherEven
                }
            }
            val sum = findIndices(pixels, members, hasAlpha, expand(from, bits), expand(to, bits), weights, best)
            if (sum >= best) break
            best = sum
            for (channel in 0 until 4) {
                ends[endsAt + channel] = (from shr channel * 16).toInt() and 0xFFFF
                ends[endsAt + 4 + channel] = (to shr channel * 16).toInt() and 0xFFFF
            }
            for (member in members) indices[member.toInt()] = newIndices[member.toInt()]
            if (!improve(pixels, members, hasAlpha, weights)) break
            round++
        }
        return best
    }

    /** The line through the pixels with the smallest distance, from the first to the last pixel on it. */
    private fun findLine(pixels: Pixels, members: ByteArray, hasAlpha: Boolean) {
        val colors = pixels.colors
        val alphas = pixels.alphas
        var sum = 0L
        var alphaSum = 0
        for (member in members) {
            sum += colors[member.toInt()]
            alphaSum += alphas[member.toInt()]
        }
        val count = members.size.toFloat()
        val red = (sum and MASK).toInt() / count
        val green = (sum shr LANE and MASK).toInt() / count
        val blue = (sum shr 2 * LANE).toInt() / count
        val alpha = if (hasAlpha) alphaSum / count else 0f

        var rr = 0f
        var rg = 0f
        var rb = 0f
        var ra = 0f
        var gg = 0f
        var gb = 0f
        var ga = 0f
        var bb = 0f
        var ba = 0f
        var aa = 0f
        val distances = distances
        var at = 0
        for (member in members) {
            val color = colors[member.toInt()]
            val r = (color and MASK).toInt() - red
            val g = (color shr LANE and MASK).toInt() - green
            val b = (color shr 2 * LANE).toInt() - blue
            distances[at] = r
            distances[at + 1] = g
            distances[at + 2] = b
            rr += r * r
            rg += r * g
            rb += r * b
            gg += g * g
            gb += g * b
            bb += b * b
            if (hasAlpha) {
                val a = alphas[member.toInt()] - alpha
                distances[at + 3] = a
                ra += r * a
                ga += g * a
                ba += b * a
                aa += a * a
            }
            at += 4
        }

        // The main direction of the colors. It starts with the row of the largest channel.
        var x = rr
        var y = rg
        var z = rb
        var w = ra
        var largest = rr
        if (gg > largest) {
            largest = gg
            x = rg
            y = gg
            z = gb
            w = ga
        }
        if (bb > largest) {
            largest = bb
            x = rb
            y = gb
            z = bb
            w = ba
        }
        if (aa > largest) {
            x = ra
            y = ga
            z = ba
            w = aa
        }
        for (round in 0 until 4) {
            val most = maxOf(maxOf(abs(x), abs(y)), maxOf(abs(z), abs(w)))
            if (most < SMALLEST_AXIS) {
                x = 0f
                y = 0f
                z = 0f
                w = 0f
                break
            }
            val vx = x / most
            val vy = y / most
            val vz = z / most
            val vw = w / most
            x = (rr * vx + rg * vy) + (rb * vz + ra * vw)
            y = (rg * vx + gg * vy) + (gb * vz + ga * vw)
            z = (rb * vx + gb * vy) + (bb * vz + ba * vw)
            w = (ra * vx + ga * vy) + (ba * vz + aa * vw)
        }

        val length = (x * x + y * y) + (z * z + w * w)
        var first = 0f
        var last = 0f
        if (length != 0f) {
            at = 0
            for (i in members.indices) {
                var place = distances[at] * x + distances[at + 1] * y
                place += if (hasAlpha) distances[at + 2] * z + distances[at + 3] * w else distances[at + 2] * z
                place /= length
                if (place < first) first = place
                if (place > last) last = place
                at += 4
            }
            setFirst(red + x * first, green + y * first, blue + z * first, alpha + w * first)
            setSecond(red + x * last, green + y * last, blue + z * last, alpha + w * last)
        } else {
            // Everything has the same color.
            setFirst(red, green, blue, alpha)
            setSecond(red, green, blue, alpha)
        }
    }

    private fun setFirst(red: Float, green: Float, blue: Float, alpha: Float) {
        firstRed = limit(red)
        firstGreen = limit(green)
        firstBlue = limit(blue)
        firstAlpha = limit(alpha)
    }

    private fun setSecond(red: Float, green: Float, blue: Float, alpha: Float) {
        secondRed = limit(red)
        secondGreen = limit(green)
        secondBlue = limit(blue)
        secondAlpha = limit(alpha)
    }

    private fun limit(value: Float) = if (value < 0f) 0f else if (value > 255f) 255f else value

    // End colors have 16 bits for each channel in one number, red in the lowest ones.

    private fun roundFirst(bits: Int, step: Int, rest: Int) = pack(
        round(firstRed, bits, step, rest), round(firstGreen, bits, step, rest), round(firstBlue, bits, step, rest), round(firstAlpha, bits, step, rest),
    )

    private fun roundSecond(bits: Int, step: Int, rest: Int) = pack(
        round(secondRed, bits, step, rest), round(secondGreen, bits, step, rest), round(secondBlue, bits, step, rest), round(secondAlpha, bits, step, rest),
    )

    private fun pack(red: Int, green: Int, blue: Int, alpha: Int) = red.toLong() or (green.toLong() shl 16) or (blue.toLong() shl 32) or (alpha.toLong() shl 48)

    /** The nearest number that is [rest] more than a multiple of [step]. */
    private fun round(value: Float, bits: Int, step: Int, rest: Int): Int {
        val most = (1 shl bits) - 1
        // This is never below 0, so cutting the number off gives the next lower one.
        val steps = ((value * SCALES[bits] - rest) / step + 0.5f).toInt()
        return minOf(maxOf(steps * step + rest, rest), most - step + 1 + rest)
    }

    /** A color with fewer bits as one with 8 bits. */
    private fun expand(color: Long, bits: Int): Long = (color shl (8 - bits)) or (color shr (2 * bits - 8) and LOW_BITS[bits])

    private fun lossOfFirst(rounded: Long, bits: Int, hasAlpha: Boolean) = loss(firstRed, firstGreen, firstBlue, firstAlpha, expand(rounded, bits), hasAlpha)

    private fun lossOfSecond(rounded: Long, bits: Int, hasAlpha: Boolean) = loss(secondRed, secondGreen, secondBlue, secondAlpha, expand(rounded, bits), hasAlpha)

    private fun loss(red: Float, green: Float, blue: Float, alpha: Float, color: Long, hasAlpha: Boolean): Float {
        val r = red - (color.toInt() and 255)
        val g = green - (color.toInt() ushr 16)
        val b = blue - ((color shr 32).toInt() and 255)
        if (!hasAlpha) return (r * r + g * g) + b * b
        val a = alpha - (color ushr 48).toInt()
        return (r * r + g * g) + (b * b + a * a)
    }

    /**
     * Finds the nearest color on the line for each pixel. The order of the channels in the palette is reversed, so the product with a pixel has the sum of the
     * products of all channels in its middle part. The squared distance is the sum of both squares without twice this sum.
     */
    private fun findIndices(pixels: Pixels, members: ByteArray, hasAlpha: Boolean, from: Long, to: Long, weights: IntArray, limit: Int): Int {
        val palette = palette
        val paletteAlphas = paletteAlphas
        val paletteSquares = paletteSquares
        val count = weights.size
        for (i in 0 until count) {
            val weight = weights[i]
            val color = (from * (64 - weight) + to * weight + ROUNDING) shr 6 and BYTES
            val red = color.toInt() and 255
            val green = color.toInt() shr 16 and 255
            val blue = (color shr 32).toInt() and 255
            val alpha = if (hasAlpha) (color shr 48).toInt() else 0
            palette[i] = blue.toLong() or (green.toLong() shl LANE) or (red.toLong() shl 2 * LANE)
            paletteAlphas[i] = alpha
            paletteSquares[i] = red * red + green * green + blue * blue + alpha * alpha
        }

        var sum = 0
        for (member in members) {
            val pixel = member.toInt()
            val color = pixels.colors[pixel]
            val alpha = pixels.alphas[pixel]
            // The lowest bits have the index, so the first one of several colors with the same distance wins.
            var best = Int.MAX_VALUE
            if (hasAlpha) {
                for (i in 0 until count) {
                    val product = (color * palette[i] ushr 2 * LANE).toInt() and MASK.toInt()
                    best = minOf(best, (paletteSquares[i] - 2 * (product + alpha * paletteAlphas[i]) shl 4) + i)
                }
            } else {
                for (i in 0 until count) {
                    val product = (color * palette[i] ushr 2 * LANE).toInt() and MASK.toInt()
                    best = minOf(best, (paletteSquares[i] - 2 * product shl 4) + i)
                }
            }
            newIndices[pixel] = (best and 15).toByte()
            sum += (best shr 4) + if (hasAlpha) pixels.squares[pixel] else pixels.squares[pixel] - alpha * alpha
            if (sum >= limit) return sum
        }
        return sum
    }

    /** Finds better end colors for the indices. Returns false when all pixels have the same index. */
    private fun improve(pixels: Pixels, members: ByteArray, hasAlpha: Boolean, weights: IntArray): Boolean {
        // All sums are whole numbers of 1/64 or 1/4096.
        var restSquares = 0
        var weightSquares = 0
        var products = 0
        var toFirst = 0L
        var toSecond = 0L
        var alphaToFirst = 0
        var alphaToSecond = 0
        for (member in members) {
            val pixel = member.toInt()
            val weight = weights[newIndices[pixel].toInt()]
            val rest = 64 - weight
            restSquares += rest * rest
            weightSquares += weight * weight
            products += weight * rest
            toFirst += pixels.colors[pixel] * rest
            toSecond += pixels.colors[pixel] * weight
            if (hasAlpha) {
                alphaToFirst += pixels.alphas[pixel] * rest
                alphaToSecond += pixels.alphas[pixel] * weight
            }
        }
        val a = restSquares / 4096f
        val b = weightSquares / 4096f
        val both = products / 4096f
        val divisor = a * b - both * both
        if (divisor < SMALLEST_DIVISOR) return false

        val red = (toFirst and MASK).toInt() / 64f
        val green = (toFirst shr LANE and MASK).toInt() / 64f
        val blue = (toFirst shr 2 * LANE).toInt() / 64f
        val alpha = alphaToFirst / 64f
        val otherRed = (toSecond and MASK).toInt() / 64f
        val otherGreen = (toSecond shr LANE and MASK).toInt() / 64f
        val otherBlue = (toSecond shr 2 * LANE).toInt() / 64f
        val otherAlpha = alphaToSecond / 64f
        setFirst((red * b - otherRed * both) / divisor, (green * b - otherGreen * both) / divisor, (blue * b - otherBlue * both) / divisor, (alpha * b - otherAlpha * both) / divisor)
        setSecond((otherRed * a - red * both) / divisor, (otherGreen * a - green * both) / divisor, (otherBlue * a - blue * both) / divisor, (otherAlpha * a - alpha * both) / divisor)
        return true
    }

    /** The same as [fitLine] for the channel with its own index. All pixels belong to it. */
    private fun fitValues(bits: Int, indexBits: Int): Int {
        val weights = WEIGHTS[indexBits - 2]
        var total = 0
        for (value in ownValues) total += value
        val center = total / PIXELS.toFloat()
        var squares = 0f
        for (value in ownValues) {
            val distance = value - center
            squares += distance * distance
        }
        var first = center
        var second = center
        val length = squares * squares
        if (squares >= SMALLEST_AXIS && length != 0f) {
            var start = 0f
            var end = 0f
            for (value in ownValues) {
                val place = (value - center) * squares / length
                if (place < start) start = place
                if (place > end) end = place
            }
            first = limit(center + squares * start)
            second = limit(center + squares * end)
        }

        var best = Int.MAX_VALUE
        var round = 0
        while (round < ROUNDS && best > 0) {
            val from = round(first, bits, 1, 0)
            val to = round(second, bits, 1, 0)
            val sum = findOwnIndices((from shl (8 - bits)) or (from shr (2 * bits - 8)), (to shl (8 - bits)) or (to shr (2 * bits - 8)), weights, best)
            if (sum >= best) break
            best = sum
            ends[OWN_ENDS] = from
            ends[OWN_ENDS + 4] = to
            newIndices.copyInto(indices, PIXELS)

            var restSquares = 0
            var weightSquares = 0
            var products = 0
            var toFirst = 0
            var toSecond = 0
            for (i in 0 until PIXELS) {
                val weight = weights[newIndices[i].toInt()]
                val rest = 64 - weight
                restSquares += rest * rest
                weightSquares += weight * weight
                products += weight * rest
                toFirst += ownValues[i] * rest
                toSecond += ownValues[i] * weight
            }
            val a = restSquares / 4096f
            val b = weightSquares / 4096f
            val both = products / 4096f
            val divisor = a * b - both * both
            if (divisor < SMALLEST_DIVISOR) break
            first = limit((toFirst / 64f * b - toSecond / 64f * both) / divisor)
            second = limit((toSecond / 64f * a - toFirst / 64f * both) / divisor)
            round++
        }
        return best
    }

    private fun findOwnIndices(from: Int, to: Int, weights: IntArray, limit: Int): Int {
        val count = weights.size
        for (i in 0 until count) paletteAlphas[i] = (from * (64 - weights[i]) + to * weights[i] + 32) shr 6
        var sum = 0
        for (pixel in 0 until PIXELS) {
            val value = ownValues[pixel]
            var best = Int.MAX_VALUE
            for (i in 0 until count) {
                val difference = value - paletteAlphas[i]
                best = minOf(best, (difference * difference shl 4) + i)
            }
            newIndices[pixel] = (best and 15).toByte()
            sum += best shr 4
            if (sum >= limit) return sum
        }
        return sum
    }

    // ---- Writing ----

    private fun write() {
        val type = type
        val hasOwnIndex = type.number == 4 || type.number == 5
        val colorIndexBits = if (type.number == 4 && isSwapped) 3 else type.indexBits
        val ownIndexBits = if (type.number == 4 && !isSwapped) 3 else 2
        for (group in 0 until type.groups) clearFirstBit(group, colorIndexBits, group * 8, 0)
        if (hasOwnIndex) clearFirstBit(0, ownIndexBits, OWN_ENDS, PIXELS)

        low = 0
        high = 0
        position = 0
        put(1 shl type.number, type.number + 1)
        put(grouping, type.groupingBits)
        if (hasOwnIndex) put(rotation, 2)
        if (type.number == 4) put(if (isSwapped) 1 else 0, 1)

        val lowBits = if (type.lowBit == LowBit.None) 0 else 1
        for (channel in 0 until if (type.alphaBits > 0 && !hasOwnIndex) 4 else 3) {
            for (i in 0 until 2 * type.groups) put(bestEnds[i * 4 + channel] shr lowBits, type.colorBits)
        }
        if (hasOwnIndex) {
            put(bestEnds[OWN_ENDS], type.alphaBits)
            put(bestEnds[OWN_ENDS + 4], type.alphaBits)
        }
        for (i in 0 until 2 * type.groups * lowBits step if (type.lowBit == LowBit.PerGroup) 2 else 1) put(bestEnds[i * 4] and 1, 1)

        // The indices with fewer bits come first.
        val isOwnFirst = hasOwnIndex && isSwapped
        putIndices(if (isOwnFirst) PIXELS else 0, if (isOwnFirst) ownIndexBits else colorIndexBits)
        if (hasOwnIndex) putIndices(if (isOwnFirst) 0 else PIXELS, if (isOwnFirst) colorIndexBits else ownIndexBits)
    }

    private fun put(value: Int, count: Int) {
        val bits = value.toLong()
        if (position < 64) {
            low = low or (bits shl position)
            if (position + count > 64) high = high or (bits ushr (64 - position))
        } else {
            high = high or (bits shl (position - 64))
        }
        position += count
    }

    private fun putIndices(start: Int, count: Int) {
        for (i in 0 until PIXELS) {
            val isShorter = i == firstPixel(groupOf(i, type.groups, grouping))
            put(bestIndices[start + i].toInt(), if (isShorter) count - 1 else count)
        }
    }

    /** The pixel of a group whose index is stored without its first bit. */
    private fun firstPixel(group: Int): Int = when {
        group == 0 -> 0
        type.groups == 2 -> SECOND_OF_TWO[grouping].toInt()
        group == 1 -> SECOND_OF_THREE[grouping].toInt()
        else -> THIRD_OF_THREE[grouping].toInt()
    }

    /** Exchanges the end colors of a group when the first bit that is not stored would be 1. */
    private fun clearFirstBit(group: Int, indexBits: Int, endsAt: Int, indicesAt: Int) {
        val most = (1 shl indexBits) - 1
        if (bestIndices[indicesAt + firstPixel(group)] <= most / 2) return
        for (channel in 0 until 4) {
            val end = bestEnds[endsAt + channel]
            bestEnds[endsAt + channel] = bestEnds[endsAt + 4 + channel]
            bestEnds[endsAt + 4 + channel] = end
        }
        for (i in 0 until PIXELS) {
            if (groupOf(i, type.groups, grouping) == group) bestIndices[indicesAt + i] = (most - bestIndices[indicesAt + i]).toByte()
        }
    }

    companion object {
        /** Size of an encoded block. */
        const val BLOCK_SIZE = 16

        private const val PIXELS = 16

        /** A result with this error or less is good enough, so the slower block types are not tried. */
        private const val GOOD_ERROR = 2

        private const val GROUPINGS = 64

        /** The most promising groupings of a type that are tried. */
        private const val GROUPINGS_TO_TRY = 8

        /** The end colors are improved at most this many times. */
        private const val ROUNDS = 3

        /** Place of the end colors for the channel with its own index. */
        private const val OWN_ENDS = 6 * 4

        private const val SMALLEST_AXIS = 1e-6f
        private const val SMALLEST_DIVISOR = 1e-4f

        // The sum of the products of three channels has 18 bits.
        private const val LANE = 18
        private const val MASK = (1L shl LANE) - 1

        // The sum of 16 products has 20 bits. The numbers for a group: ten sums of products, four sums of channels and the number of its pixels.
        private const val FIELD = 21
        private const val FIELD_MASK = (1L shl FIELD) - 1
        private const val SUMS = 5

        // Values for all four channels with 16 bits each.
        private const val ROUNDING = 0x0020002000200020L
        private const val BYTES = 0x00FF00FF00FF00FFL

        private val TYPES = arrayOf(
            BlockType(0, 3, 4, 4, 0, 3, LowBit.PerColor), BlockType(1, 2, 6, 6, 0, 3, LowBit.PerGroup), BlockType(2, 3, 6, 5, 0, 2, LowBit.None),
            BlockType(3, 2, 6, 7, 0, 2, LowBit.PerColor), BlockType(4, 1, 0, 5, 6, 2, LowBit.None), BlockType(5, 1, 0, 7, 8, 2, LowBit.None),
            BlockType(6, 1, 0, 7, 7, 4, LowBit.PerColor), BlockType(7, 2, 6, 5, 5, 2, LowBit.PerColor),
        )

        /** How much of the second end color a pixel has, in 1/64, for indices of 2, 3 and 4 bits. */
        private val WEIGHTS = arrayOf(
            intArrayOf(0, 21, 43, 64), intArrayOf(0, 9, 18, 27, 37, 46, 55, 64), intArrayOf(0, 4, 9, 13, 17, 21, 26, 30, 34, 38, 43, 47, 51, 55, 60, 64),
        )

        /** The largest number with so many bits, divided by 255. */
        private val SCALES = FloatArray(9) { ((1 shl it) - 1) / 255f }

        /** The bits that are left of each channel after its highest ones were moved to the end, see [expand]. */
        private val LOW_BITS = LongArray(9) { bits -> if (bits < 4) 0 else ((1L shl (8 - bits)) - 1) * 0x0001000100010001L }

        /** The groupings with two groups. Bit n is the group of pixel n. */
        private val TWO_GROUPS = intArrayOf(
            0xCCCC, 0x8888, 0xEEEE, 0xECC8, 0xC880, 0xFEEC, 0xFEC8, 0xEC80, 0xC800, 0xFFEC, 0xFE80, 0xE800, 0xFFE8, 0xFF00, 0xFFF0, 0xF000,
            0xF710, 0x008E, 0x7100, 0x08CE, 0x008C, 0x7310, 0x3100, 0x8CCE, 0x088C, 0x3110, 0x6666, 0x366C, 0x17E8, 0x0FF0, 0x718E, 0x399C,
            0xAAAA, 0xF0F0, 0x5A5A, 0x33CC, 0x3C3C, 0x55AA, 0x9696, 0xA55A, 0x73CE, 0x13C8, 0x324C, 0x3BDC, 0x6996, 0xC33C, 0x9966, 0x0660,
            0x0272, 0x04E4, 0x4E40, 0x2720, 0xC936, 0x936C, 0x39C6, 0x639C, 0x9336, 0x9CC6, 0x817E, 0xE718, 0xCCF0, 0x0FCC, 0x7744, 0xEE22,
        )

        /** The groupings with three groups. The group of pixel n has the bits 2n and 2n + 1. */
        private val THREE_GROUPS = longArrayOf(
            0xAA685050, 0x6A5A5040, 0x5A5A4200, 0x5450A0A8, 0xA5A50000, 0xA0A05050, 0x5555A0A0, 0x5A5A5050,
            0xAA550000, 0xAA555500, 0xAAAA5500, 0x90909090, 0x94949494, 0xA4A4A4A4, 0xA9A59450, 0x2A0A4250,
            0xA5945040, 0x0A425054, 0xA5A5A500, 0x55A0A0A0, 0xA8A85454, 0x6A6A4040, 0xA4A45000, 0x1A1A0500,
            0x0050A4A4, 0xAAA59090, 0x14696914, 0x69691400, 0xA08585A0, 0xAA821414, 0x50A4A450, 0x6A5A0200,
            0xA9A58000, 0x5090A0A8, 0xA8A09050, 0x24242424, 0x00AA5500, 0x24924924, 0x24499224, 0x50A50A50,
            0x500AA550, 0xAAAA4444, 0x66660000, 0xA5A0A5A0, 0x50A050A0, 0x69286928, 0x44AAAA44, 0x66666600,
            0xAA444444, 0x54A854A8, 0x95809580, 0x96969600, 0xA85454A8, 0x80959580, 0xAA141414, 0x96960000,
            0xAAAA1414, 0xA05050A0, 0xA0A5A5A0, 0x96000000, 0x40804080, 0xA9A8A9A8, 0xAAAAAA44, 0x2A4A5254,
        )

        // The first bit of an index is not stored for one pixel of each group. In the first group it is pixel 0.
        private val SECOND_OF_TWO = byteArrayOf(
            15, 15, 15, 15, 15, 15, 15, 15, 15, 15, 15, 15, 15, 15, 15, 15, 15, 2, 8, 2, 2, 8, 8, 15, 2, 8, 2, 2, 8, 8, 2, 2,
            15, 15, 6, 8, 2, 8, 15, 15, 2, 8, 2, 2, 2, 15, 15, 6, 6, 2, 6, 8, 15, 15, 2, 2, 15, 15, 15, 15, 15, 2, 2, 15,
        )
        private val SECOND_OF_THREE = byteArrayOf(
            3, 3, 15, 15, 8, 3, 15, 15, 8, 8, 6, 6, 6, 5, 3, 3, 3, 3, 8, 15, 3, 3, 6, 10, 5, 8, 8, 6, 8, 5, 15, 15,
            8, 15, 3, 5, 6, 10, 8, 15, 15, 3, 15, 5, 15, 15, 15, 15, 3, 15, 5, 5, 5, 8, 5, 10, 5, 10, 8, 13, 15, 12, 3, 3,
        )
        private val THIRD_OF_THREE = byteArrayOf(
            15, 8, 8, 3, 15, 15, 3, 8, 15, 15, 15, 15, 15, 15, 15, 8, 15, 8, 15, 3, 15, 8, 15, 8, 3, 15, 6, 10, 15, 15, 10, 8,
            15, 3, 15, 10, 10, 8, 9, 10, 6, 15, 8, 15, 3, 6, 6, 8, 15, 3, 15, 15, 15, 15, 15, 15, 15, 15, 15, 15, 3, 15, 15, 8,
        )

        private fun groupOf(pixel: Int, groups: Int, grouping: Int): Int = when (groups) {
            1 -> 0
            2 -> TWO_GROUPS[grouping] shr pixel and 1
            else -> (THREE_GROUPS[grouping] shr 2 * pixel).toInt() and 3
        }

        /** The pixels of the second and of the third group for the groupings with three groups. Bit n stands for pixel n. */
        private val SECOND_GROUPS = selectionsOf(1)
        private val THIRD_GROUPS = selectionsOf(2)

        private fun selectionsOf(group: Int) = IntArray(GROUPINGS) { grouping -> (0 until PIXELS).sumOf { if (groupOf(it, 3, grouping) == group) 1 shl it else 0 } }

        private val ALL_PIXELS = ByteArray(PIXELS) { it.toByte() }

        /** The pixels of every group, by number of groups, grouping and group. */
        private val MEMBERS = Array(3) { groups ->
            Array(GROUPINGS) { grouping -> Array(groups + 1) { group -> ALL_PIXELS.filter { groupOf(it.toInt(), groups + 1, grouping) == group }.toByteArray() } }
        }

        /** End colors of one channel whose color for the index 1 has the value. They have 7 bits and are stored one behind the other. */
        private val ENDS_OF_VALUE = ByteArray(512).also { ends ->
            for (first in 0 until 128) {
                for (second in 0 until 128) {
                    val weight = WEIGHTS[0][1]
                    val value = ((64 - weight) * (first shl 1 or (first shr 6)) + weight * (second shl 1 or (second shr 6)) + 32) shr 6
                    ends[2 * value] = first.toByte()
                    ends[2 * value + 1] = second.toByte()
                }
            }
        }
    }
}
