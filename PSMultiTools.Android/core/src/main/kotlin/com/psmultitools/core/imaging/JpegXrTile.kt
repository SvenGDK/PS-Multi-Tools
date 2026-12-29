package com.psmultitools.core.imaging

import kotlin.math.abs

/** The packets of a tile: one reader for everything, or one for each frequency band. */
internal class JpegXrReaders(val dc: JpegXrBitReader, val low: JpegXrBitReader?, val high: JpegXrBitReader?, val plain: JpegXrBitReader?)

/**
 * Reads the coefficients of the macroblocks in one tile column. The colors and a transparency that is stored between them have one object each.
 * @param withLow False when the low frequencies are not needed and have a packet of their own.
 * @param withHigh The same for the high frequencies.
 */
internal class JpegXrTile(private val planes: JpegXrPlanes, private val width: Int, withLow: Boolean, withHigh: Boolean) {
    private val layout = planes.layout
    private val channels = planes.channels
    private val fullChannels = if (planes.hasSmallChroma) 1 else channels

    /** The planes are luma and two chroma planes, which share some of their codes. */
    private val hasSharedChroma = layout == JpegXrLayout.Yuv420 || layout == JpegXrLayout.Yuv422 || layout == JpegXrLayout.Yuv444
    private val hasLow = withLow && planes.bands != JpegXrBands.OnlyDc
    private val hasHigh = withHigh && (planes.bands == JpegXrBands.All || planes.bands == JpegXrBands.NoPlainBits)

    private val codes = Array(CODE_COUNT) { JpegXrAdaptiveCode(codesFor(SYMBOLS[it])) }
    private val patternCode = JpegXrAdaptiveCode(if (hasSharedChroma) JpegXrTables.codes9 else JpegXrTables.codes5)
    private val groupCode = JpegXrAdaptiveCode(JpegXrTables.codes5)
    private val dcBits = JpegXrPlainBits(0)
    private val lowBits = JpegXrPlainBits(1)
    private val highBits = JpegXrPlainBits(2)

    // Order of the coefficients: the number of uses above the lowest byte, the position in the lowest byte.
    private val lowScan = IntArray(16)
    private val chromaScan = IntArray(16)
    private val horizontalScan = IntArray(16)
    private val verticalScan = IntArray(16)

    private val low = IntArray(channels * 16)
    private val patterns = IntArray(channels)
    private val found = IntArray(2)
    private val ones = IntArray(2)
    private val zeros = IntArray(2)
    private val patternState = IntArray(2)
    private var allLowCount = 0
    private var noLowCount = 0

    private var above = IntArray(width * channels * KNOWN)
    private var current = IntArray(width * channels * KNOWN)
    private var setsAbove = IntArray(width)
    private var setsCurrent = IntArray(width)
    private val dcSteps = JpegXrQuantizers(channels)
    private val lowSteps = JpegXrQuantizers(channels)
    private val highSteps = JpegXrQuantizers(channels)

    private lateinit var readers: JpegXrReaders
    private var trimmedBits = 0
    private var isFirstRow = true

    /** Size of a step of the high frequencies of the first channel, the old filter needs it. Without this band it is a fixed value like in the decoder of Windows. */
    fun highStep(set: Int): Int = if (hasHigh) highSteps.steps[set * channels] else 1255

    /**
     * Starts with a new tile, everything that was learned is forgotten.
     * @param trimmed Number of the lowest bits that are not in the file.
     */
    fun start(packets: JpegXrReaders, trimmed: Int) {
        readers = packets
        trimmedBits = trimmed
        isFirstRow = true
        for (code in codes) code.reset()
        patternCode.reset()
        groupCode.reset()
        JpegXrTables.lowScan.copyInto(lowScan)
        JpegXrTables.horizontalScan.copyInto(horizontalScan)
        JpegXrTables.verticalScan.copyInto(verticalScan)
        dcBits.reset(8)
        lowBits.reset(4)
        highBits.reset(0)
        allLowCount = 1
        noLowCount = 1
        ones.fill(-4)
        zeros.fill(4)
        patternState.fill(0)
    }

    /** Reads the steps at the start of a tile. The colors and the transparency take turns, so there is one function for each band. */
    fun readDcSteps() {
        if (planes.dc != null) dcSteps.copyFrom(planes.dc) else dcSteps.readSet(readers.dc, 0, planes.isScaled, true)
    }

