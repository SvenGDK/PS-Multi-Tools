import Foundation

/// Numbers of the decoder in memory of its own. Access needs no checks in the finished app, but the tests without optimization check every index.
typealias JpegXrValues = UnsafeMutableBufferPointer<Int32>

extension JpegXrValues {
    /// New memory full of zeros. The owner has to give it back with ``giveBack()``.
    static func zeros(_ count: Int) -> JpegXrValues { separateMemory(0, count) }

    func giveBack() { UnsafeMutableRawPointer(baseAddress!).deallocate() }
}

/// New memory full of a value. The processors exchange memory in pieces of up to 128 bytes, and two threads that write into the same piece have to wait for each other.
/// Every thread has its own memory here, so each allocation gets whole pieces.
private func separateMemory<T>(_ value: T, _ count: Int) -> UnsafeMutableBufferPointer<T> {
    let pieces = (count * MemoryLayout<T>.stride + 127) / 128
    let memory = UnsafeMutableRawPointer.allocate(byteCount: max(pieces, 1) * 128, alignment: 128)
    return UnsafeMutableBufferPointer(start: memory.initializeMemory(as: T.self, repeating: value, count: count), count: count)
}

/// One number for luma and one for the other planes.
struct JpegXrPair {
    private var luma: Int32
    private var others: Int32

    init(_ value: Int32) {
        luma = value
        others = value
    }

    subscript(_ kind: Int) -> Int32 {
        get { kind == 0 ? luma : others }
        set { if kind == 0 { luma = newValue } else { others = newValue } }
    }
}

/// The packets of a tile: one reader for everything, or one for each frequency band.
struct JpegXrReaders {
    let dc: JpegXrBitReader
    let low: JpegXrBitReader?
    let high: JpegXrBitReader?
    let plain: JpegXrBitReader?
}

/// Reads the coefficients of the macroblocks in one tile column. The colors and a transparency that is stored between them have one object each.
final class JpegXrTile {
    // Numbers of the adaptive codes. The high frequencies use the same eight kinds as the low ones, but with codes of their own.
    private static let groupCode = 0
    private static let chromaGroups = 1
    private static let dcPattern = 2
    private static let dcLevel = 3
    private static let lowCodes = 5
    private static let highCodes = 13
    private static let patternCode = 21
    private static let chromaCodes = 3
    private static let levelCodes = 6

    /// Number of symbols of each adaptive code. The last one, for the patterns, depends on the planes.
    private static let symbols = [5, 4, 8, 7, 7, 12, 6, 6, 12, 6, 6, 7, 7, 12, 6, 6, 12, 6, 6, 7, 7]

    // What the next macroblocks need to know about a macroblock: DC, three low frequencies of the first line, three of the first column, pattern of the blocks.
    private static let known = 8
    private static let knownPattern = 7

    /// Number of blocks with high frequencies that changes nothing.
    private static let usualPattern: Int32 = 3

    private let planes: JpegXrPlanes
    private let width: Int
    private let layout: JpegXrLayout
    private let channels: Int
    private let fullChannels: Int

    /// The planes are luma and two chroma planes, which share some of their codes.
    private let hasSharedChroma: Bool
    private let hasLow: Bool
    private let hasHigh: Bool

    private let codes: UnsafeMutableBufferPointer<JpegXrAdaptiveCode>
    private let runs = JpegXrTables.runs.baseAddress!
    private let runBits = JpegXrTables.runBits
    private let levelStart = JpegXrTables.levelStart.baseAddress!
    private let levelBits = JpegXrTables.levelBits.baseAddress!
    private let plainOrder = JpegXrTables.plainOrder.baseAddress!
    private var dcBits = JpegXrPlainBits(band: 0)
    private var lowBits = JpegXrPlainBits(band: 1)
    private var highBits = JpegXrPlainBits(band: 2)

    // Order of the coefficients: the number of uses above the lowest byte, the position in the lowest byte.
    private let lowScan = JpegXrValues.zeros(16)
    private let chromaScan = JpegXrValues.zeros(16)
    private let horizontalScan = JpegXrValues.zeros(16)
    private let verticalScan = JpegXrValues.zeros(16)

    private let low: JpegXrValues
    private let patterns: JpegXrValues
    private var ones = JpegXrPair(0)
    private var zeros = JpegXrPair(0)
    private var patternState = JpegXrPair(0)
    private var allLowCount = 0
    private var noLowCount = 0

    private var above: JpegXrValues
    private var current: JpegXrValues
    private var setsAbove: [Int]
    private var setsCurrent: [Int]
    private var dcSteps: JpegXrQuantizers
    private var lowSteps: JpegXrQuantizers
    private var highSteps: JpegXrQuantizers

