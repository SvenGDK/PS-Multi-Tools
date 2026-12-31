import Foundation

/// How the color planes are stored. The value is the one of the file.
enum JpegXrLayout: Int {
    case gray = 0
    case yuv420 = 1
    case yuv422 = 2
    case yuv444 = 3
    case yuvk = 4
    case separate = 6
}

/// The colors that the planes give. The value is the one of the file.
enum JpegXrColors: Int {
    case gray = 0
    case yuv420 = 1
    case yuv422 = 2
    case yuv444 = 3
    case cmyk = 4
    case separate = 6
    case rgb = 7
    case rgbe = 8
}

/// Kind of the numbers in the picture, in the order of the file.
enum JpegXrDepth: Int {
    case bit1, bit8, bit16, signed16, half, bit32, signed32, float, bit5, bit10, bit565
}

/// Frequencies that a file has, in the order of the file.
enum JpegXrBands: Int {
    case all, noPlainBits, noHigh, onlyDc

    /// Number of the bands from the lowest frequency to the highest one.
    var count: Int { 4 - rawValue }
}

func damagedPicture() -> FormatException { FormatException(t("The picture is damaged.")) }

func incompletePicture() -> FormatException { FormatException(t("The file ends too early. It is damaged or incomplete.")) }

/// The steps between two levels of a tile: one line for each set, one column for each channel.
struct JpegXrQuantizers {
    private static let maxSets = 16
    private let channels: Int

    /// The steps, the set number * channels + the channel.
    private(set) var steps: [Int32]
    private(set) var sets = 1

    /// Bits of the set number in each macroblock.
    private(set) var indexBits = 0

    init(channels: Int) {
        self.channels = channels
        steps = [Int32](repeating: 0, count: Self.maxSets * channels)
    }

    /// Reads the number of sets and all of them.
    mutating func readSets(_ reader: JpegXrBitReader, _ isScaled: Bool, _ isLow: Bool) {
        sets = reader.read(4) + 1
        indexBits = sets < 2 ? 0 : sets < 4 ? 1 : sets < 6 ? 2 : sets < 10 ? 3 : 4
        for set in 0..<sets { readSet(reader, set, isScaled, isLow) }
    }

    mutating func readSet(_ reader: JpegXrBitReader, _ set: Int, _ isScaled: Bool, _ isLow: Bool) {
        // 0: one step for all channels, 1: one for the first and one for the others, 2 and 3: one for each.
        let kind = channels > 1 ? reader.read(2) : 0
        var index = 0
        for channel in 0..<channels {
            if channel == 0 || kind > 1 || (kind == 1 && channel == 1) { index = reader.read(8) }
            steps[set * channels + channel] = Self.stepOf(Int32(index), isScaled, isLow && channel > 0 ? 0 : 1)
        }
    }

    mutating func copyFrom(_ other: JpegXrQuantizers) {
        sets = other.sets
        indexBits = 0
        steps = other.steps
    }

    private static func stepOf(_ index: Int32, _ isScaled: Bool, _ shift: Int32) -> Int32 {
        if index == 0 { return 1 }
        let mantissa = 16 + (index & 15)
        if isScaled { return index < 16 ? index << shift : mantissa << ((index >> 4) - 1 + shift) }
        if index < 32 { return (index + 3) >> 2 }
        return index < 48 ? ((mantissa + 1) >> 1) << ((index >> 4) - 2) : mantissa << ((index >> 4) - 3)
    }
}

/// Description of one set of planes: the colors, or the transparency that is stored between them.
struct JpegXrPlanes {
    let layout: JpegXrLayout
    let channels: Int

    /// The numbers have three more bits than the picture.
    let isScaled: Bool
    let bands: JpegXrBands

    /// Bits that were cut off, or the length of the mantissa of floating point numbers.
    let shift: Int32
    let exponentBias: Int32

    /// The steps for the whole picture, nil when each tile has its own.
    let dc: JpegXrQuantizers?
    let low: JpegXrQuantizers?
    let high: JpegXrQuantizers?

    var hasSmallChroma: Bool { layout == .yuv420 || layout == .yuv422 }