    fun readLowSteps() {
        if (!hasLow) return
        val reader = readers.low!!
        if (planes.low != null) lowSteps.copyFrom(planes.low) else if (reader.readFlag()) lowSteps.copyFrom(dcSteps) else lowSteps.readSets(reader, planes.isScaled, true)
    }

    fun readHighSteps() {
        if (!hasHigh) return
        val reader = readers.high!!
        if (planes.high != null) highSteps.copyFrom(planes.high) else if (reader.readFlag()) highSteps.copyFrom(lowSteps) else highSteps.readSets(reader, planes.isScaled, false)
    }

    /** Call this after each line of macroblocks. */
    fun endRow() {
        above = current.also { current = above }
        setsAbove = setsCurrent.also { setsCurrent = setsAbove }
        isFirstRow = false
        if (readers.dc.isPastEnd || readers.low?.isPastEnd == true || readers.high?.isPastEnd == true) throw incompletePicture()
    }

    /**
     * Reads the next macroblock and writes its coefficients into the planes, which must be zero there.
     * @param x Number of the macroblock in the tile, all of them have to be read one after the other.
     * @param starts Place of the macroblock in each plane, the first one belongs to the plane [first].
     * @return The set of steps of the high frequencies.
     */
    fun read(x: Int, targets: Array<IntArray>, starts: IntArray, first: Int): Int {
        // The codes adapt at every 16th macroblock and at the end of the line.
        val isStart = x and 15 == 0
        val adapts = isStart || x == width - 1
        val reader = readers.dc
        var lowSet = if (hasLow && readers.low === reader) readSet(reader, lowSteps) else 0
        var highSet = if (hasHigh && readers.high === reader) readSet(reader, highSteps) else 0
        readDc(adapts)
        if (hasLow) {
            if (readers.low !== reader) lowSet = readSet(readers.low!!, lowSteps)
            readLow(isStart, adapts)
        }
        predictLow(x, lowSet)
        scale(targets, starts, first, lowSet)
        if (hasHigh) {
            if (readers.high !== reader) highSet = readSet(readers.high!!, highSteps)
            if (highSteps.indexBits == 0 && highSteps.sets > 1) highSet = lowSet
            val direction = findHighDirection()
            readHigh(x, targets, starts, first, highSet, if (direction == 1) verticalScan else horizontalScan, isStart, adapts)
            predictHigh(targets, starts, first, direction)
        }
        remember(x, lowSet)
        return highSet
    }

    private fun readSet(reader: JpegXrBitReader, steps: JpegXrQuantizers): Int {
        val set = if (steps.indexBits > 0 && reader.readFlag()) reader.read(steps.indexBits) + 1 else 0
        return if (set < steps.sets) set else throw damagedPicture()
    }

    private fun readSymbol(reader: JpegXrBitReader, code: JpegXrAdaptiveCode): Int {
        reader.refill()
        val entry = code.lookup[(reader.bits ushr 56).toInt()]
        reader.read(entry and 255)
        code.balance += (entry shl 8) shr 24
        return (entry shr 8) and 255
    }

    private fun readDc(adapts: Boolean) {
        val reader = readers.dc
        low.fill(0)
        found.fill(0)
        if (hasSharedChroma) {
            val pattern = readSymbol(reader, codes[DC_PATTERN])
            low[0] = readDcValue(reader, pattern and 4 != 0, 0, DC_LEVEL)
            low[16] = readDcValue(reader, pattern and 2 != 0, 1, DC_LEVEL + 1)
            low[32] = readDcValue(reader, pattern and 1 != 0, 1, DC_LEVEL + 1)
        } else for (channel in 0 until channels) low[channel * 16] = readDcValue(reader, reader.readFlag(), if (channel == 0) 0 else 1, DC_LEVEL)
        dcBits.update(layout, channels, found)

        if (!adapts) return
        codes[DC_LEVEL].adapt()
        codes[DC_LEVEL + 1].adapt()
    }