    private var readers: JpegXrReaders!
    private var trimmedBits = 0
    private var isFirstRow = true

    /// - Parameters:
    ///   - withLow: False when the low frequencies are not needed and have a packet of their own.
    ///   - withHigh: The same for the high frequencies.
    init(planes: JpegXrPlanes, width: Int, withLow: Bool, withHigh: Bool) {
        self.planes = planes
        self.width = width
        layout = planes.layout
        channels = planes.channels
        fullChannels = planes.hasSmallChroma ? 1 : channels
        hasSharedChroma = layout == .yuv420 || layout == .yuv422 || layout == .yuv444
        hasLow = withLow && planes.bands != .onlyDc
        hasHigh = withHigh && (planes.bands == .all || planes.bands == .noPlainBits)

        codes = separateMemory(JpegXrAdaptiveCode(codes: JpegXrTables.codes5), Self.symbols.count + 1)
        for (i, symbols) in (Self.symbols + [hasSharedChroma ? 9 : 5]).enumerated() { codes[i] = JpegXrAdaptiveCode(codes: Self.codesFor(symbols)) }
        low = .zeros(channels * 16)
        patterns = .zeros(channels)
        above = .zeros(width * channels * Self.known)
        current = .zeros(width * channels * Self.known)
        setsAbove = [Int](repeating: 0, count: width)
        setsCurrent = setsAbove
        dcSteps = JpegXrQuantizers(channels: channels)
        lowSteps = dcSteps
        highSteps = dcSteps
    }

    deinit {
        for memory in [lowScan, chromaScan, horizontalScan, verticalScan, low, patterns, above, current] { memory.giveBack() }
        UnsafeMutableRawPointer(codes.baseAddress!).deallocate()
    }

    private static func codesFor(_ symbols: Int) -> JpegXrCodes {
        switch symbols {
        case 4: JpegXrTables.codes4
        case 5: JpegXrTables.codes5
        case 6: JpegXrTables.codes6
        case 7: JpegXrTables.codes7
        case 8: JpegXrTables.codes8
        case 9: JpegXrTables.codes9
        default: JpegXrTables.codes12
        }
    }

    /// Size of a step of the high frequencies of the first channel, the old filter needs it. Without this band it is a fixed value like in the decoder of Windows.
    func highStep(_ set: Int) -> Int32 { hasHigh ? highSteps.steps[set * channels] : 1255 }

    /// Starts with a new tile, everything that was learned is forgotten.
    /// - Parameter trimmed: Number of the lowest bits that are not in the file.
    func start(_ packets: JpegXrReaders, _ trimmed: Int) {
        readers = packets
        trimmedBits = trimmed
        isFirstRow = true
        for i in codes.indices { codes[i].reset() }
        for i in 0..<16 {
            lowScan[i] = JpegXrTables.lowScan[i]
            horizontalScan[i] = JpegXrTables.horizontalScan[i]
            verticalScan[i] = JpegXrTables.verticalScan[i]
        }
        dcBits.reset(8)
        lowBits.reset(4)
        highBits.reset(0)
        allLowCount = 1
        noLowCount = 1
        ones = JpegXrPair(-4)
        zeros = JpegXrPair(4)
        patternState = JpegXrPair(0)
    }

    /// Reads the steps at the start of a tile. The colors and the transparency take turns, so there is one function for each band.
    func readDcSteps() {
        if let steps = planes.dc { dcSteps.copyFrom(steps) } else { dcSteps.readSet(readers.dc, 0, planes.isScaled, true) }
    }

    func readLowSteps() {
        guard hasLow, let reader = readers.low else { return }
        if let steps = planes.low { lowSteps.copyFrom(steps) }
        else if reader.readFlag() { lowSteps.copyFrom(dcSteps) }
        else { lowSteps.readSets(reader, planes.isScaled, true) }
    }

    func readHighSteps() {
        guard hasHigh, let reader = readers.high else { return }
        if let steps = planes.high { highSteps.copyFrom(steps) }
        else if reader.readFlag() { highSteps.copyFrom(lowSteps) }
        else { highSteps.readSets(reader, planes.isScaled, false) }
    }

    /// Call this after each line of macroblocks.
    func endRow() throws {
        swap(&above, &current)
        swap(&setsAbove, &setsCurrent)
        isFirstRow = false
        if readers.dc.isPastEnd || readers.low?.isPastEnd == true || readers.high?.isPastEnd == true { throw incompletePicture() }
    }

