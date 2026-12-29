// Decompresses the blocks of PS5 packages. Their format has the name Kraken.
//
// Ported from LibProsperoPkg - A library for building and inspecting PS5 packages.
// Copyright (C) 2026 SvenGDK. License: GPL-3.0
// Its decoder is a translation of "ooz" by Powzix, https://github.com/powzix/ooz. License: GPL-3.0
package com.psmultitools.core.extract

import java.nio.Buffer
import java.nio.ByteBuffer
import java.nio.ByteOrder

/** The names are part of an error message. */
internal enum class KrakenResult { Success, Malformed, UnsupportedEntropy }

/**
 * Decompresses blocks of up to 256 KB. A block has one or two halves with up to 128 KB. Most halves have four arrays: bytes that are not
 * repeated, commands, distances and lengths. Each array can have codes of different lengths (Huffman).
 *
 * One object belongs to one thread at a time. Its arrays are used for every block again.
 */
internal class KrakenDecoder {
    /** The packed block. The caller fills it before [decode]. */
    val packed = ByteArray(BLOCK_SIZE)

    private val packedWords = ByteBuffer.wrap(packed).order(ByteOrder.LITTLE_ENDIAN).asIntBuffer()

    /** The bytes of [packed] in groups of four, because reading them one by one takes too long. The zeros around them are for streams that are damaged. */
    private val words = IntArray(EDGE + BLOCK_SIZE / 4 + EDGE)

    // The array that was read last. An array without codes stays where it is.
    private var arrayData = packed
    private var arrayStart = 0
    private var arraySize = 0

    private val literals = ByteArray(HALF_SIZE)
    private val commands = ByteArray(HALF_SIZE)
    private val distanceCodes = ByteArray(HALF_SIZE)
    private val distanceRests by lazy(LazyThreadSafetyMode.NONE) { ByteArray(HALF_SIZE) }
    private val lengthCodes = ByteArray(HALF_SIZE / 4)
    private val distances = IntArray(HALF_SIZE)
    private val lengths = IntArray(HALF_SIZE / 4)
    private val longLengths = IntArray(MOST_LONG_LENGTHS)

    private val codes = HuffmanCodes()

    /**
     * Decompresses the first [packedSize] bytes of [packed].
     * @param firstSize Packed size of the first half. It only matters when there are two halves.
     * @param flags Four bits for each half, see the constants.
     * @param size Size of the block. Its place in [target] has garbage after an error.
     */
    fun decode(packedSize: Int, firstSize: Int, flags: Int, target: ByteArray, offset: Int, size: Int): KrakenResult {
        if (size <= 0) return if (packedSize == 0) KrakenResult.Success else KrakenResult.Malformed
        val hasTwo = size > HALF_SIZE
        val first = if (hasTwo) firstSize else packedSize
        if (size > BLOCK_SIZE || packedSize > BLOCK_SIZE || first <= 0 || first > packedSize) return KrakenResult.Malformed

        (packedWords as Buffer).clear()
        packedWords.get(words, EDGE, packedSize / 4)
        words.fill(0, EDGE + packedSize / 4, EDGE + packedSize / 4 + EDGE)
        for (i in packedSize and 3.inv() until packedSize) words[EDGE + i / 4] = words[EDGE + i / 4] or ((packed[i].toInt() and 0xFF) shl (i and 3) * 8)

        var error = decodeHalf(0, first, flags, target, offset, offset, minOf(size, HALF_SIZE))
        // The second half can refer to the first one, except when it starts new.
        if (error == 0 && hasTwo) {
            val start = offset + HALF_SIZE
            error = decodeHalf(first, packedSize, flags ushr 4, target, if (flags and SECOND_STARTS_NEW != 0) start else offset, start, size - HALF_SIZE)
        }
        return if (error == 0) KrakenResult.Success else if (error == UNSUPPORTED) KrakenResult.UnsupportedEntropy else KrakenResult.Malformed
    }

