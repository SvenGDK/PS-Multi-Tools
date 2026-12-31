import Foundation

/// The samples of one plane in a few lines of macroblocks. Line 0 is the last one of the lines before.
final class JpegXrPlane {
    /// Samples before line 0 that stay in memory.
    private static let kept = 2

    let transform: JpegXrTransform
    private let detail: Int
    private let columns: Int

    /// Number of values in a line of macroblocks.
    let lineSize: Int

    /// Samples of a macroblock in both directions, in the chosen size.
    let width: Int
    let height: Int

    /// The values of all lines, behind them the last lines of samples before line 0.
    let values: JpegXrValues
    private let keptStart: Int

    /// Only for reduced pictures: what a DC value has to be multiplied with, 65536 is one.
    private let gain: Int

    /// - Parameter detail: Samples of a macroblock in each direction: 16, 4 (the DC values of the blocks) or 1 (the DC value of the macroblock).
    init(planes: JpegXrPlanes, channel: Int, borders: [Bool], isOld: Bool, overlap: Int, detail: Int, lines: Int) {
        transform = JpegXrTransform(planes: planes, channel: channel, borders: borders, isOld: isOld)
        self.detail = detail
        columns = borders.count - 1
        lineSize = columns * transform.size
        width = detail == 1 ? 1 : detail * transform.across / 4
        height = detail == 1 ? 1 : detail * transform.blockLines / 4
        keptStart = lineSize * lines
        values = .zeros(keptStart + columns * detail * Self.kept)

        // The transform and the filters change the size of the DC values. The numbers were measured with pictures of one color.
        let isSmall = transform.across < 4
        if detail == 4 { gain = overlap == 0 ? 16384 : 23946 }
        else {
            let measured = overlap == 0 ? 4096 : overlap == 1 ? 5987 : isSmall ? 9978 : 8750
            gain = measured << ((isSmall ? 1 : 0) + (planes.isScaled && channel > 0 ? 1 : 0))
        }
    }

    deinit { values.giveBack() }

    /// Moves the last line of macroblocks to line 0. The filter for small planes also needs two lines of samples before it.
    func moveToStart(_ last: Int) {
        if height >= Self.kept {
            for i in 0..<Self.kept { collectInside((last - 1) * lineSize, height - Self.kept + i, values, keptStart + i * columns * width) }
        }
        let start = values.baseAddress!
        start.update(from: start + last * lineSize, count: lineSize)
    }

    /// Collects one line of samples. It can also be one of the next lines before or after the line of macroblocks.
    func collect(_ number: Int, _ y: Int, _ target: JpegXrValues, to: Int = 0) {
        if y < 0 && number == 0 {
            let from = keptStart + (Self.kept + y) * columns * width
            for i in 0..<columns * width { target[to + i] = values[from + i] }
        } else if y < 0 {
            collectInside((number - 1) * lineSize, y + height, target, to)
        } else if y >= height {
            collectInside((number + 1) * lineSize, y - height, target, to)
        } else {
            collectInside(number * lineSize, y, target, to)
        }
    }

    /// Collects one line of samples from the blocks of a line of macroblocks.
    private func collectInside(_ line: Int, _ y: Int, _ target: JpegXrValues, _ start: Int) {
        let values = values
        var to = start
        if detail == 16 {
            // Order of the samples in a block: 0 1 5 4, 2 3 7 6, 10 11 15 14, 8 9 13 12. This is the place of the first one in each line.
            let first = y & 3 == 0 ? 0 : y & 3 == 1 ? 2 : y & 3 == 2 ? 10 : 8
            var from = line + (y >> 2) * 16 + first
            let step = transform.blockStep
            for _ in 0..<columns * transform.across {
                target[to] = values[from]
                target[to + 1] = values[from + 1]
                target[to + 2] = values[from + 5]
                target[to + 3] = values[from + 4]
                from += step
                to += 4
            }
            return
        }
        let step = detail == 1 ? transform.size : transform.blockStep
        var from = line + y * 16
        for _ in 0..<columns * width {
            target[to] = Int32(truncatingIfNeeded: (Int(values[from]) * gain + 32768) >> 16)
            to += 1
            from += step
        }
    }
}

/// Collects lines of samples and brings all planes to the same size. Every thread needs its own object.
final class JpegXrLines {
    /// Samples around a new one that the filter for small chroma planes looks at.
    private static let taps = 4

    private let planes: [JpegXrPlane]
    private let columns: Int
    private let size: Int

    /// The finished line of each plane.
    let targets: [JpegXrValues]

    /// Four lines for each plane that is stored in another size than the result.
    private let spare: [[JpegXrValues]]