    /// Reads the next macroblock and writes its coefficients into the planes, which must be zero there.
    /// - Parameters:
    ///   - x: Number of the macroblock in the tile, all of them have to be read one after the other.
    ///   - starts: Place of the macroblock in each plane, the first one belongs to the plane `first`.
    /// - Returns: The set of steps of the high frequencies.
    func read(_ x: Int, _ targets: [JpegXrValues], _ starts: [Int], _ first: Int) throws -> Int {
        // The codes adapt at every 16th macroblock and at the end of the line.
        let isStart = x & 15 == 0
        let adapts = isStart || x == width - 1
        let reader = readers.dc
        var lowSet = hasLow && readers.low === reader ? try readSet(reader, lowSteps) : 0
        var highSet = hasHigh && readers.high === reader ? try readSet(reader, highSteps) : 0
        readDc(adapts)
        if hasLow, let lowReader = readers.low {
            if lowReader !== reader { lowSet = try readSet(lowReader, lowSteps) }
            try readLow(lowReader, isStart, adapts)
        }
        predictLow(x, lowSet)
        scale(targets, starts, first, lowSet)
        if hasHigh, let highReader = readers.high {
            if highReader !== reader { highSet = try readSet(highReader, highSteps) }
            if highSteps.indexBits == 0 && highSteps.sets > 1 { highSet = lowSet }
            let direction = findHighDirection()
            try readHigh(highReader, x, targets, starts, first, highSet, direction == 1 ? verticalScan : horizontalScan, isStart, adapts)
            predictHigh(targets, starts, first, direction)
        }
        remember(x, lowSet)
        return highSet
    }

    private func readSet(_ reader: JpegXrBitReader, _ steps: JpegXrQuantizers) throws -> Int {
        let set = steps.indexBits > 0 && reader.readFlag() ? reader.read(steps.indexBits) + 1 : 0
        if set >= steps.sets { throw damagedPicture() }
        return set
    }

    private func readSymbol(_ reader: JpegXrBitReader, _ code: Int) -> Int {
        var state = reader.state
        state.refill(reader.data)
        let entry = codes[code].lookup[Int(state.bits &>> 56)]
        state.skip(Int(entry & 255))
        reader.state = state
        codes[code].balance &+= (entry &<< 8) &>> 24
        return Int(entry >> 8 & 255)
    }

    private func readDc(_ adapts: Bool) {
        let reader = readers.dc
        for i in low.indices { low[i] = 0 }
        var found = JpegXrPair(0)
        if hasSharedChroma {
            let pattern = readSymbol(reader, Self.dcPattern)
            low[0] = readDcValue(reader, pattern & 4 != 0, 0, Self.dcLevel, &found)
            low[16] = readDcValue(reader, pattern & 2 != 0, 1, Self.dcLevel + 1, &found)
            low[32] = readDcValue(reader, pattern & 1 != 0, 1, Self.dcLevel + 1, &found)
        } else {
            for channel in 0..<channels { low[channel * 16] = readDcValue(reader, reader.readFlag(), channel == 0 ? 0 : 1, Self.dcLevel, &found) }
        }
        dcBits.update(layout, channels, found)

        if !adapts { return }
        codes[Self.dcLevel].adapt()
        codes[Self.dcLevel + 1].adapt()
    }

    private func readDcValue(_ reader: JpegXrBitReader, _ isLarge: Bool, _ kind: Int, _ code: Int, _ found: inout JpegXrPair) -> Int32 {
        var value: Int32 = 0
        let count = dcBits.count[kind]
        if isLarge {
            let symbol = readSymbol(reader, code)
            value = (symbol < 6 ? levelStart[symbol] + Int32(reader.read(Int(levelBits[symbol]))) : readLargeLevel(reader)) - 1
            found[kind] += 1
        }
        value = value &<< count | Int32(truncatingIfNeeded: reader.read(Int(count)))
        return value != 0 && reader.readFlag() ? 0 &- value : value
    }

    private func readLargeLevel(_ reader: JpegXrBitReader) -> Int32 {
        var count = reader.read(4) + 4
        if count == 19 {
            count += reader.read(2)
            if count == 22 { count += reader.read(3) }
        }
        return Int32(2 + 1 << count + reader.read(count))
    }