    private fun readDcValue(reader: JpegXrBitReader, isLarge: Boolean, kind: Int, code: Int): Int {
        var value = 0
        val count = dcBits.count[kind]
        if (isLarge) {
            val symbol = readSymbol(reader, codes[code])
            value = (if (symbol < 6) JpegXrTables.levelStart[symbol] + reader.read(JpegXrTables.levelBits[symbol]) else readLargeLevel(reader)) - 1
            found[kind]++
        }
        value = (value shl count) or reader.read(count)
        return if (value != 0 && reader.readFlag()) -value else value
    }

    private fun readLargeLevel(reader: JpegXrBitReader): Int {
        var count = reader.read(4) + 4
        if (count == 19) {
            count += reader.read(2)
            if (count == 22) count += reader.read(3)
        }
        return 2 + (1 shl count) + reader.read(count)
    }

    private fun readLow(isStart: Boolean, adapts: Boolean) {
        val reader = readers.low!!
        if (isStart) {
            resetUses(lowScan)
            if (planes.hasSmallChroma) {
                // The order of the small chroma planes never changes: the numbers of uses are far apart.
                val order = if (layout == JpegXrLayout.Yuv420) JpegXrTables.lowScan420 else JpegXrTables.lowScan422
                for (i in 0 until 16) chromaScan[i] = ((16 - i) shl 16) or order[i]
            }
        }
        val parts = if (planes.hasSmallChroma) 2 else channels
        var pattern = 0
        if (hasSharedChroma) pattern = readLowPattern(reader, parts)
        else for (channel in 0 until channels) pattern = pattern or (reader.read(1) shl channel)

        found.fill(0)
        for (part in 0 until parts) {
            val kind = if (part == 0) 0 else 1
            val count = lowBits.count[kind]
            val hasValues = (pattern shr part) and 1 != 0
            if (part == 0 || !planes.hasSmallChroma) {
                if (hasValues) found[kind] += readBlock(reader, low, part * 16, 1, 1, lowScan, LOW_CODES + kind * CHROMA_CODES)
                if (count > 0) for (i in 1 until 16) addPlainBits(reader, part * 16 + i, count)
                continue
            }

            // The low frequencies of both small chroma planes take turns. The number of free places behind them belongs to the code, so they end at place 15.
            val perChannel = if (layout == JpegXrLayout.Yuv420) 4 else 8
            if (hasValues) found[kind] += readBlock(reader, low, 16, 1, 18 - 2 * perChannel, chromaScan, LOW_CODES + CHROMA_CODES)
            if (count > 0) for (i in 1 until perChannel) {
                addPlainBits(reader, 16 + i, count)
                addPlainBits(reader, 32 + i, count)
            }
        }
        lowBits.update(layout, channels, found)
        if (adapts) for (i in LOW_CODES until HIGH_CODES) codes[i].adapt()
    }

    /** Tells which planes have low frequencies with a code, one bit for each. Both small chroma planes count as one. */
    private fun readLowPattern(reader: JpegXrBitReader, parts: Int): Int {
        val all = (1 shl parts) - 1
        var pattern = 0
        if (noLowCount <= 0 || allLowCount < 0) {
            if (reader.readFlag()) {
                val more = reader.read(parts - 1)
                pattern = if (more == 0) 1 else more * 2 + reader.read(1)
            }
            if (allLowCount < noLowCount) pattern = all - pattern
        } else pattern = reader.read(parts)
        allLowCount = (allLowCount + (if (pattern == all) -3 else 1)).coerceIn(-8, 7)
        noLowCount = (noLowCount + (if (pattern == 0) -3 else 1)).coerceIn(-8, 7)
        return pattern
    }

    private fun addPlainBits(reader: JpegXrBitReader, place: Int, count: Int) {
        val value = low[place]
        val more = reader.read(count)
        low[place] = if (value > 0) (value shl count) + more else if (value < 0) (value shl count) - more else if (more != 0 && reader.readFlag()) -more else more
    }

    private fun resetUses(scan: IntArray) {
        // The first place never moves. The others start with an advantage that shrinks with their number.
        scan[0] = (0x7FFF shl 8) or (scan[0] and 255)
        for (i in 1 until 16) scan[i] = ((34 - 2 * i) shl 8) or (scan[i] and 255)
    }