    /** Decompresses the packed bytes [from] to [end]. Matches can refer to all bytes from [first] on. Returns 0 or an error. */
    private fun decodeHalf(from: Int, end: Int, flags: Int, target: ByteArray, first: Int, start: Int, size: Int): Int {
        if (end - from == size) {
            System.arraycopy(packed, from, target, start, size)
            return 0
        }
        if (flags and MATCHES != 0) return decodeMatches(from, end, flags and DELTA_LITERALS != 0, target, first, start, size)

        // The half is a single array. It has to use all bytes.
        val used = readArray(from, end, size, target, start)
        if (used < 0) return used
        if (used != end - from || arraySize != size) return MALFORMED
        if (arrayData === packed) System.arraycopy(packed, arrayStart, target, start, size)
        return 0
    }

    private fun decodeMatches(from: Int, packedEnd: Int, areDeltas: Boolean, target: ByteArray, first: Int, start: Int, size: Int): Int {
        var end = packedEnd
        var at = from
        var output = start
        // Matches need something to refer to, so the first bytes are stored.
        if (first == start) {
            if (end - at < SEED_SIZE || size < SEED_SIZE) return MALFORMED
            System.arraycopy(packed, at, target, start, SEED_SIZE)
            at += SEED_SIZE
            output += SEED_SIZE
        }

        // The long lengths can have a part of their own at the end.
        var longSize = -1
        if (at < end && packed[at] < 0) {
            val flag = packed[at++].toInt()
            if (flag and 0x40 != 0) return MALFORMED
            longSize = flag and 0x3F
            if (longSize > 0x1F) {
                if (at >= end) return MALFORMED
                longSize += (packed[at++].toInt() and 0xFF) * 0x20
            }
            end -= longSize
            if (end < at) return MALFORMED
        }

        var used = readArray(at, end, size, literals, 0)
        if (used < 0) return used
        at += used
        val literalData = arrayData
        val literalStart = arrayStart
        val literalCount = arraySize

        used = readArray(at, end, size, commands, 0)
        if (used < 0) return used
        at += used
        val commandData = arrayData
        val commandStart = arrayStart
        val commandCount = arraySize
        if (end - at < 3) return MALFORMED

        // Distances can be a multiple of a number and a rest.
        var scale = 0
        if (packed[at] < 0) scale = (packed[at++].toInt() and 0xFF) - 127
        used = readArray(at, end, commandCount, distanceCodes, 0)
        if (used < 0) return used
        at += used
        val codeData = arrayData
        val codeStart = arrayStart
        val distanceCount = arraySize
        var restData = codeData
        var restStart = 0
        if (scale > 1) {
            used = readArray(at, end, distanceCount, distanceRests, 0)
            if (used < 0) return used
            if (arraySize != distanceCount) return MALFORMED
            at += used
            restData = arrayData
            restStart = arrayStart
        }

        used = readArray(at, end, size / 4, lengthCodes, 0)
        if (used < 0) return used
        at += used
        if (!readNumbers(at, end, longSize, codeData, codeStart, distanceCount, scale, arrayData, arrayStart, arraySize)) return MALFORMED
        if (scale > 1) for (i in 0 until distanceCount) distances[i] = distances[i] * scale - (restData[restStart + i].toInt() and 0xFF)

        val isComplete = if (areDeltas) {
            copyDeltas(literalData, literalStart, literalCount, commandData, commandStart, commandCount, distanceCount, arraySize, target, first, output, start + size)
        } else {
            copyLiterals(literalData, literalStart, literalCount, commandData, commandStart, commandCount, distanceCount, arraySize, target, first, output, start + size)
        }
        return if (isComplete) 0 else MALFORMED
    }

    // ---- Arrays ----