    private func readLow(_ reader: JpegXrBitReader, _ isStart: Bool, _ adapts: Bool) throws {
        if isStart {
            Self.resetUses(lowScan)
            if planes.hasSmallChroma {
                // The order of the small chroma planes never changes: the numbers of uses are far apart.
                let order = layout == .yuv420 ? JpegXrTables.lowScan420 : JpegXrTables.lowScan422
                for i in 0..<16 { chromaScan[i] = Int32(16 - i) << 16 | order[i] }
            }
        }
        let parts = planes.hasSmallChroma ? 2 : channels
        var pattern = 0
        if hasSharedChroma { pattern = readLowPattern(reader, parts) } else { for channel in 0..<channels { pattern |= reader.read(1) << channel } }

        var found = JpegXrPair(0)
        let values = low.baseAddress!
        for part in 0..<parts {
            let kind = part == 0 ? 0 : 1
            let count = Int(lowBits.count[kind])
            let hasValues = pattern >> part & 1 != 0
            if part == 0 || !planes.hasSmallChroma {
                if hasValues { found[kind] += try readBlock(reader, values + part * 16, 1, 1, lowScan.baseAddress!, Self.lowCodes + kind * Self.chromaCodes) }
                if count > 0 { for i in 1..<16 { addPlainBits(reader, part * 16 + i, count) } }
                continue
            }

            // The low frequencies of both small chroma planes take turns. The number of free places behind them belongs to the code, so they end at place 15.
            let perChannel = layout == .yuv420 ? 4 : 8
            if hasValues { found[kind] += try readBlock(reader, values + 16, 1, 18 - 2 * perChannel, chromaScan.baseAddress!, Self.lowCodes + Self.chromaCodes) }
            if count > 0 {
                for i in 1..<perChannel {
                    addPlainBits(reader, 16 + i, count)
                    addPlainBits(reader, 32 + i, count)
                }
            }
        }
        lowBits.update(layout, channels, found)
        if adapts { for i in Self.lowCodes..<Self.highCodes { codes[i].adapt() } }
    }

    /// Tells which planes have low frequencies with a code, one bit for each. Both small chroma planes count as one.
    private func readLowPattern(_ reader: JpegXrBitReader, _ parts: Int) -> Int {
        let all = 1 << parts - 1
        var pattern = 0
        if noLowCount <= 0 || allLowCount < 0 {
            if reader.readFlag() {
                let more = reader.read(parts - 1)
                pattern = more == 0 ? 1 : more * 2 + reader.read(1)
            }
            if allLowCount < noLowCount { pattern = all - pattern }
        } else {
            pattern = reader.read(parts)
        }
        allLowCount = min(max(allLowCount + (pattern == all ? -3 : 1), -8), 7)
        noLowCount = min(max(noLowCount + (pattern == 0 ? -3 : 1), -8), 7)
        return pattern
    }

    private func addPlainBits(_ reader: JpegXrBitReader, _ place: Int, _ count: Int) {
        let value = low[place]
        let more = Int32(truncatingIfNeeded: reader.read(count))
        let shifted = value &<< Int32(truncatingIfNeeded: count)
        low[place] = value > 0 ? shifted &+ more : value < 0 ? shifted &- more : more != 0 && reader.readFlag() ? 0 &- more : more
    }

    private static func resetUses(_ scan: JpegXrValues) {
        // The first place never moves. The others start with an advantage that shrinks with their number.
        scan[0] = 0x7FFF << 8 | scan[0] & 255
        for i in 1..<16 { scan[i] = Int32(34 - 2 * i) << 8 | scan[i] & 255 }
    }