    /**
     * Reads the coefficients of a block that are not zero and counts them. It works on copies of the state of the reader, most of the time is spent here.
     * @param step Size of a step, it is multiplied with each value.
     * @param firstPosition The first place that can have a value.
     * @param scan Order of the places, it follows the picture.
     * @param firstCode The code for the first symbol, two others and the ones for the levels follow it.
     */
    private fun readBlock(reader: JpegXrBitReader, target: IntArray, start: Int, step: Int, firstPosition: Int, scan: IntArray, firstCode: Int): Int {
        reader.refill()
        var bits = reader.bits
        var count = reader.count
        val runs = JpegXrTables.runs
        val levelStart = JpegXrTables.levelStart
        val levelBits = JpegXrTables.levelBits
        val levelCode = if (firstCode < HIGH_CODES) LOW_CODES + LEVEL_CODES else HIGH_CODES + LEVEL_CODES
        var position = firstPosition

        // Bits of the first symbol: 1 no zeros before the coefficient, 2 the level is 2 or more. The rest tells what follows: 0 nothing, odd the next place, even a run of zeros.
        var code = codes[firstCode]
        var entry = code.lookup[(bits ushr 56).toInt()]
        var symbol = (entry shr 8) and 255
        bits = bits shl (entry and 255)
        count -= entry and 255
        code.balance += (entry shl 8) shr 24
        code.secondBalance += entry shr 24
        var next = symbol shr 2
        var context = symbol and next and 1
        var number = 0
        var hasRun = symbol and 1 == 0
        var isLarge = symbol and 2 != 0

        while (true) {
            val sign = (bits shr 63).toInt()
            var value = (step xor sign) - sign
            bits = bits shl 1
            count--
            if (isLarge) {
                code = codes[levelCode + context]
                entry = code.lookup[(bits ushr 56).toInt()]
                symbol = (entry shr 8) and 255
                bits = bits shl (entry and 255)
                count -= entry and 255
                code.balance += (entry shl 8) shr 24
                if (symbol < 6) {
                    val more = levelBits[symbol]
                    value *= levelStart[symbol] + (bits ushr 1 ushr (63 - more)).toInt()
                    bits = bits shl more
                    count -= more
                } else {
                    reader.bits = bits
                    reader.count = count
                    value *= readLargeLevel(reader)
                    reader.refill()
                    bits = reader.bits
                    count = reader.count
                }
            }
            if (hasRun) {
                // Only the first run is stored behind its coefficient.
                entry = runs[((15 - position) shl JpegXrTables.RUN_BITS) or (bits ushr (64 - JpegXrTables.RUN_BITS)).toInt()]
                bits = bits shl (entry and 255)
                count -= entry and 255
                position += entry shr 8
                if (position > 15) throw damagedPicture()
                hasRun = false
            }

            entry = scan[position] + 256
            target[start + (entry and 255)] = value
            val before = scan[position - 1]
            if (entry > (before or 255)) {
                scan[position] = before
                scan[position - 1] = entry
            } else scan[position] = entry
            position++
            number++
            if (next == 0) break

            // The rest of the loop needs up to 24 bits, large levels fill up on their own.
            if (count < 24) {
                reader.bits = bits
                reader.count = count
                reader.refill()
                bits = reader.bits
                count = reader.count
            }
            if (position > 15) throw damagedPicture()
            if (next and 1 == 0) {
                entry = runs[((15 - position) shl JpegXrTables.RUN_BITS) or (bits ushr (64 - JpegXrTables.RUN_BITS)).toInt()]
                bits = bits shl (entry and 255)
                count -= entry and 255
                position += entry shr 8
                if (position > 15) throw damagedPicture()
            }
            if (position < 14) {
                code = codes[firstCode + 1 + context]
                entry = code.lookup[(bits ushr 56).toInt()]
                symbol = (entry shr 8) and 255
                bits = bits shl (entry and 255)
                count -= entry and 255
                code.balance += (entry shl 8) shr 24
                code.secondBalance += entry shr 24
            } else if (position == 14) {
                // Only one more place is left: 0 nothing follows, 10 the last place follows, 11 this level is large and one more bit tells whether the last place follows.
                val length = if (bits >= 0) 1 else if (bits and (1L shl 62) == 0L) 2 else 3
                symbol = if (length == 1) 0 else if (length == 2) 2 else 1 + ((bits ushr 60).toInt() and 2)
                bits = bits shl length
                count -= length
            } else {
                symbol = (bits ushr 63).toInt()
                bits = bits shl 1
                count--
            }
            next = symbol shr 1
            context = context and next
            isLarge = symbol and 1 != 0
        }
        reader.bits = bits
        reader.count = count
        return number
    }