    /**
     * Reads one array with at most [most] bytes. [arrayData], [arrayStart] and [arraySize] tell where it is: in [packed], or in [output] when it had
     * codes. Returns how many packed bytes it used, or an error.
     */
    private fun readArray(from: Int, end: Int, most: Int, output: ByteArray, outputStart: Int): Int {
        if (end - from < 2) return MALFORMED
        val first = packed[from].toInt() and 0xFF
        val isShort = first >= 0x80
        val type = first ushr 4 and 7
        if (type == 0) {
            val head = if (isShort) 2 else 3
            if (end - from < head) return MALFORMED
            val size = if (isShort) byteAt(from) shl 8 and 0xF00 or byteAt(from + 1) else byteAt(from) shl 16 or (byteAt(from + 1) shl 8) or byteAt(from + 2)
            if (size > most || end - from - head < size) return MALFORMED
            arrayData = packed
            arrayStart = from + head
            arraySize = size
            return head + size
        }

        val head = if (isShort) 3 else 5
        if (end - from < head) return MALFORMED
        val packedSize: Int
        val size: Int
        if (isShort) {
            val bits = byteAt(from) shl 16 or (byteAt(from + 1) shl 8) or byteAt(from + 2)
            packedSize = bits and 0x3FF
            size = packedSize + (bits ushr 10 and 0x3FF) + 1
        } else {
            val bits = byteAt(from + 1) shl 24 or (byteAt(from + 2) shl 16) or (byteAt(from + 3) shl 8) or byteAt(from + 4)
            packedSize = bits and 0x3FFFF
            size = (bits ushr 18 or (first shl 14) and 0x3FFFF) + 1
            if (packedSize >= size) return MALFORMED
        }
        if (end - from - head < packedSize || size > most) return MALFORMED
        // Packages have no other types.
        if (type != 2 && type != 4) return UNSUPPORTED
        val start = from + head
        if (!decodeCodes(start, start + packedSize, output, outputStart, size, hasSixStreams = type == 4)) return MALFORMED
        arrayData = output
        arrayStart = outputStart
        arraySize = size
        return head + packedSize
    }

    private fun byteAt(at: Int): Int = packed[at].toInt() and 0xFF

    private fun decodeCodes(from: Int, end: Int, output: ByteArray, start: Int, size: Int, hasSixStreams: Boolean): Boolean {
        val symbols = codes.read(packed, from, end)
        if (symbols < 1) return false
        if (symbols == 1) {
            output.fill(codes.onlySymbol, start, start + size)
            return true
        }
        if (!codes.fillTable()) return false

        var at = codes.end
        if (!hasSixStreams) {
            if (at + 3 > end) return false
            val middle = at + 2 + (byteAt(at) or (byteAt(at + 1) shl 8))
            return decodeStreams(at + 2, middle, end, output, start, size)
        }
        if (at + 6 > end) return false
        val split = byteAt(at) or (byteAt(at + 1) shl 8) or (byteAt(at + 2) shl 16)
        at += 3
        if (split > end - at) return false
        val half = at + split
        val left = byteAt(at) or (byteAt(at + 1) shl 8)
        at += 2
        if (half - at < left + 2 || end - half < 3) return false
        val right = byteAt(half) or (byteAt(half + 1) shl 8)
        if (end - half - 2 < right + 2) return false
        val firstSize = (size + 1) / 2
        return decodeStreams(at, at + left, half, output, start, firstSize)
            && decodeStreams(half + 2, half + 2 + right, end, output, start + firstSize, size - firstSize)
    }