    /// Reads the coefficients of a block that are not zero and counts them. It works on copies of the state of the reader, most of the time is spent here.
    /// - Parameters:
    ///   - step: Size of a step, it is multiplied with each value.
    ///   - firstPosition: The first place that can have a value.
    ///   - scan: Order of the places, it follows the picture.
    ///   - firstCode: The code for the first symbol, two others and the ones for the levels follow it.
    private func readBlock(
        _ reader: JpegXrBitReader, _ target: UnsafeMutablePointer<Int32>, _ step: Int32, _ firstPosition: Int, _ scan: UnsafeMutablePointer<Int32>, _ firstCode: Int
    ) throws -> Int32 {
        let data = reader.data
        var state = reader.state
        state.refill(data)
        let firstCodes = codes.baseAddress! + firstCode
        let levels = codes.baseAddress! + (firstCode < Self.highCodes ? Self.lowCodes : Self.highCodes) + Self.levelCodes
        var position = firstPosition

        // Bits of the first symbol: 1 no zeros before the coefficient, 2 the level is 2 or more. The rest tells what follows: 0 nothing, odd the next place, even a run
        // of zeros.
        var entry = firstCodes.pointee.lookup[Int(state.bits &>> 56)]
        var symbol = Int(entry >> 8 & 255)
        state.skip(Int(entry & 255))
        firstCodes.pointee.balance &+= (entry &<< 8) &>> 24
        firstCodes.pointee.secondBalance &+= entry &>> 24
        var next = symbol >> 2
        var context = symbol & next & 1
        var number: Int32 = 0
        var hasRun = symbol & 1 == 0
        var isLarge = symbol & 2 != 0

        while true {
            let sign = Int32(truncatingIfNeeded: Int64(bitPattern: state.bits) &>> 63)
            var value = (step ^ sign) &- sign
            state.skip(1)
            if isLarge {
                let code = levels + context
                entry = code.pointee.lookup[Int(state.bits &>> 56)]
                symbol = Int(entry >> 8 & 255)
                state.skip(Int(entry & 255))
                code.pointee.balance &+= (entry &<< 8) &>> 24
                if symbol < 6 {
                    let more = Int(levelBits[symbol])
                    let added = (state.bits &>> 1) &>> UInt64(truncatingIfNeeded: 63 - more)
                    value = value &* (levelStart[symbol] &+ Int32(truncatingIfNeeded: added))
                    state.skip(more)
                } else {
                    reader.state = state
                    value = value &* readLargeLevel(reader)
                    state = reader.state
                    state.refill(data)
                }
            }
            if hasRun {
                // Only the first run is stored behind its coefficient.
                entry = runs[(15 - position) &<< runBits | Int(state.bits &>> UInt64(truncatingIfNeeded: 64 - runBits))]
                state.skip(Int(entry & 255))
                position += Int(entry >> 8)
                if position > 15 { throw damagedPicture() }
                hasRun = false
            }

            entry = scan[position] &+ 256
            target[Int(entry & 255)] = value
            let before = scan[position - 1]
            if entry > before | 255 {
                scan[position] = before
                scan[position - 1] = entry
            } else {
                scan[position] = entry
            }
            position += 1
            number += 1
            if next == 0 { break }

            // The rest of the loop needs up to 24 bits, large levels fill up on their own.
            if state.count < 24 { state.refill(data) }
            if position > 15 { throw damagedPicture() }
            if next & 1 == 0 {
                entry = runs[(15 - position) &<< runBits | Int(state.bits &>> UInt64(truncatingIfNeeded: 64 - runBits))]
                state.skip(Int(entry & 255))
                position += Int(entry >> 8)
                if position > 15 { throw damagedPicture() }
            }
            if position < 14 {
                let code = firstCodes + 1 + context
                entry = code.pointee.lookup[Int(state.bits &>> 56)]
                symbol = Int(entry >> 8 & 255)
                state.skip(Int(entry & 255))
                code.pointee.balance &+= (entry &<< 8) &>> 24
                code.pointee.secondBalance &+= entry &>> 24
            } else if position == 14 {
                // Only one more place is left: 0 nothing follows, 10 the last place follows, 11 this level is large and one more bit tells whether the last place
                // follows.
                let length = state.bits &>> 63 == 0 ? 1 : state.bits & 1 << 62 == 0 ? 2 : 3
                symbol = length == 1 ? 0 : length == 2 ? 2 : 1 + Int(state.bits &>> 60 & 2)
                state.skip(length)
            } else {
                symbol = Int(state.bits &>> 63)
                state.skip(1)
            }
            next = symbol >> 1
            context &= next
            isLarge = symbol & 1 != 0
        }
        reader.state = state
        return number
    }

    /// Reads the lowest bits of all coefficients of a block, they are stored without a code.
    private func readPlainBits(_ reader: JpegXrBitReader, _ target: UnsafeMutablePointer<Int32>, _ step: Int32, _ length: Int) {
        let data = reader.data
        var state = reader.state
        for i in 0..<15 {
            if state.count <= length { state.refill(data) }
            let at = plainOrder[i]
            let value = target[at]
            let more = Int32(truncatingIfNeeded: state.bits &>> UInt64(truncatingIfNeeded: 64 - length))
            state.skip(length)
            if value > 0 { target[at] = value &+ more &* step }
            else if value < 0 { target[at] = value &- more &* step }
            else if more != 0 {
                // Only coefficients that were zero have a sign here.
                let sign = Int32(truncatingIfNeeded: Int64(bitPattern: state.bits) &>> 63)
                state.skip(1)
                target[at] = ((more ^ sign) &- sign) &* step
            }
        }
        reader.state = state
    }