    /** Reads the lowest bits of all coefficients of a block, they are stored without a code. */
    private fun readPlainBits(reader: JpegXrBitReader, target: IntArray, start: Int, step: Int, length: Int) {
        var bits = reader.bits
        var count = reader.count
        for (place in JpegXrTables.plainOrder) {
            if (count <= length) {
                reader.bits = bits
                reader.count = count
                reader.refill()
                bits = reader.bits
                count = reader.count
            }
            val at = start + place
            val value = target[at]
            val more = (bits ushr (64 - length)).toInt()
            bits = bits shl length
            count -= length
            if (value > 0) target[at] = value + more * step
            else if (value < 0) target[at] = value - more * step
            else if (more != 0) {
                // Only coefficients that were zero have a sign here.
                val sign = (bits shr 63).toInt()
                bits = bits shl 1
                count--
                target[at] = ((more xor sign) - sign) * step
            }
        }
        reader.bits = bits
        reader.count = count
    }

    private fun readHigh(x: Int, targets: Array<IntArray>, starts: IntArray, first: Int, highSet: Int, scan: IntArray, isStart: Boolean, adapts: Boolean) {
        if (isStart) {
            resetUses(horizontalScan)
            resetUses(verticalScan)
        }
        readPatterns()
        predictPatterns(x)

        val reader = readers.high!!
        val plainReader = readers.plain
        found.fill(0)
        for (channel in 0 until channels) {
            val kind = if (channel == 0) 0 else 1
            val count = highBits.count[kind]
            val plain = if (plainReader == null) 0 else count - trimmedBits
            val step = highSteps.steps[highSet * channels + channel]
            val start = starts[first + channel]
            val target = targets[first + channel]
            var pattern = patterns[channel]
            for (block in if (channel < fullChannels) JpegXrTables.blocks else if (layout == JpegXrLayout.Yuv420) JpegXrTables.blocks420 else JpegXrTables.blocks422) {
                if (pattern and 1 != 0) found[kind] += readBlock(reader, target, start + block, step shl count, 1, scan, HIGH_CODES + kind * CHROMA_CODES)
                pattern = pattern shr 1
                if (plain > 0) readPlainBits(plainReader!!, target, start + block, step shl trimmedBits, plain)
            }
        }
        highBits.update(layout, channels, found)

        if (!adapts) return
        patternCode.adapt()
        groupCode.adapt()
        for (i in HIGH_CODES until CODE_COUNT) codes[i].adapt()
    }

    /** Reads which blocks have high frequencies with a code. The bits still have to be compared with the neighbors. */
    private fun readPatterns() {
        val reader = readers.high!!
        patterns.fill(0)
        for (part in 0 until if (hasSharedChroma) 1 else channels) {
            val groups = readChoice(reader, readSymbol(reader, groupCode))
            for (group in 0 until 4) {
                if (groups and (1 shl group) == 0) continue
                var kind = readSymbol(reader, patternCode) + 1
                var chroma = 0
                if (kind >= 6) {
                    chroma = if (reader.readFlag()) 1 else if (reader.readFlag()) 2 else 3
                    if (kind == 9) kind += if (reader.readFlag()) 0 else if (reader.readFlag()) 1 else 2
                    kind -= 6
                }
                val pattern = when (kind) {
                    1 -> 1 shl reader.read(2)
                    2 -> if (reader.readFlag()) 12 else 3
                    3 -> reader.read(2).let { if (it == 0) 5 else if (it == 1) 6 else if (it == 2) 9 else 10 }
                    4 -> 15 xor (8 shr reader.read(2))
                    5 -> 15
                    else -> 0
                }
                patterns[part] = patterns[part] or (pattern shl (group * 4))
                if (chroma and 1 != 0) patterns[1] = patterns[1] or readChromaPattern(reader, group)
                if (chroma and 2 != 0) patterns[2] = patterns[2] or readChromaPattern(reader, group)
            }
        }
    }

    /** Reads four bits of which the given number is set. */
    private fun readChoice(reader: JpegXrBitReader, count: Int): Int = when (count) {
        0 -> 0
        1 -> 1 shl reader.read(2)
        2 -> when (reader.read(2)) {
            0 -> 3
            1 -> 5
            2 -> if (reader.readFlag()) 9 else 6
            else -> if (reader.readFlag()) 12 else 10
        }
        3 -> 15 xor (1 shl reader.read(2))
        else -> 15
    }