    /**
     * Reads three streams of codes that take turns: the first one goes from [from] to [middle], the second one from [end] back, and the third one
     * from [middle] on, until it meets the second one. The lowest bit of a byte comes first.
     */
    private fun decodeStreams(from: Int, middle: Int, end: Int, output: ByteArray, start: Int, size: Int): Boolean {
        if (middle > end) return false
        val words = words
        val table = codes.table
        // Places are counted in bits from the start of the words, and for the second stream from their end.
        val firstBit = (EDGE * 4 + from) * 8
        val thirdBit = (EDGE * 4 + middle) * 8
        val secondBit = (words.size * 4 - EDGE * 4 - end) * 8
        val firstLimit = thirdBit
        val otherLimit = secondBit + thirdBit + (end - middle) * 8
        val lastWord = words.size - 1
        var a = firstBit
        var b = secondBit
        var c = thirdBit
        var at = start
        val stop = start + size

        // Two words have at least 33 bits, which is enough for three codes.
        while (stop - at >= 9) {
            var word = a ushr 5
            var bits = (words[word].toLong() and LOW or (words[word + 1].toLong() shl 32)) ushr (a and 31)
            var code = table[bits.toInt() and 0x7FF].toInt()
            output[at] = code.toByte()
            a += code shr 8
            bits = bits ushr (code shr 8)
            code = table[bits.toInt() and 0x7FF].toInt()
            output[at + 3] = code.toByte()
            a += code shr 8
            bits = bits ushr (code shr 8)
            code = table[bits.toInt() and 0x7FF].toInt()
            output[at + 6] = code.toByte()
            a += code shr 8

            word = lastWord - (b ushr 5)
            bits = (Integer.reverseBytes(words[word]).toLong() and LOW or (Integer.reverseBytes(words[word - 1]).toLong() shl 32)) ushr (b and 31)
            code = table[bits.toInt() and 0x7FF].toInt()
            output[at + 1] = code.toByte()
            b += code shr 8
            bits = bits ushr (code shr 8)
            code = table[bits.toInt() and 0x7FF].toInt()
            output[at + 4] = code.toByte()
            b += code shr 8
            bits = bits ushr (code shr 8)
            code = table[bits.toInt() and 0x7FF].toInt()
            output[at + 7] = code.toByte()
            b += code shr 8

            word = c ushr 5
            bits = (words[word].toLong() and LOW or (words[word + 1].toLong() shl 32)) ushr (c and 31)
            code = table[bits.toInt() and 0x7FF].toInt()
            output[at + 2] = code.toByte()
            c += code shr 8
            bits = bits ushr (code shr 8)
            code = table[bits.toInt() and 0x7FF].toInt()
            output[at + 5] = code.toByte()
            c += code shr 8
            bits = bits ushr (code shr 8)
            code = table[bits.toInt() and 0x7FF].toInt()
            output[at + 8] = code.toByte()
            c += code shr 8

            if (a > firstLimit || b + c > otherLimit) return false
            at += 9
        }
        while (at < stop) {
            var word = a ushr 5
            var code = table[((words[word].toLong() and LOW or (words[word + 1].toLong() shl 32)) ushr (a and 31)).toInt() and 0x7FF].toInt()
            output[at++] = code.toByte()
            a += code shr 8
            if (at >= stop) break
            word = lastWord - (b ushr 5)
            code = table[((Integer.reverseBytes(words[word]).toLong() and LOW or (Integer.reverseBytes(words[word - 1]).toLong() shl 32)) ushr (b and 31)).toInt() and 0x7FF].toInt()
            output[at++] = code.toByte()
            b += code shr 8
            if (at >= stop) break
            word = c ushr 5
            code = table[((words[word].toLong() and LOW or (words[word + 1].toLong() shl 32)) ushr (c and 31)).toInt() and 0x7FF].toInt()
            output[at++] = code.toByte()
            c += code shr 8
        }
        // All bytes have to be used, and every byte by one stream only.
        return a + 7 ushr 3 == firstLimit ushr 3 && (b + 7 ushr 3) + (c + 7 ushr 3) == otherLimit ushr 3
    }

    // ---- Distances and lengths ----

