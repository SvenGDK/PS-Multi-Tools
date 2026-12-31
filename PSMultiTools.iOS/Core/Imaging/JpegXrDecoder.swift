import Foundation

/// Receives a line of the picture: one list for each color channel and one for the transparency when it is stored between them.
/// The first pixel is at the place `from` in each list. Several threads call it.
typealias JpegXrLineHandler = (_ y: Int, _ lines: [JpegXrValues], _ from: Int) -> Void

/// Decodes a JPEG XR stream. It works on a few lines of macroblocks at a time, only their coefficients are in memory.
final class JpegXrDecoder {
    /// Lines of macroblocks that are decoded together. Enough work for all threads, but not too much for the caches of the processor.
    private static let batchLines = 8
    private static let bands = 4
    private static let blockSize = 16

    /// Size of the picture after the reduction.
    let width: Int
    let height: Int

    private let header: JpegXrHeader
    private let columns: Int
    private let rows: Int
    private let tileColumns: Int
    private let detail: Int
    private let size: Int
    private let channels: Int
    private let sets: Int
    private let lineCount: Int

    /// For each line of macroblocks and one more: the filter stops above it.
    private let splits: [Bool]

    /// The planes of the colors, after them the transparency when it is stored between them.
    private let planes: [JpegXrPlane]
    private let values: [JpegXrValues]
    private let tiles: [JpegXrTile]
    private let readers: [JpegXrBitReader]
    private let lines: [JpegXrLines]

    /// Only for old files with more than 10 bits: size of a step of the high frequencies for colors and transparency, line of macroblocks and macroblock.
    private let steps: JpegXrValues?

    /// - Parameters:
    ///   - data: The whole file. It has to stay in memory as long as the decoder is in use.
    ///   - reduction: 1, 2, 4, 8 or 16: how much smaller the picture gets.
    init(data: UnsafeBufferPointer<UInt8>, header: JpegXrHeader, reduction: Int) {
        self.header = header
        width = (header.width + reduction - 1) / reduction
        height = (header.height + reduction - 1) / reduction
        columns = header.columns
        rows = header.rows
        tileColumns = header.tileLeft.count - 1
        detail = reduction < 4 ? Self.blockSize : reduction < 16 ? 4 : 1
        size = Self.blockSize / reduction
        channels = header.planes.channels
        sets = header.alpha == nil ? 1 : 2
        lineCount = min(Self.batchLines, rows) + 1

        splits = Self.borders(rows, header.tileTop, header.hasHardTiles)
        let borders = Self.borders(columns, header.tileLeft, header.hasHardTiles)
        var kinds = (0..<channels).map { (planes: header.planes, channel: $0) }
        if let alpha = header.alpha { kinds.append((alpha, 0)) }
        planes = kinds.map { [detail, lineCount] in
            JpegXrPlane(planes: $0.planes, channel: $0.channel, borders: borders, isOld: header.isOldVersion, overlap: header.overlap, detail: detail, lines: lineCount)
        }
        values = planes.map(\.values)
        let hasFewBits = header.colors != .rgbe && [.bit1, .bit5, .bit565, .bit8, .bit10].contains(header.depth)
        steps = header.isOldVersion && !hasFewBits ? .zeros(sets * (lineCount + 1) * (columns + 1)) : nil

        // Bands that are not needed for a small picture can only be left out when they have packets of their own.
        let withLow = detail > 1 || !header.isByFrequency
        let withHigh = detail > 4 || !header.isByFrequency
        var tiles: [JpegXrTile] = []
        for column in 0..<tileColumns {
            let width = header.tileLeft[column + 1] - header.tileLeft[column]
            tiles.append(JpegXrTile(planes: header.planes, width: width, withLow: withLow, withHigh: withHigh))
            if let alpha = header.alpha { tiles.append(JpegXrTile(planes: alpha, width: width, withLow: withLow, withHigh: withHigh)) }
        }
        self.tiles = tiles
        readers = (0..<tileColumns * Self.bands).map { _ in JpegXrBitReader(data) }
        lines = (0..<lineCount).map { [planes, columns, size] _ in JpegXrLines(planes: planes, columns: columns, size: size) }
    }

    deinit { steps?.giveBack() }

    private static func borders(_ count: Int, _ tiles: [Int], _ hasHardTiles: Bool) -> [Bool] {
        var borders = [Bool](repeating: false, count: count + 1)
        borders[0] = true
        borders[count] = true
        if hasHardTiles { for start in tiles { borders[start] = true } }
        return borders
    }