    private func readHigh(
        _ reader: JpegXrBitReader, _ x: Int, _ targets: [JpegXrValues], _ starts: [Int], _ first: Int, _ highSet: Int, _ scan: JpegXrValues, _ isStart: Bool,
        _ adapts: Bool
    ) throws {
        if isStart {
            Self.resetUses(horizontalScan)
            Self.resetUses(verticalScan)
        }
        readPatterns(reader)
        predictPatterns(x)

        let plainReader = readers.plain
        var found = JpegXrPair(0)
        for channel in 0..<channels {
            let kind = channel == 0 ? 0 : 1
            let count = highBits.count[kind]
            let plain = plainReader == nil ? 0 : Int(count) - trimmedBits
            let step = highSteps.steps[highSet * channels + channel]
            let target = targets[first + channel].baseAddress! + starts[first + channel]
            let trimmedStep = step &<< Int32(truncatingIfNeeded: trimmedBits)
            var pattern = patterns[channel]
            let firstCode = Self.highCodes + kind * Self.chromaCodes
            for block in channel < fullChannels ? JpegXrTables.blocks : layout == .yuv420 ? JpegXrTables.blocks420 : JpegXrTables.blocks422 {
                if pattern & 1 != 0 { found[kind] += try readBlock(reader, target + block, step &<< count, 1, scan.baseAddress!, firstCode) }
                pattern >>= 1
                if plain > 0, let plainReader { readPlainBits(plainReader, target + block, trimmedStep, plain) }
            }
        }
        highBits.update(layout, channels, found)

        if !adapts { return }
        codes[Self.patternCode].adapt()
        codes[Self.groupCode].adapt()
        for i in Self.highCodes..<Self.patternCode { codes[i].adapt() }
    }

    /// Reads which blocks have high frequencies with a code. The bits still have to be compared with the neighbors.
    private func readPatterns(_ reader: JpegXrBitReader) {
        for i in patterns.indices { patterns[i] = 0 }
        for part in 0..<(hasSharedChroma ? 1 : channels) {
            let groups = readChoice(reader, readSymbol(reader, Self.groupCode))
            for group in 0..<4 {
                if groups & 1 << group == 0 { continue }
                var kind = readSymbol(reader, Self.patternCode) + 1
                var chroma = 0
                if kind >= 6 {
                    chroma = reader.readFlag() ? 1 : reader.readFlag() ? 2 : 3
                    if kind == 9 { kind += reader.readFlag() ? 0 : reader.readFlag() ? 1 : 2 }
                    kind -= 6
                }
                let pattern = switch kind {
                case 1: 1 << reader.read(2)
                case 2: reader.readFlag() ? 12 : 3
                case 3: 0xA965 >> (reader.read(2) * 4) & 15 // Two blocks that are no pair: 5, 6, 9 or 10.
                case 4: 15 ^ 8 >> reader.read(2)
                case 5: 15
                default: 0
                }
                patterns[part] |= Int32(pattern << (group * 4))
                if chroma & 1 != 0 { patterns[1] |= readChromaPattern(reader, group) }
                if chroma & 2 != 0 { patterns[2] |= readChromaPattern(reader, group) }
            }
        }
    }

    /// Reads four bits of which the given number is set.
    private func readChoice(_ reader: JpegXrBitReader, _ count: Int) -> Int {
        switch count {
        case 0: return 0
        case 1: return 1 << reader.read(2)
        case 2:
            switch reader.read(2) {
            case 0: return 3
            case 1: return 5
            case 2: return reader.readFlag() ? 9 : 6
            default: return reader.readFlag() ? 12 : 10
            }
        case 3: return 15 ^ 1 << reader.read(2)
        default: return 15
        }
    }

    private func readChromaPattern(_ reader: JpegXrBitReader, _ group: Int) -> Int32 {
        if layout == .yuv444 { return Int32(readChoice(reader, readSymbol(reader, Self.chromaGroups) + 1) << (group * 4)) }
        if layout == .yuv420 { return 1 << group }
        // One of two blocks that lie below each other, or both. The groups 0 and 1 are the upper half, 2 and 3 the lower one.
        let blocks: Int32 = reader.readFlag() ? 1 : reader.readFlag() ? 4 : 5
        return blocks << (group & 1 + (group & 2) * 2)
    }

    /// Turns the differences into the patterns: how much the blocks change decides whether they are compared with their neighbors.
    private func predictPatterns(_ x: Int) {
        let above = above
        let current = current
        var ones = ones
        var zeros = zeros
        var patternState = patternState
        var here = x * channels * Self.known + Self.knownPattern
        for channel in 0..<channels {
            let kind = channel == 0 ? 0 : 1
            var pattern = patterns[channel]
            // Number of blocks that count as one.
            let weight: Int32 = channel < fullChannels ? 1 : layout == .yuv420 ? 4 : 2
            if patternState[kind] == 0 {
                // The bit of the neighbor at the left or of the one above.
                if x > 0 { pattern ^= current[here - channels * Self.known] >> (weight == 1 ? 5 : 1) & 1 }
                else { pattern ^= isFirstRow ? 1 : above[here] >> (weight == 1 ? 10 : weight == 4 ? 2 : 6) & 1 }
                pattern ^= 2 & pattern << 1
                if weight == 1 {
                    pattern ^= 0x10 & pattern << 3
                    pattern ^= 0x20 & pattern << 1
                    pattern ^= (pattern & 0x33) << 2
                    pattern ^= (pattern & 0xCC) << 6
                    pattern ^= (pattern & 0x3300) << 2
                } else {
                    pattern ^= (pattern & 3) << 2
                    if weight == 2 {
                        pattern ^= (pattern & 0xC) << 2
                        pattern ^= (pattern & 0x30) << 2
                    }
                }
            } else if patternState[kind] == 2 {
                pattern ^= 0xFFFF >> (16 - 16 / weight)
            }
            patterns[channel] = pattern
            here += Self.known

            let count = Int32((pattern & 0xFFFF).nonzeroBitCount) * weight
            let most = min(max(ones[kind] + count - Self.usualPattern, -16), 15)
            let least = min(max(zeros[kind] + 16 - count - Self.usualPattern, -16), 15)
            ones[kind] = most
            zeros[kind] = least
            patternState[kind] = most < 0 ? (most < least ? 1 : 2) : least < 0 ? 2 : 0
        }
        self.ones = ones
        self.zeros = zeros
        self.patternState = patternState
    }