    /**
     * Fills [distances] and [lengths]. Their codes tell how many more bits belong to a number. The bits come from both ends of a part in turn, the highest
     * bit of a byte first. The long lengths are behind them, or in a part of their own with [longSize] bytes, when that is not negative.
     */
    private fun readNumbers(
        from: Int, end: Int, longSize: Int, codeData: ByteArray, codeStart: Int, distanceCount: Int, scale: Int, lengthData: ByteArray, lengthStart: Int, lengthCount: Int,
    ): Boolean {
        val words = words
        val lastWord = words.size - 1
        val firstBit = (EDGE * 4 + from) * 8
        val lastBit = (words.size * 4 - EDGE * 4 - end) * 8
        val limit = firstBit + lastBit + (end - from) * 8
        var front = firstBit
        var back = lastBit

        var longCount = 0
        if (longSize < 0) {
            val word = lastWord - (back ushr 5)
            var bits = (words[word].toLong() shl 32 or (words[word - 1].toLong() and LOW)) shl (back and 31)
            val zeros = bits.countLeadingZeroBits()
            if (zeros > 18) return false
            back += zeros * 2 + 1
            // The number can reach over the 33 bits, so it is read from a new place.
            val next = back - zeros - 1
            val nextWord = lastWord - (next ushr 5)
            bits = (words[nextWord].toLong() shl 32 or (words[nextWord - 1].toLong() and LOW)) shl (next and 31)
            longCount = (bits ushr (63 - zeros)).toInt() - 1
        } else {
            for (i in lengthStart until lengthStart + lengthCount) if (lengthData[i] == LONG) longCount++
        }
        if (longCount > MOST_LONG_LENGTHS) return false

        val distances = distances
        for (i in 0 until distanceCount) {
            val bits: Long
            val isFront = i and 1 == 0
            if (isFront) {
                if (front + back > limit) return false
                val word = front ushr 5
                bits = (Integer.reverseBytes(words[word]).toLong() shl 32 or (Integer.reverseBytes(words[word + 1]).toLong() and LOW)) shl (front and 31)
            } else {
                val word = lastWord - (back ushr 5)
                bits = (words[word].toLong() shl 32 or (words[word - 1].toLong() and LOW)) shl (back and 31)
            }
            val code = codeData[codeStart + i].toInt() and 0xFF
            var count: Int
            if (scale != 0) {
                count = code ushr 3
                if (count > 26) return false
                distances[i] = 8 - (8 + (code and 7) shl count or (bits ushr 1 ushr (63 - count)).toInt())
            } else if (code < 0xF0) {
                count = (code ushr 4) + 4
                distances[i] = 248 - (code and 15) - ((1 shl count or (bits ushr (64 - count)).toInt()) shl 4)
            } else {
                count = code - 0xF0 + 4
                distances[i] = -8322816 - ((1 shl count or (bits ushr (64 - count)).toInt()) shl 12) - (bits shl count ushr 52).toInt()
                count += 12
            }
            if (isFront) front += count else back += count
        }
        if (front + back > limit) return false

        if (longSize < 0) {
            if (!readLongLengths(front, back, firstBit + lastBit, end - from, longCount)) return false
        } else {
            if ((front + 7 ushr 3) + (back + 7 ushr 3) != limit ushr 3) return false
            val longFirst = firstBit + (end - from) * 8
            val longLast = lastBit - longSize * 8
            if (!readLongLengths(longFirst, longLast, longFirst + longLast, longSize, longCount)) return false
        }

        val lengths = lengths
        var next = 0
        for (i in 0 until lengthCount) {
            val code = lengthData[lengthStart + i].toInt() and 0xFF
            if (code != 255) {
                lengths[i] = code + 3
            } else {
                if (next >= longCount) return false
                lengths[i] = longLengths[next++] + 258
            }
        }
        return next == longCount
    }