    /// Decodes the whole picture.
    func decode(_ handler: JpegXrLineHandler, _ operation: Operation?) throws {
        for first in stride(from: 0, to: rows, by: Self.batchLines) {
            // Line 0 of the planes is the last one of the batch before, it waits for the filter at its lower side.
            let start = first - 1
            let count = min(Self.batchLines, rows - first)
            let from = first == 0 ? 1 : 0
            let isLast = first + count == rows
            try readTiles(start, count, operation)
            if let steps { completeSteps(steps, count) }

            if detail > 1 {
                inParallel(planes.count * count, pixels: pixelCount) { i in
                    let plane = planes[i / count]
                    plane.transform.transformLow(plane.values, (i % count + 1) * plane.lineSize)
                }
                let borders = isLast ? count + 1 : count
                inParallel(planes.count * borders, pixels: pixelCount) { finishLow(planes[$0 / borders], $0 % borders + 1, start + $0 % borders + 1) }
                if detail > 4 && header.overlap > 0 {
                    inParallel(planes.count * borders, pixels: pixelCount) { filterBlocks($0 / borders, $0 % borders + 1, start + $0 % borders + 1) }
                }
            }

            inParallel((isLast ? count + 1 : count) - from, pixels: pixelCount) { write(from + $0, start + from + $0, handler) }
            if !isLast { for plane in planes { plane.moveToStart(count) } }
        }
    }

    private var pixelCount: Int { columns * rows * Self.blockSize * Self.blockSize }

    /// Reads the coefficients of some lines of macroblocks, all tile columns at the same time.
    /// - Parameter start: Number of the line in the picture that belongs to line 0 of the planes.
    private func readTiles(_ start: Int, _ count: Int, _ operation: Operation?) throws {
        var problems = [Error?](repeating: nil, count: tileColumns)
        problems.withUnsafeMutableBufferPointer { problems in
            let problems = problems
            inParallel(tileColumns, pixels: pixelCount) { column in
                do { try readTile(column, start, count, operation) } catch { problems[column] = error }
            }
        }
        for case let problem? in problems { throw problem }
    }

    /// Reads the lines of one tile column.
    private func readTile(_ column: Int, _ start: Int, _ count: Int, _ operation: Operation?) throws {
        let left = header.tileLeft[column]
        let width = header.tileLeft[column + 1] - left
        let colors = tiles[column * sets]
        let alpha = sets > 1 ? tiles[column * sets + 1] : nil
        let sizes = planes.map { $0.transform.size }
        var places = [Int](repeating: 0, count: planes.count)
        for number in 1...count {
            try operation?.throwIfCancelled()
            if let row = header.tileTop.firstIndex(of: start + number) { try startTile(column, row) }

            for i in planes.indices {
                places[i] = number * planes[i].lineSize + left * sizes[i]
                (values[i].baseAddress! + places[i]).update(repeating: 0, count: width * sizes[i])
            }
            for x in 0..<width {
                let set = try colors.read(x, values, places, 0)
                if let steps { steps[stepsOf(0, number) + left + x] = colors.highStep(set) }
                if let alpha {
                    let set = try alpha.read(x, values, places, channels)
                    if let steps { steps[stepsOf(1, number) + left + x] = alpha.highStep(set) }
                }
                for i in sizes.indices { places[i] += sizes[i] }
            }
            try colors.endRow()
            try alpha?.endRow()
        }
    }

    /// Finds the packets of a tile and reads the sizes of the steps, which are at the start of each band.
    private func startTile(_ column: Int, _ row: Int) throws {
        let first = (row * tileColumns + column) * header.packetsPerTile
        var trimmed = 0
        func start(_ band: Int) throws -> JpegXrBitReader {
            guard let reader = startPacket(readers[column * Self.bands + band], header.packets[first + band]) else { throw damagedPicture() }
            return reader
        }
        let dc = try start(0)
        if !header.isByFrequency && header.hasTrimmedBits { trimmed = dc.read(4) }

        var low: JpegXrBitReader? = dc
        var high: JpegXrBitReader? = dc
        var plain = header.planes.bands == .all ? dc : nil
        if header.isByFrequency {
            let needsLow = header.packetsPerTile > 1 && detail > 1
            let needsHigh = header.packetsPerTile > 2 && detail > 4
            low = needsLow ? try start(1) : nil
            high = needsHigh ? try start(2) : nil
            // Without the packet of the lowest bits the picture is only less exact.
            plain = needsHigh && header.packetsPerTile > 3 ? startPacket(readers[column * Self.bands + 3], header.packets[first + 3]) : nil
            if let plain, header.hasTrimmedBits { trimmed = plain.read(4) }
        }

        let packets = JpegXrReaders(dc: dc, low: low, high: high, plain: plain)
        let colors = tiles[column * sets]
        let alpha = sets > 1 ? tiles[column * sets + 1] : nil
        // The transparency always has all bits.
        colors.start(packets, trimmed)
        alpha?.start(packets, 0)
        colors.readDcSteps()
        alpha?.readDcSteps()
        colors.readLowSteps()
        alpha?.readLowSteps()
        colors.readHighSteps()
        alpha?.readHighSteps()
    }