    /// Adds what the neighbors tell about the DC and about some low frequencies.
    private func predictLow(_ x: Int, _ lowSet: Int) {
        let above = above
        let current = current
        var here = x * channels * Self.known
        var left = here - channels * Self.known
        let from = x == 0 ? (isFirstRow ? 3 : 1) : isFirstRow ? 0 : findDirection(here, left)
        let lowFromAbove = from == 1 && lowSet == setsAbove[x]
        let lowFromLeft = from == 0 && lowSet == setsCurrent[x - 1]

        for channel in 0..<channels {
            let at = channel * 16
            let isSmall = channel >= fullChannels
            switch from {
            case 0: low[at] &+= current[left]
            case 1: low[at] &+= above[here]
            case 2: low[at] &+= (current[left] &+ above[here] &+ (isSmall ? 1 : 0)) &>> 1
            default: break
            }

            if !isSmall {
                if lowFromAbove {
                    low[at + 4] &+= above[here + 4]
                    low[at + 8] &+= above[here + 5]
                    low[at + 12] &+= above[here + 6]
                } else if lowFromLeft {
                    low[at + 1] &+= current[left + 1]
                    low[at + 2] &+= current[left + 2]
                    low[at + 3] &+= current[left + 3]
                }
            } else if layout == .yuv420 {
                if lowFromAbove { low[at + 2] &+= above[here + 2] } else if lowFromLeft { low[at + 1] &+= current[left + 1] }
            } else if lowFromLeft {
                low[at + 4] &+= current[left + 5]
                low[at + 1] &+= current[left + 1]
                low[at + 5] &+= current[left + 3]
            } else if from == 1 {
                if lowFromAbove {
                    low[at + 4] &+= above[here + 5]
                    low[at + 2] &+= above[here + 4]
                }
                low[at + 6] &+= low[at + 2]
            }
            here += Self.known
            left += Self.known
        }
    }

    /// Compares the DC values around the macroblock. 0: the one at the left fits, 1: the one above, 2: both.
    private func findDirection(_ here: Int, _ left: Int) -> Int {
        let above = above
        let current = current
        var horizontal = Self.distance(above[left], current[left])
        var vertical = Self.distance(above[left], above[here])
        if layout != .gray && layout != .separate {
            let scale: Int32 = layout == .yuv420 ? 8 : layout == .yuv422 ? 4 : 2
            horizontal = horizontal &* scale
            vertical = vertical &* scale
            for at in [Self.known, Self.known * 2] {
                horizontal &+= Self.distance(above[left + at], current[left + at])
                vertical &+= Self.distance(above[left + at], above[here + at])
            }
        }
        return Self.weigh(horizontal, vertical)
    }

    /// Damaged files can have numbers whose difference does not fit, then it is wrong but still a number.
    private static func distance(_ a: Int32, _ b: Int32) -> Int32 {
        let difference = a &- b
        return difference < 0 ? 0 &- difference : difference
    }

    /// Tells from the low frequencies whether the high ones resemble those of the block at the left (0), above (1) or none (2).
    private func findHighDirection() -> Int {
        func size(_ at: Int) -> Int32 { Self.distance(low[at], 0) }
        var horizontal = size(1) &+ size(2) &+ size(3)
        var vertical = size(4) &+ size(8) &+ size(12)
        if layout != .gray && layout != .separate {
            for start in [16, 32] {
                horizontal &+= size(start + 1)
                vertical &+= size(start + (planes.hasSmallChroma ? 2 : 4))
                if layout != .yuv422 { continue }
                horizontal &+= size(start + 5)
                vertical &+= size(start + 6)
            }
        }
        return Self.weigh(horizontal, vertical)
    }