    /** Reads the lengths from both ends of a part. The places [front] and [back] can be inside of it already. Both sides have to meet at the end. */
    private fun readLongLengths(from: Int, to: Int, start: Int, size: Int, count: Int): Boolean {
        val lastWord = words.size - 1
        val limit = start + size * 8
        var front = from
        var back = to
        for (i in 0 until count) {
            if (front + back > limit) return false
            val bits: Long
            if (i and 1 == 0) {
                val word = front ushr 5
                bits = (Integer.reverseBytes(words[word]).toLong() shl 32 or (Integer.reverseBytes(words[word + 1]).toLong() and LOW)) shl (front and 31)
            } else {
                val word = lastWord - (back ushr 5)
                bits = (words[word].toLong() shl 32 or (words[word - 1].toLong() and LOW)) shl (back and 31)
            }
            val zeros = bits.countLeadingZeroBits()
            if (zeros > 12) return false
            longLengths[i] = (bits shl zeros ushr (57 - zeros)).toInt() - 64
            val used = zeros * 2 + 7
            if (i and 1 == 0) front += used else back += used
        }
        return (front + 7 ushr 3) + (back + 7 ushr 3) == limit ushr 3
    }

    // ---- Matches ----

    /**
     * Runs the commands: each one copies some new bytes and then bytes that were there before. The last three distances are remembered.
     * The rest of the literals is behind the last match.
     */
    private fun copyLiterals(
        literals: ByteArray, literalStart: Int, literalCount: Int, commands: ByteArray, commandStart: Int, commandCount: Int, distanceCount: Int, lengthCount: Int,
        target: ByteArray, first: Int, start: Int, end: Int,
    ): Boolean {
        val distances = distances
        val lengths = lengths
        var literal = literalStart
        val literalEnd = literalStart + literalCount
        var nextDistance = 0
        var nextLength = 0
        var at = start
        var recent = -8
        var second = -8
        var third = -8
        for (i in commandStart until commandStart + commandCount) {
            val command = commands[i].toInt()
            var count = command and 3
            if (count == 3) {
                if (nextLength >= lengthCount) return false
                count = lengths[nextLength++]
            }
            if (count > 0) {
                if (count > literalEnd - literal || count > end - at) return false
                if (count < LONG_COPY) {
                    for (j in 0 until count) target[at + j] = literals[literal + j]
                } else {
                    System.arraycopy(literals, literal, target, at, count)
                }
                at += count
                literal += count
            }

            val kind = command ushr 6 and 3
            if (kind != 0) {
                val distance: Int
                if (kind == 1) {
                    distance = second
                } else {
                    if (kind == 2) {
                        distance = third
                    } else {
                        if (nextDistance >= distanceCount) return false
                        distance = distances[nextDistance++]
                    }
                    third = second
                }
                second = recent
                recent = distance
            }

            count = command ushr 2 and 15
            if (count != 15) {
                count += 2
            } else {
                if (nextLength >= lengthCount) return false
                count = lengths[nextLength++] + 14
            }
            val from = at + recent
            if (recent >= 0 || from < first || count > end - at) return false
            if (count < LONG_COPY) {
                for (j in 0 until count) target[at + j] = target[from + j]
            } else {
                copyLong(target, from, at, count)
            }
            at += count
        }

        val rest = end - at
        if (nextDistance != distanceCount || nextLength != lengthCount || rest != literalEnd - literal) return false
        System.arraycopy(literals, literal, target, at, rest)
        return true
    }