    private fun readChromaPattern(reader: JpegXrBitReader, group: Int): Int {
        if (layout == JpegXrLayout.Yuv444) return readChoice(reader, readSymbol(reader, codes[CHROMA_GROUPS]) + 1) shl (group * 4)
        if (layout == JpegXrLayout.Yuv420) return 1 shl group
        // One of two blocks that lie below each other, or both. The groups 0 and 1 are the upper half, 2 and 3 the lower one.
        val blocks = if (reader.readFlag()) 1 else if (reader.readFlag()) 4 else 5
        return blocks shl ((group and 1) + (group and 2) * 2)
    }

    /** Turns the differences into the patterns: how much the blocks change decides whether they are compared with their neighbors. */
    private fun predictPatterns(x: Int) {
        var here = x * channels * KNOWN + KNOWN_PATTERN
        for (channel in 0 until channels) {
            val kind = if (channel == 0) 0 else 1
            var pattern = patterns[channel]
            // Number of blocks that count as one.
            val weight = if (channel < fullChannels) 1 else if (layout == JpegXrLayout.Yuv420) 4 else 2
            if (patternState[kind] == 0) {
                // The bit of the neighbor at the left or of the one above.
                pattern = pattern xor if (x > 0) (current[here - channels * KNOWN] shr (if (weight == 1) 5 else 1)) and 1
                else if (isFirstRow) 1 else (above[here] shr (if (weight == 1) 10 else if (weight == 4) 2 else 6)) and 1
                pattern = pattern xor (2 and (pattern shl 1))
                if (weight == 1) {
                    pattern = pattern xor (0x10 and (pattern shl 3))
                    pattern = pattern xor (0x20 and (pattern shl 1))
                    pattern = pattern xor ((pattern and 0x33) shl 2)
                    pattern = pattern xor ((pattern and 0xCC) shl 6)
                    pattern = pattern xor ((pattern and 0x3300) shl 2)
                } else {
                    pattern = pattern xor ((pattern and 3) shl 2)
                    if (weight == 2) {
                        pattern = pattern xor ((pattern and 0xC) shl 2)
                        pattern = pattern xor ((pattern and 0x30) shl 2)
                    }
                }
            } else if (patternState[kind] == 2) pattern = pattern xor (0xFFFF shr (16 - 16 / weight))
            patterns[channel] = pattern
            here += KNOWN

            val count = (pattern and 0xFFFF).countOneBits() * weight
            ones[kind] = (ones[kind] + count - USUAL_PATTERN).coerceIn(-16, 15)
            zeros[kind] = (zeros[kind] + 16 - count - USUAL_PATTERN).coerceIn(-16, 15)
            patternState[kind] = if (ones[kind] < 0) (if (ones[kind] < zeros[kind]) 1 else 2) else if (zeros[kind] < 0) 2 else 0
        }
    }

    /** Adds what the neighbors tell about the DC and about some low frequencies. */
    private fun predictLow(x: Int, lowSet: Int) {
        var here = x * channels * KNOWN
        var left = here - channels * KNOWN
        val from = if (x == 0) (if (isFirstRow) 3 else 1) else if (isFirstRow) 0 else findDirection(here, left)
        val lowFromAbove = from == 1 && lowSet == setsAbove[x]
        val lowFromLeft = from == 0 && lowSet == setsCurrent[x - 1]

        for (channel in 0 until channels) {
            val at = channel * 16
            val isSmall = channel >= fullChannels
            when (from) {
                0 -> low[at] += current[left]
                1 -> low[at] += above[here]
                2 -> low[at] += (current[left] + above[here] + (if (isSmall) 1 else 0)) shr 1
            }

            if (!isSmall) {
                if (lowFromAbove) {
                    low[at + 4] += above[here + 4]
                    low[at + 8] += above[here + 5]
                    low[at + 12] += above[here + 6]
                } else if (lowFromLeft) {
                    low[at + 1] += current[left + 1]
                    low[at + 2] += current[left + 2]
                    low[at + 3] += current[left + 3]
                }
            } else if (layout == JpegXrLayout.Yuv420) {
                if (lowFromAbove) low[at + 2] += above[here + 2] else if (lowFromLeft) low[at + 1] += current[left + 1]
            } else if (lowFromLeft) {
                low[at + 4] += current[left + 5]
                low[at + 1] += current[left + 1]
                low[at + 5] += current[left + 3]
            } else if (from == 1) {
                if (lowFromAbove) {
                    low[at + 4] += above[here + 5]
                    low[at + 2] += above[here + 4]
                }
                low[at + 6] += low[at + 2]
            }
            here += KNOWN
            left += KNOWN
        }
    }