    init(reader: JpegXrBitReader, depth: JpegXrDepth) throws {
        guard let layout = JpegXrLayout(rawValue: reader.read(3)) else { throw damagedPicture() }
        self.layout = layout
        let isScaled = reader.readFlag()
        self.isScaled = isScaled
        guard let bands = JpegXrBands(rawValue: reader.read(4)) else { throw damagedPicture() }
        self.bands = bands
        let channels = switch layout {
        case .gray: 1
        case .yuvk: 4
        case .separate: reader.read(4) + 1
        default: 3
        }
        self.channels = channels
        // The place of the small chroma samples and unused bits: no program uses other values than the usual ones.
        _ = reader.read(layout == .gray || layout == .yuvk ? 0 : layout == .separate ? 4 : 8)

        let isFloat = depth == .float
        shift = isFloat || depth == .bit16 || depth == .signed16 || depth == .bit32 || depth == .signed32 ? Int32(reader.read(8)) : 0
        exponentBias = isFloat ? Int32(Int8(truncatingIfNeeded: reader.read(8))) : 0
        if shift >= 32 || (isFloat && shift > 23) { throw damagedPicture() }

        func readQuantizers(_ isLow: Bool) -> JpegXrQuantizers {
            var quantizers = JpegXrQuantizers(channels: channels)
            quantizers.readSet(reader, 0, isScaled, isLow)
            return quantizers
        }
        dc = reader.readFlag() ? readQuantizers(true) : nil
        low = bands == .onlyDc ? nil : reader.readFlag() ? dc : reader.readFlag() ? readQuantizers(true) : nil
        high = bands == .onlyDc || bands == .noHigh ? nil : reader.readFlag() ? low : reader.readFlag() ? readQuantizers(false) : nil
        reader.align()
    }
}

/// The start of a JPEG XR stream: size, tiles, kind of the numbers and the place of every packet.
/// The list of the packets is left out when only the description is needed.
final class JpegXrHeader {
    static let signature: [UInt8] = "WMPHOTO\0".latin1
    private static let macroblockSize = 16
    private static let invertedBit1 = 15
    private static let fourBytes = 0xFB
    private static let eightBytes = 0xFC

    /// Size of the picture without the cut off borders.
    let width: Int
    let height: Int

    /// Pixels that are cut off at the left and at the top.
    let left: Int
    let top: Int

    /// Number of macroblocks of 16 x 16 pixels.
    let columns: Int
    let rows: Int

    /// First macroblock of each tile column and tile row, at the end the number of all macroblocks.
    let tileLeft: [Int]
    let tileTop: [Int]

    /// Each frequency band of a tile has its own packet.
    let isByFrequency: Bool

    /// The filter between the blocks: 0 none, 1 between small blocks, 2 between macroblocks, too.
    let overlap: Int

    /// The filter stops at the borders of the tiles.
    let hasHardTiles: Bool

    /// Files of the time before the standard, they use a different filter.
    let isOldVersion: Bool

    /// The number of the cut off lowest bits is stored in each tile.
    let hasTrimmedBits: Bool
    let isRedBlueSwapped: Bool

    /// Black and white pictures: 1 is black.
    let isInverted: Bool
    let colors: JpegXrColors
    let depth: JpegXrDepth
    let planes: JpegXrPlanes

    /// The transparency when it is stored together with the colors.
    let alpha: JpegXrPlanes?

    /// Number of packets of a tile.
    let packetsPerTile: Int

    /// Place of every packet in the file, -1 for a missing one.
    let packets: [Int]