    /// - Parameter size: Samples of a macroblock in each direction after it: the size of the first plane, or half of it.
    init(planes: [JpegXrPlane], columns: Int, size: Int) {
        self.planes = planes
        self.columns = columns
        self.size = size
        targets = planes.map { _ in .zeros(columns * 16) }
        spare = planes.map { plane in plane.height == size && plane.width == size ? [] : (0..<Self.taps).map { _ in .zeros(columns * 16) } }
    }

    deinit {
        for memory in targets { memory.giveBack() }
        for lines in spare { for memory in lines { memory.giveBack() } }
    }

    /// Collects a line of all planes. The lines of a macroblock have to be read one after the other.
    /// - Parameters:
    ///   - number: Number of the line of macroblocks in the planes.
    ///   - isFirst: There is no line of macroblocks before it, `isLast` is the same for the end.
    func read(_ number: Int, _ y: Int, _ isFirst: Bool, _ isLast: Bool) {
        for (i, plane) in planes.enumerated() {
            if plane.height < size { enlarge(plane, spare[i], targets[i], number, y, isFirst, isLast) }
            else if plane.height > size { reduce(plane, spare[i], targets[i], number, y) }
            else { readLine(plane, number, y, targets[i]) }
        }
    }

    /// Reads a line of a plane and doubles its samples when it is a small chroma plane.
    private func readLine(_ plane: JpegXrPlane, _ number: Int, _ y: Int, _ target: JpegXrValues) {
        if plane.width == size { return plane.collect(number, y, target) }

        // The source is the second half of the target, it is always read before a new sample gets there.
        let count = columns * plane.width
        plane.collect(number, y, target, to: count)
        let shift: Int32 = plane.height < size ? 0 : 5
        let rounding: Int32 = shift == 0 ? 0 : 16
        let last = 2 * count - 1
        var a = target[count]
        var b = a
        var c = a
        var d = target[min(count + 1, last)]
        for x in 0..<count {
            let e = target[min(count + x + 2, last)]
            target[2 * x] = (mix(a, b, c, d) &+ rounding) &>> shift
            target[2 * x + 1] = (mix(e, d, c, b) &+ rounding) &>> shift
            a = b
            b = c
            c = d
            d = e
        }
    }

    /// A sample between two others: nearer to the third one, with the one before it, the one behind it and the one that is farther away on the side of the second one.
    @inline(__always)
    private func mix(_ outer: Int32, _ far: Int32, _ near: Int32, _ behind: Int32) -> Int32 { 28 &* near &+ 9 &* far &- 3 &* behind &- 2 &* outer }

    /// Makes a line between the lines of a small chroma plane. For even lines the filter needs two lines before and one after the line in the middle, for odd ones it is
    /// the other way round.
    private func enlarge(_ plane: JpegXrPlane, _ spare: [JpegXrValues], _ target: JpegXrValues, _ number: Int, _ y: Int, _ isFirst: Bool, _ isLast: Bool) {
        let isOdd = y & 1 != 0
        let next = y >> 1 + (isOdd ? 2 : 1)
        let top = isFirst ? 0 : -2
        let bottom = isLast ? plane.height - 1 : next
        for line in (y == 0 ? -2 : isOdd ? next : next + 1)..<next + 1 { readLine(plane, number, max(min(line, bottom), top), spare[line & (Self.taps - 1)]) }
        let a = spare[(next - 3) & (Self.taps - 1)]
        let b = spare[(next - 2) & (Self.taps - 1)]
        let c = spare[(next - 1) & (Self.taps - 1)]
        let d = spare[next & (Self.taps - 1)]
        if isOdd { for x in 0..<columns * size { target[x] = (mix(d[x], c[x], b[x], a[x]) &+ 512) &>> 10 } }
        else { for x in 0..<columns * size { target[x] = (mix(a[x], b[x], c[x], d[x]) &+ 512) &>> 10 } }
    }

    /// Makes one line of two, for pictures in half of the size. The average cannot overflow, it is rounded down first and up afterwards.
    private func reduce(_ plane: JpegXrPlane, _ spare: [JpegXrValues], _ target: JpegXrValues, _ number: Int, _ y: Int) {
        let first = spare[0]
        let second = spare[1]
        plane.collect(number, y * 2, first)
        plane.collect(number, y * 2 + 1, second)
        for x in 0..<columns * plane.width { first[x] = (first[x] & second[x]) &+ (first[x] ^ second[x]) &>> 1 }
        if plane.width <= size {
            for x in 0..<columns * size { target[x] = first[x] }
            return
        }
        for x in 0..<columns * size {
            let a = first[2 * x]
            let b = first[2 * x + 1]
            target[x] = (a | b) &- (a ^ b) &>> 1
        }
    }
}