    /** Compares the DC values around the macroblock. 0: the one at the left fits, 1: the one above, 2: both. */
    private fun findDirection(here: Int, left: Int): Int {
        var horizontal = distance(above[left], current[left])
        var vertical = distance(above[left], above[here])
        if (layout != JpegXrLayout.Gray && layout != JpegXrLayout.Separate) {
            val scale = if (layout == JpegXrLayout.Yuv420) 8 else if (layout == JpegXrLayout.Yuv422) 4 else 2
            horizontal *= scale
            vertical *= scale
            for (at in KNOWN..KNOWN * 2 step KNOWN) {
                horizontal += distance(above[left + at], current[left + at])
                vertical += distance(above[left + at], above[here + at])
            }
        }
        return weigh(horizontal, vertical)
    }

    private fun distance(a: Int, b: Int): Int = abs(a - b)

    /** Tells from the low frequencies whether the high ones resemble those of the block at the left (0), above (1) or none (2). */
    private fun findHighDirection(): Int {
        var horizontal = abs(low[1]) + abs(low[2]) + abs(low[3])
        var vertical = abs(low[4]) + abs(low[8]) + abs(low[12])
        if (layout != JpegXrLayout.Gray && layout != JpegXrLayout.Separate) for (start in 16..32 step 16) {
            horizontal += abs(low[start + 1])
            vertical += abs(low[start + (if (planes.hasSmallChroma) 2 else 4)])
            if (layout != JpegXrLayout.Yuv422) continue
            horizontal += abs(low[start + 5])
            vertical += abs(low[start + 6])
        }
        return weigh(horizontal, vertical)
    }

    private fun weigh(horizontal: Int, vertical: Int): Int = if (horizontal * 4 < vertical) 1 else if (vertical * 4 < horizontal) 0 else 2

    /** Writes the DC and the low frequencies in their real size. */
    private fun scale(targets: Array<IntArray>, starts: IntArray, first: Int, lowSet: Int) {
        for (channel in 0 until channels) {
            val target = targets[first + channel]
            val start = starts[first + channel]
            target[start] = low[channel * 16] * dcSteps.steps[channel]
            if (!hasLow) continue
            val step = lowSteps.steps[lowSet * channels + channel]
            val places = if (channel < fullChannels) JpegXrTables.lowPlaces else if (layout == JpegXrLayout.Yuv420) JpegXrTables.lowPlaces420 else JpegXrTables.lowPlaces422
            for (i in 1 until places.size) target[start + places[i]] = low[channel * 16 + i] * step
        }
    }

    /** Adds three high frequencies of the neighbor to each block. Only blocks inside of the macroblock are neighbors. */
    private fun predictHigh(targets: Array<IntArray>, starts: IntArray, first: Int, direction: Int) {
        if (direction == 2) return
        for (channel in 0 until channels) {
            val isSmall = channel >= fullChannels
            val column = if (isSmall && layout == JpegXrLayout.Yuv420) 32 else 64
            val size = if (isSmall) 2 * column else 4 * column
            val values = targets[first + channel]
            val start = starts[first + channel]
            if (direction == 1) {
                for (at in 16 until size step 16) {
                    if (at and (column - 1) == 0) continue
                    val to = start + at
                    values[to + 2] += values[to - 16 + 2]
                    values[to + 10] += values[to - 16 + 10]
                    values[to + 9] += values[to - 16 + 9]
                }
            } else for (at in column until size step 16) {
                val to = start + at
                values[to + 1] += values[to - column + 1]
                values[to + 5] += values[to - column + 5]
                values[to + 6] += values[to - column + 6]
            }
        }
    }