    init(reader: JpegXrBitReader, offset: Int, withPackets: Bool) throws {
        if !reader.tryStart(offset) { throw incompletePicture() }
        for expected in Self.signature where reader.read(8) != Int(expected) { throw damagedPicture() }
        let version = reader.read(4)
        let subversion = reader.read(4)
        if version != 1 || (subversion != 0 && subversion != 1 && subversion != 9) {
            let format = "\(version).\(subversion)"
            throw FormatException(t("PS Multi Tools cannot read the JPEG XR format {0}.", format))
        }
        isOldVersion = subversion == 0
        hasHardTiles = subversion == 9

        let hasTiles = reader.readFlag()
        isByFrequency = reader.readFlag()
        _ = reader.read(3) // The direction of the picture: only the one of the container counts.
        let hasIndex = reader.readFlag()
        overlap = reader.read(2)
        let isShort = reader.readFlag()
        _ = reader.read(1) // More than 16 bits are needed: this decoder always has 32.
        let isCropped = reader.readFlag()
        hasTrimmedBits = reader.readFlag()
        let hasStretching = reader.readFlag()
        isRedBlueSwapped = reader.readFlag()
        _ = reader.read(1) // Premultiplied alpha: the pixel format of the container tells it, too.
        let hasAlpha = reader.readFlag()
        guard let colors = JpegXrColors(rawValue: reader.read(4)) else { throw damagedPicture() }
        self.colors = colors
        let depthNumber = reader.read(4)
        isInverted = depthNumber == Self.invertedBit1
        guard let depth = isInverted ? .bit1 : JpegXrDepth(rawValue: depthNumber) else { throw damagedPicture() }
        self.depth = depth
        if overlap > 2 { throw damagedPicture() }

        let sizeBits = isShort ? 16 : 32
        var visibleWidth = reader.read(sizeBits) + 1
        var visibleHeight = reader.read(sizeBits) + 1
        try Pictures.checkSize(visibleWidth, visibleHeight)
        let tileColumns = hasTiles ? reader.read(12) + 1 : 1
        let tileRows = hasTiles ? reader.read(12) + 1 : 1
        if !hasIndex && (isByFrequency || tileColumns + tileRows > 2) { throw damagedPicture() }
        var tileLeft = Self.readTiles(reader, tileColumns, isShort)
        var tileTop = Self.readTiles(reader, tileRows, isShort)
        if hasStretching {
            for _ in 0..<tileColumns * tileRows {
                if reader.isPastEnd { break }
                _ = reader.read(8)
            }
        }

        let inside = Self.macroblockSize - 1
        top = isCropped ? reader.read(6) : 0
        left = isCropped ? reader.read(6) : 0
        let bottom = isCropped ? reader.read(6) : -visibleHeight & inside
        let right = isCropped ? reader.read(6) : -visibleWidth & inside
        if (visibleWidth + left + right) & inside != 0 || (visibleHeight + top + bottom) & inside != 0 {
            // Some programs count the cut off pixels as part of the size.
            let isWholeSize = visibleWidth & inside == 0 && visibleHeight & inside == 0 && left == 0 && top == 0
            if !isWholeSize || visibleWidth <= right || visibleHeight <= bottom { throw damagedPicture() }
            visibleWidth -= right
            visibleHeight -= bottom
        }
        width = visibleWidth
        height = visibleHeight
        columns = (width + left + right) / Self.macroblockSize
        rows = (height + top + bottom) / Self.macroblockSize
        try Self.setEnd(&tileLeft, columns)
        try Self.setEnd(&tileTop, rows)
        self.tileLeft = tileLeft
        self.tileTop = tileTop
        reader.align()

        planes = try JpegXrPlanes(reader: reader, depth: depth)
        alpha = hasAlpha ? try JpegXrPlanes(reader: reader, depth: depth) : nil
        if reader.isPastEnd { throw incompletePicture() }
        if let alpha, alpha.layout != .gray || alpha.bands != planes.bands { throw damagedPicture() }
        if depth == .bit1 && planes.channels > 1 { throw damagedPicture() } // Black and white has only one plane.

        packetsPerTile = isByFrequency ? planes.bands.count : 1
        packets = withPackets ? try Self.readPackets(reader, tileColumns * tileRows * packetsPerTile, hasIndex) : []
    }

    private static func readTiles(_ reader: JpegXrBitReader, _ count: Int, _ isShort: Bool) -> [Int] {
        var starts = [Int](repeating: 0, count: count + 1)
        for i in 1..<count { starts[i] = starts[i - 1] + reader.read(isShort ? 8 : 16) }
        return starts
    }

    /// Every tile needs at least one macroblock.
    private static func setEnd(_ starts: inout [Int], _ end: Int) throws {
        starts[starts.count - 1] = end
        for i in 1..<starts.count where starts[i] <= starts[i - 1] { throw damagedPicture() }
    }

    private static func readPackets(_ reader: JpegXrBitReader, _ count: Int, _ hasIndex: Bool) throws -> [Int] {
        // Every packet has at least one byte in the list.
        if hasIndex && (reader.read(16) != 1 || count > reader.remaining) { throw damagedPicture() }
        var places = [Int](repeating: 0, count: count)
        if hasIndex { for i in 0..<count { places[i] = readOffset(reader) } }
        // The packets start after one more number, the size of information that nobody needs.
        var start = max(0, readOffset(reader))
        reader.align()
        start = start &+ reader.position
        return places.map { place in
            // Damaged numbers can be so large that the sum gets negative.
            let offset = start &+ place
            return place >= 0 && offset >= 0 && offset <= Int(Int32.max) ? offset : -1
        }
    }

    /// Reads a number with 2, 5 or 9 bytes. -1: there is none.
    private static func readOffset(_ reader: JpegXrBitReader) -> Int {
        let first = reader.read(8)
        if first < fourBytes { return first << 8 | reader.read(8) }
        if first > eightBytes { return -1 }
        let high = first == eightBytes ? reader.read(32) << 32 : 0
        return high | reader.read(32)
    }
}