    /// Moves the reader behind the header of a packet. Nil: there is no packet.
    private func startPacket(_ reader: JpegXrBitReader, _ place: Int) -> JpegXrBitReader? {
        if place < 0 || !reader.tryStart(place) || reader.read(24) != 1 { return nil }
        _ = reader.read(8) // The lowest bits of the number of the tile and the kind of the packet.
        return reader
    }

    /// Place of the first step for a line of macroblocks.
    private func stepsOf(_ set: Int, _ number: Int) -> Int { (set * (lineCount + 1) + number) * (columns + 1) }

    /// The filter at the right and at the lower side of the picture uses the steps of the last macroblock.
    private func completeSteps(_ steps: JpegXrValues, _ count: Int) {
        for set in 0..<sets {
            for number in 1...count {
                let line = stepsOf(set, number)
                steps[line + columns] = steps[line + columns - 1]
            }
            let next = stepsOf(set, count + 1)
            for i in next...next + columns { steps[i] = steps[next - 1] }
        }
    }

    /// Completes the DC values at the upper side of a line of macroblocks and transforms the blocks that only waited for them.
    /// - Parameters:
    ///   - number: Number of the line in the planes.
    ///   - y: Its number in the picture.
    private func finishLow(_ plane: JpegXrPlane, _ number: Int, _ y: Int) {
        let transform = plane.transform
        let above = y > 0 ? (number - 1) * plane.lineSize : JpegXrTransform.none
        let below = y < rows ? number * plane.lineSize : JpegXrTransform.none
        if header.overlap > 1 {
            if !splits[y] { transform.filterLow(plane.values, above, below) }
            else {
                if y > 0 { transform.filterLow(plane.values, above, JpegXrTransform.none) }
                if y < rows { transform.filterLow(plane.values, JpegXrTransform.none, below) }
            }
        }
        if detail <= 4 { return }
        if y > 0 { transform.transformBlocks(plane.values, above, transform.firstLowerLine, transform.blockLines) }
        if y < rows { transform.transformBlocks(plane.values, below, 0, transform.firstLowerLine) }
    }

    /// Filters the borders between the blocks around the upper side of a line of macroblocks.
    private func filterBlocks(_ index: Int, _ number: Int, _ y: Int) {
        let plane = planes[index]
        let transform = plane.transform
        let v = plane.values
        let none = JpegXrTransform.none
        let above = (number - 1) * plane.lineSize
        let below = number * plane.lineSize
        let last = above + (transform.blockLines - 1) * Self.blockSize
        let step = stepsOf(index < channels ? 0 : 1, number)
        func filter(_ upper: Int, _ lower: Int) { transform.filterBlocks(v, upper, lower, steps, step) }
        if y > 0 { for block in transform.firstLowerLine..<transform.blockLines { filter(above + (block - 1) * Self.blockSize, above + block * Self.blockSize) } }
        if !splits[y] { filter(last, below) }
        else {
            if y > 0 { filter(last, none) }
            if y < rows { filter(none, below) }
        }
        if y < rows { for block in 1..<transform.firstLowerLine { filter(below + (block - 1) * Self.blockSize, below + block * Self.blockSize) } }
    }

    /// Hands over the finished pixels of a line of macroblocks.
    private func write(_ number: Int, _ y: Int, _ handler: JpegXrLineHandler) {
        // Whole lines of macroblocks can be outside of the visible part.
        if y < header.top / Self.blockSize || y > (header.top + header.height - 1) / Self.blockSize { return }
        let source = lines[number]
        let reduction = Self.blockSize / size
        let left = header.left / reduction
        let top = header.top / reduction
        for inner in 0..<size {
            source.read(number, inner, y == 0, y == rows - 1)
            let line = y * size + inner - top
            if line < 0 || line >= height { continue }
            JpegXrNumbers.convert(header, source.targets, left, width)
            if let alpha = header.alpha { JpegXrNumbers.convertAlpha(header, alpha, source.targets[channels], left, width) }
            handler(line, source.targets, left)
        }
    }
}