    private fun remember(x: Int, lowSet: Int) {
        setsCurrent[x] = lowSet
        for (channel in 0 until channels) {
            val at = channel * 16
            val to = (x * channels + channel) * KNOWN
            current[to] = low[at]
            current[to + 1] = low[at + 1]
            current[to + 2] = low[at + 2]
            current[to + KNOWN_PATTERN] = patterns[channel]
            if (channel < fullChannels) {
                current[to + 3] = low[at + 3]
                current[to + 4] = low[at + 4]
                current[to + 5] = low[at + 8]
                current[to + 6] = low[at + 12]
            } else {
                current[to + 3] = low[at + 5]
                current[to + 4] = low[at + 6]
                current[to + 5] = low[at + 4]
            }
        }
    }

    private companion object {
        // Numbers of the adaptive codes. The high frequencies use the same eight kinds as the low ones, but with codes of their own.
        const val CHROMA_GROUPS = 1
        const val DC_PATTERN = 2
        const val DC_LEVEL = 3
        const val LOW_CODES = 5
        const val HIGH_CODES = 13
        const val CHROMA_CODES = 3
        const val LEVEL_CODES = 6
        const val CODE_COUNT = 21

        /** Number of symbols of each adaptive code. */
        val SYMBOLS = intArrayOf(5, 4, 8, 7, 7, 12, 6, 6, 12, 6, 6, 7, 7, 12, 6, 6, 12, 6, 6, 7, 7)

        // What the next macroblocks need to know about a macroblock: DC, three low frequencies of the first line, three of the first column, pattern of the blocks.
        const val KNOWN = 8
        const val KNOWN_PATTERN = 7

        /** Number of blocks with high frequencies that changes nothing. */
        const val USUAL_PATTERN = 3

        fun codesFor(symbols: Int): JpegXrCodes = when (symbols) {
            4 -> JpegXrTables.codes4
            5 -> JpegXrTables.codes5
            6 -> JpegXrTables.codes6
            7 -> JpegXrTables.codes7
            8 -> JpegXrTables.codes8
            else -> JpegXrTables.codes12
        }
    }
}

/** Number of the lowest bits that a band stores without a code, one for luma and one for the other planes. It follows the number of coefficients. */
internal class JpegXrPlainBits(private val band: Int) {
    val count = IntArray(2)
    private val state = IntArray(2)

    fun reset(start: Int) {
        count.fill(start)
        state.fill(0)
    }

    fun update(layout: JpegXrLayout, channels: Int, found: IntArray) {
        update(0, found[0] * LUMA_WEIGHTS[band])
        when (layout) {
            JpegXrLayout.Gray -> return
            JpegXrLayout.Yuv420 -> update(1, found[1] * WEIGHTS_420[band])
            JpegXrLayout.Yuv422 -> update(1, found[1] * WEIGHTS_422[band])
            else -> update(1, (found[1] * WEIGHTS[band][channels - 1]) shr (if (band == 2) 4 else 0))
        }
    }

    private fun update(kind: Int, mean: Int) {
        val change = (mean - USUAL) shr 2
        if (change <= -8) {
            state[kind] += maxOf(change + 4, -16)
            if (state[kind] >= -LIMIT) return
            state[kind] = if (count[kind] == 0) -LIMIT else 0
            if (count[kind] > 0) count[kind]--
        } else if (change >= 8) {
            state[kind] += minOf(change - 4, 15)
            if (state[kind] <= LIMIT) return
            state[kind] = if (count[kind] >= 15) LIMIT else 0
            if (count[kind] < 15) count[kind]++
        }
    }

    private companion object {
        const val USUAL = 70
        const val LIMIT = 8
        val LUMA_WEIGHTS = intArrayOf(240, 12, 1)
        val WEIGHTS_420 = intArrayOf(120, 37, 2)
        val WEIGHTS_422 = intArrayOf(120, 18, 1)

        /** For each band one weight for every number of channels. */
        val WEIGHTS = arrayOf(
            intArrayOf(0, 240, 120, 80, 60, 48, 40, 34, 30, 27, 24, 22, 20, 18, 17, 16),
            intArrayOf(0, 12, 6, 4, 3, 2, 2, 2, 2, 1, 1, 1, 1, 1, 1, 1),
            intArrayOf(0, 16, 8, 5, 4, 3, 3, 2, 2, 2, 2, 1, 1, 1, 1, 1),
        )
    }
}