    /** Like [copyLiterals], but the new bytes are differences to the bytes at the last distance. */
    private fun copyDeltas(
        literals: ByteArray, literalStart: Int, literalCount: Int, commands: ByteArray, commandStart: Int, commandCount: Int, distanceCount: Int, lengthCount: Int,
        target: ByteArray, first: Int, start: Int, end: Int,
    ): Boolean {
        val distances = distances
        val lengths = lengths
        var literal = literalStart
        val literalEnd = literalStart + literalCount
        var nextDistance = 0
        var nextLength = 0
        var at = start
        var recent = -8
        var second = -8
        var third = -8
        for (i in commandStart until commandStart + commandCount) {
            val command = commands[i].toInt()
            var count = command and 3
            if (count == 3) {
                if (nextLength >= lengthCount) return false
                count = lengths[nextLength++]
            }
            if (count > 0) {
                if (count > literalEnd - literal || count > end - at) return false
                for (j in 0 until count) target[at + j] = (literals[literal + j] + target[at + recent + j]).toByte()
                at += count
                literal += count
            }

            val kind = command ushr 6 and 3
            if (kind != 0) {
                val distance: Int
                if (kind == 1) {
                    distance = second
                } else {
                    if (kind == 2) {
                        distance = third
                    } else {
                        if (nextDistance >= distanceCount) return false
                        distance = distances[nextDistance++]
                    }
                    third = second
                }
                second = recent
                recent = distance
            }

            count = command ushr 2 and 15
            if (count != 15) {
                count += 2
            } else {
                if (nextLength >= lengthCount) return false
                count = lengths[nextLength++] + 14
            }
            val from = at + recent
            if (recent >= 0 || from < first || count > end - at) return false
            if (count < LONG_COPY) {
                for (j in 0 until count) target[at + j] = target[from + j]
            } else {
                copyLong(target, from, at, count)
            }
            at += count
        }

        val rest = end - at
        if (nextDistance != distanceCount || nextLength != lengthCount || rest != literalEnd - literal) return false
        for (j in 0 until rest) target[at + j] = (literals[literal + j] + target[at + recent + j]).toByte()
        return true
    }

    /** Copies a long match. It can overlap itself, then the copied bytes are the source of the next ones. */
    private fun copyLong(target: ByteArray, from: Int, start: Int, count: Int) {
        var done = 0
        while (done < count) {
            val part = minOf(count - done, start - from + done)
            System.arraycopy(target, from, target, start + done, part)
            done += part
        }
    }

    /**
     * Finds out how a packed half is stored when that is not known. The bytes do not tell whether the literals are differences.
     * @param size Size of the half after decompression.
     * @return The flags of the half without [STARTS_NEW], or -1 when it is not certain.
     */
    fun findFlags(from: Int, end: Int, size: Int, isFirst: Boolean): Int {
        val count = end - from
        if (count == size) return STORED
        // A single array starts with its type and both sizes.
        if (count > 5 && packed[from].toInt() and 0xC0 == 0) {
            val sizes = (byteAt(from) and 15).toLong() shl 32 or (byteAt(from + 1) shl 24 or (byteAt(from + 2) shl 16) or (byteAt(from + 3) shl 8) or byteAt(from + 4)).toLong().and(LOW)
            if (sizes == ((size - 1).toLong() shl 18 or (count - 5).toLong())) return 0
        }
        // The literals are the first array, behind the first bytes and the size of the last part. Only an array without codes begins with a small number.
        var at = from + if (isFirst) SEED_SIZE else 0
        if (at + 2 < end) at += if (byteAt(at) and 0xA0 == 0xA0) 2 else 1
        return if (at < end && byteAt(at) < 4) MATCHES else -1
    }

    companion object {
        const val BLOCK_SIZE = 0x40000

        /** Size of the first half of a block. Smaller blocks have only one. */
        const val HALF_SIZE = 0x20000

        /** The literals are differences to the bytes of the last match. */
        const val DELTA_LITERALS = 1

        /** The half has matches. Without this flag it is a single array. */
        const val MATCHES = 2

        /** The half does not refer to the first one. */
        const val STARTS_NEW = 4

        /** The half is stored as it is. The sizes tell the same. */
        const val STORED = 8
        private const val SECOND_STARTS_NEW = STARTS_NEW shl 4

        private const val MALFORMED = -1
        private const val UNSUPPORTED = -2
        private const val SEED_SIZE = 8
        private const val MOST_LONG_LENGTHS = 512

        /** The code of a length that has a number of its own. */
        private const val LONG: Byte = -1

        /** Words around the packed bytes. A damaged stream is noticed after at most two of them. */
        private const val EDGE = 4
        private const val LOW = 0xFFFFFFFFL

        /** Shorter parts are copied faster by a loop. */
        private const val LONG_COPY = 48
    }
}