    private static func weigh(_ horizontal: Int32, _ vertical: Int32) -> Int { horizontal &* 4 < vertical ? 1 : vertical &* 4 < horizontal ? 0 : 2 }

    /// Writes the DC and the low frequencies in their real size.
    private func scale(_ targets: [JpegXrValues], _ starts: [Int], _ first: Int, _ lowSet: Int) {
        for channel in 0..<channels {
            let target = targets[first + channel]
            let start = starts[first + channel]
            target[start] = low[channel * 16] &* dcSteps.steps[channel]
            if !hasLow { continue }
            let step = lowSteps.steps[lowSet * channels + channel]
            let places = channel < fullChannels ? JpegXrTables.lowPlaces : layout == .yuv420 ? JpegXrTables.lowPlaces420 : JpegXrTables.lowPlaces422
            for i in 1..<places.count { target[start + places[i]] = low[channel * 16 + i] &* step }
        }
    }

    /// Adds three high frequencies of the neighbor to each block. Only blocks inside of the macroblock are neighbors.
    private func predictHigh(_ targets: [JpegXrValues], _ starts: [Int], _ first: Int, _ direction: Int) {
        if direction == 2 { return }
        for channel in 0..<channels {
            let isSmall = channel >= fullChannels
            let column = isSmall && layout == .yuv420 ? 32 : 64
            let size = isSmall ? 2 * column : 4 * column
            let values = targets[first + channel]
            let start = starts[first + channel]
            if direction == 1 {
                for at in stride(from: 16, to: size, by: 16) {
                    if at & (column - 1) == 0 { continue }
                    let to = start + at
                    values[to + 2] &+= values[to - 16 + 2]
                    values[to + 10] &+= values[to - 16 + 10]
                    values[to + 9] &+= values[to - 16 + 9]
                }
            } else {
                for at in stride(from: column, to: size, by: 16) {
                    let to = start + at
                    values[to + 1] &+= values[to - column + 1]
                    values[to + 5] &+= values[to - column + 5]
                    values[to + 6] &+= values[to - column + 6]
                }
            }
        }
    }

    private func remember(_ x: Int, _ lowSet: Int) {
        setsCurrent[x] = lowSet
        let current = current
        for channel in 0..<channels {
            let at = channel * 16
            let to = (x * channels + channel) * Self.known
            current[to] = low[at]
            current[to + 1] = low[at + 1]
            current[to + 2] = low[at + 2]
            current[to + Self.knownPattern] = patterns[channel]
            if channel < fullChannels {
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
}

/// Number of the lowest bits that a band stores without a code, one for luma and one for the other planes. It follows the number of coefficients.
struct JpegXrPlainBits {
    private static let usual: Int32 = 70
    private static let limit: Int32 = 8
    private static let lumaWeights: [Int32] = [240, 12, 1]
    private static let weights420: [Int32] = [120, 37, 2]
    private static let weights422: [Int32] = [120, 18, 1]

    /// For each band one weight for every number of channels.
    private static let weights: [[Int32]] = [
        [0, 240, 120, 80, 60, 48, 40, 34, 30, 27, 24, 22, 20, 18, 17, 16],
        [0, 12, 6, 4, 3, 2, 2, 2, 2, 1, 1, 1, 1, 1, 1, 1],
        [0, 16, 8, 5, 4, 3, 3, 2, 2, 2, 2, 1, 1, 1, 1, 1],
    ]

    private let band: Int
    private(set) var count = JpegXrPair(0)
    private var state = JpegXrPair(0)

    init(band: Int) { self.band = band }

    mutating func reset(_ start: Int32) {
        count = JpegXrPair(start)
        state = JpegXrPair(0)
    }

    mutating func update(_ layout: JpegXrLayout, _ channels: Int, _ found: JpegXrPair) {
        update(0, found[0] * Self.lumaWeights[band])
        switch layout {
        case .gray: return
        case .yuv420: update(1, found[1] * Self.weights420[band])
        case .yuv422: update(1, found[1] * Self.weights422[band])
        default: update(1, (found[1] * Self.weights[band][channels - 1]) >> (band == 2 ? 4 : 0))
        }
    }

    private mutating func update(_ kind: Int, _ mean: Int32) {
        let change = (mean - Self.usual) >> 2
        if change <= -8 {
            state[kind] += max(change + 4, -16)
            if state[kind] >= -Self.limit { return }
            state[kind] = count[kind] == 0 ? -Self.limit : 0
            if count[kind] > 0 { count[kind] -= 1 }
        } else if change >= 8 {
            state[kind] += min(change - 4, 15)
            if state[kind] <= Self.limit { return }
            state[kind] = count[kind] >= 15 ? Self.limit : 0
            if count[kind] < 15 { count[kind] += 1 }
        }
    }
}
