import Foundation

/// Turns the coefficients of a plane into samples. First the 16 low frequencies of each macroblock become the DC values of its blocks, then each block of 4 x 4 is
/// transformed. Filters that overlap the borders follow both steps. A filter needs the lines on both sides of a border, so the functions get the places of the macroblock
/// lines above and below it, ``none`` for a missing one: the picture or an independent tile ends there. Every step only touches its own samples, so several threads can
/// work on different borders.
struct JpegXrTransform {
    /// There is no line above or below.
    static let none = -1
    private static let smallStep: Int32 = 96

    /// Places of the DC values around a corner of four macroblocks: four in each of the left upper, the right upper, the left lower and the right lower one.
    private static let lowCorner: UnsafeBufferPointer<Int> = permanentTable([240, 176, 224, 160, 48, 112, 32, 96, 192, 128, 208, 144, 0, 64, 16, 80])

    private let borders: [Bool]
    private let columns: Int
    private let isOld: Bool
    private let isFull: Bool
    private let isScaledChroma: Bool
    private let is420: Bool

    /// Blocks side by side in a macroblock.
    let across: Int

    /// Lines of blocks in a macroblock.
    let blockLines: Int

    /// The first line of blocks that needs the filter at the lower side of its macroblock before it can be transformed.
    let firstLowerLine: Int

    /// Distance between two blocks that lie side by side.
    let blockStep: Int

    /// Number of coefficients of a macroblock.
    let size: Int

    /// - Parameters:
    ///   - borders: For each macroblock of a line and one more: the filter stops at its left side.
    ///   - isOld: Files of the time before the standard, their filter is different.
    init(planes: JpegXrPlanes, channel: Int, borders: [Bool], isOld: Bool) {
        self.borders = borders
        self.isOld = isOld
        columns = borders.count - 1
        isFull = channel == 0 || !planes.hasSmallChroma
        isScaledChroma = planes.isScaled && channel > 0
        is420 = !isFull && planes.layout == .yuv420
        across = isFull ? 4 : 2
        blockLines = is420 ? 2 : 4
        firstLowerLine = isFull ? 2 : is420 ? 1 : 3
        blockStep = blockLines * 16
        size = across * blockStep
    }

    /// First step for a line of macroblocks: the low frequencies become the DC values of the blocks.
    func transformLow(_ v: JpegXrValues, _ line: Int) {
        for column in 0..<columns {
            let at = line + column * size
            if isFull {
                odd(v, at + 32, at + 48, at + 96, at + 112)
                odd(v, at + 128, at + 192, at + 144, at + 208)
                oddOdd(v, at + 160, at + 224, at + 176, at + 240)
                even(v, at, at + 64, at + 16, at + 80, 1)
                even(v, at, at + 192, at + 48, at + 240)
                even(v, at + 64, at + 128, at + 112, at + 176)
                even(v, at + 16, at + 208, at + 32, at + 224)
                even(v, at + 80, at + 144, at + 96, at + 160)
            } else if is420 {
                even(v, at, at + 32, at + 16, at + 48)
            } else {
                v[at] &-= (v[at + 32] &+ 1) &>> 1
                v[at + 32] &+= v[at]
                even(v, at, at + 64, at + 16, at + 80)
                even(v, at + 32, at + 96, at + 48, at + 112)
            }
            if isScaledChroma { for block in stride(from: at, to: at + size, by: 16) { v[block] = v[block] &* 2 } }
        }
    }

    /// The filter between the DC values.
    func filterLow(_ v: JpegXrValues, _ above: Int, _ below: Int) {
        let hasAbove = above != Self.none
        let hasBelow = below != Self.none
        let single = isFull || isOld || (hasAbove && hasBelow) ? Self.none : hasBelow ? below : above + blockStep - 16
        if single != Self.none { correctCorners(v, single, isBefore: true) }
        for x in 0...columns {
            let up = hasAbove ? above + x * size : Self.none
            let down = hasBelow ? below + x * size : Self.none
            if !isFull {
                if borders[x] { filterLowChromaBorder(v, x > 0, x < columns, up, down) } else { filterLowChroma(v, up, down) }
            } else if borders[x] {
                if x > 0 { filterLowBorder(v, hasAbove ? up - size + 128 : Self.none, hasBelow ? down - size + 128 : Self.none) }
                if x < columns { filterLowBorder(v, up, down) }
            } else if !hasAbove {
                filterLowEdge(v, down - size + 128, down)
            } else if !hasBelow {
                filterLowEdge(v, up - size + 160, up + 32)
            } else {
                filterLowCorner(v, up - size, up, down - size, down)
            }
        }
        if single != Self.none { correctCorners(v, single, isBefore: false) }
    }

    /// Second step: transforms some lines of blocks.
    func transformBlocks(_ v: JpegXrValues, _ line: Int, _ first: Int, _ end: Int) {
        for column in 0..<columns * across { for block in first..<end { transformBlock(v, line + column * blockStep + block * 16) } }
    }

    /// The filter between two lines of blocks. It gets the first block of both lines.
    /// - Parameter steps: Only for old files with more than 10 bits: size of a step of the high frequencies for each macroblock and one more, from `firstStep` on.
    func filterBlocks(_ v: JpegXrValues, _ above: Int, _ below: Int, _ steps: JpegXrValues?, _ firstStep: Int) {
        let hasAbove = above != Self.none
        let hasBelow = below != Self.none
        for column in 0...columns * across {
            let up = hasAbove ? above + column * blockStep : Self.none
            let down = hasBelow ? below + column * blockStep : Self.none
            let leftUp = up - blockStep
            let leftDown = down - blockStep
            if column % across == 0 && borders[column / across] {
                if column > 0 { filterRight(v, hasAbove ? leftUp : Self.none, hasBelow ? leftDown : Self.none) }
                if column < columns * across { filterLeft(v, up, down) }
            } else if !hasAbove {
                filterLine(v, leftDown + 5, leftDown + 4, down, down + 1)
                filterLine(v, leftDown + 7, leftDown + 6, down + 2, down + 3)
            } else if !hasBelow {
                filterLine(v, leftUp + 15, leftUp + 14, up + 10, up + 11)
                filterLine(v, leftUp + 13, leftUp + 12, up + 8, up + 9)
            } else {
                filterCorner(v, leftUp + 12, up + 8, leftDown + 4, down)
                if let steps { compensate(v, leftUp + 12, up + 8, leftDown + 4, down, steps[firstStep + (column + across / 2) / across]) }
            }
        }
    }

    private func filterLeft(_ v: JpegXrValues, _ up: Int, _ down: Int) {
        if up != Self.none && down != Self.none {
            filterLine(v, up + 10, up + 8, down, down + 2)
            filterLine(v, up + 11, up + 9, down + 1, down + 3)
        } else if !isOld {
            if down != Self.none { filterLine(v, down, down + 1, down + 2, down + 3) } else { filterLine(v, up + 10, up + 11, up + 8, up + 9) }
        }
    }

    private func filterRight(_ v: JpegXrValues, _ up: Int, _ down: Int) {
        if up != Self.none && down != Self.none {
            filterLine(v, up + 14, up + 12, down + 4, down + 6)
            filterLine(v, up + 15, up + 13, down + 5, down + 7)
        } else if !isOld {
            if down != Self.none { filterLine(v, down + 5, down + 4, down + 7, down + 6) } else { filterLine(v, up + 15, up + 14, up + 13, up + 12) }
        }
    }

    private func filterLowBorder(_ v: JpegXrValues, _ up: Int, _ down: Int) {
        if up != Self.none && down != Self.none {
            filterLine(v, up + 32, up + 48, down, down + 16)
            filterLine(v, up + 96, up + 112, down + 64, down + 80)
        } else if !isOld {
            if down != Self.none { filterLine(v, down, down + 64, down + 16, down + 80) } else { filterLine(v, up + 32, up + 96, up + 48, up + 112) }
        }
    }

    private func filterLowEdge(_ v: JpegXrValues, _ left: Int, _ right: Int) {
        filterLine(v, left, left + 64, right, right + 64)
        filterLine(v, left + 16, left + 80, right + 16, right + 80)
    }

    /// The same filter as for the samples. The values lie apart, and the last step takes them in another order.
    private func filterLowCorner(_ v: JpegXrValues, _ leftUp: Int, _ up: Int, _ leftDown: Int, _ down: Int) {
        withUnsafeTemporaryAllocation(of: Int32.self, capacity: 16) { corner in
            let places = Self.lowCorner
            for i in 0..<4 {
                corner[i] = v[leftUp + places[i]]
                corner[4 + i] = v[up + places[4 + i]]
                corner[8 + i] = v[leftDown + places[8 + i]]
                corner[12 + i] = v[down + places[12 + i]]
            }
            startCorner(corner, 0, 4, 8, 12)
            for i in 0..<4 { finishCorner(corner, i, 8 + i, 4 + i, 12 + i) }
            for i in 0..<4 {
                v[leftUp + places[i]] = corner[i]
                v[up + places[4 + i]] = corner[4 + i]
                v[leftDown + places[8 + i]] = corner[8 + i]
                v[down + places[12 + i]] = corner[12 + i]
            }
        }
    }

    /// The corners of the small chroma planes have no filter. Their difference to the value beside them stays the same when that one changes.
    private func correctCorners(_ v: JpegXrValues, _ line: Int, isBefore: Bool) {
        for x in 0..<columns {
            let at = line + x * size
            let beside = at + blockStep
            if !borders[x] && !borders[x + 1] { continue }
            if borders[x] && borders[x + 1] {
                // The decoder of Windows doubles the value of a macroblock that has borders on both sides.
                if !isBefore && is420 { v[at] = v[at] &* 2 }
            } else if borders[x] {
                v[at] = isBefore ? v[at] &- v[beside] : v[at] &+ v[beside]
            } else if x + 2 > columns || !borders[x + 2] {
                // The value beside a tile with only one macroblock stays the same, all writers and readers do it like this.
                v[beside] = isBefore ? v[beside] &- v[at] : v[beside] &+ v[at]
            }
        }
    }

    /// Filters the small chroma planes between two columns of macroblocks, for 4:2:2 also between the blocks inside of the lower line.
    private func filterLowChroma(_ v: JpegXrValues, _ up: Int, _ down: Int) {
        let last = blockStep - 16
        let leftUp = up - size + blockStep
        let leftDown = down - size + blockStep
        if up == Self.none { filterPair(v, leftDown, down) }
        else if down == Self.none { filterPair(v, leftUp + last, up + last) }
        else { filterSquare(v, leftUp + last, up + last, leftDown, down) }
        if down != Self.none && !is420 { filterSquare(v, leftDown + 16, down + 16, leftDown + 32, down + 32) }
    }

    private func filterLowChromaBorder(_ v: JpegXrValues, _ hasLeft: Bool, _ hasRight: Bool, _ up: Int, _ down: Int) {
        let last = blockStep - 16
        let leftUp = up - size + blockStep
        let leftDown = down - size + blockStep
        if up != Self.none && down != Self.none {
            if hasLeft { filterPair(v, leftUp + last, leftDown) }
            if hasRight { filterPair(v, up + last, down) }
        }
        if down == Self.none || is420 { return }
        if hasLeft { filterPair(v, leftDown + 16, leftDown + 32) }
        if hasRight { filterPair(v, down + 16, down + 32) }
    }

    /// One transform: 16 coefficients become 4 x 4 samples in a special order, see ``JpegXrPlane``.
    private func transformBlock(_ v: JpegXrValues, _ p: Int) {
        even(v, p, p + 1, p + 2, p + 3, 1)
        odd(v, p + 5, p + 4, p + 7, p + 6)
        odd(v, p + 10, p + 8, p + 11, p + 9)
        oddOdd(v, p + 15, p + 14, p + 13, p + 12)
        for i in p..<p + 4 { even(v, i, i + 4, i + 8, i + 12) }
    }

    /// The filter for the corner of four blocks: four values of the left upper, the right upper, the left lower and the right lower one.
    private func filterCorner(_ v: JpegXrValues, _ leftUp: Int, _ up: Int, _ leftDown: Int, _ down: Int) {
        startCorner(v, leftUp, up, leftDown, down)
        for i in 0..<4 { finishCorner(v, leftUp + i, up + i, leftDown + i, down + i) }
    }

    private func startCorner(_ v: JpegXrValues, _ leftUp: Int, _ up: Int, _ leftDown: Int, _ down: Int) {
        for i in 0..<4 { even(v, leftUp + i, up + i, leftDown + i, down + i) }

        var d0 = v[down]
        var d1 = v[down + 1]
        var d2 = v[down + 2]
        var d3 = v[down + 3]
        d3 &+= d0
        d2 &-= d1
        let half3 = d3 &>> 1
        let half2 = d2 &>> 1
        d0 &-= half3
        d1 &+= half2
        d0 &-= (d1 &* 3 &+ 6) &>> 3
        d1 &+= (d0 &* 3 &+ 2) &>> 2
        d0 &-= (d1 &* 3 &+ 4) &>> 3
        d1 &-= half2
        d0 &+= half3
        d2 &+= d1
        d3 &-= d0
        v[down] = d0
        v[down + 1] = d1
        v[down + 2] = d2
        v[down + 3] = d3

        rotate(v, leftDown + 2, leftDown + 3)
        rotate(v, leftDown, leftDown + 1)
        rotate(v, up + 1, up + 3)
        rotate(v, up, up + 2)
    }

    /// Rotates two values by an eighth of pi.
    @inline(__always)
    private func rotate(_ v: JpegXrValues, _ first: Int, _ second: Int) {
        let a = v[first] &- ((v[second] &+ 1) &>> 1)
        v[first] = a
        v[second] = v[second] &+ ((a &+ 1) &>> 1)
    }

    /// The last part of the filter for a corner: changes the sizes of two values and transforms all four.
    @inline(__always)
    private func finishCorner(_ v: JpegXrValues, _ first: Int, _ second: Int, _ third: Int, _ fourth: Int) {
        var a = v[first] &+ v[fourth]
        var d = (a &>> 1) &- v[fourth]
        a &+= (d &* 3) &>> 3
        d &+= (a &* 3) &>> 4
        if !isOld {
            d &+= a &>> 7
            d &-= a &>> 10
        }
        let b = v[second] &- v[third]
        a &+= (d &* 3 &+ 4) &>> 3
        d &-= b &>> 1
        let c = ((a &- b) &>> 1) &- v[third]
        v[first] = a &- c
        v[second] = b &+ d
        v[third] = d
        v[fourth] = c
    }

    /// The old filter changes the brightness of the corner a bit, this takes it back unless a real coefficient can be the reason. The decoder of Windows does not do it
    /// for small steps.
    private func compensate(_ v: JpegXrValues, _ leftUp: Int, _ up: Int, _ leftDown: Int, _ down: Int, _ step: Int32) {
        if step <= Self.smallStep { return }
        for i in 0..<4 {
            let a = v[leftUp + i]
            let b = v[up + i]
            let c = v[leftDown + i]
            let d = v[down + i]
            let excess = (((a &+ b &+ c &+ d) &>> 1) &* 595 &+ 65536) &>> 17
            // The shift makes the number so small that it cannot be the lowest one of all.
            if abs(excess) >= step { continue }
            let other = (a &- c &- b &+ d) &>> 1
            let change = (excess > 0 && other > 0 ? min(excess, other) : excess < 0 && other < 0 ? max(excess, other) : 0) &>> 1
            v[leftUp + i] = a &- change
            v[up + i] = b &+ change
            v[leftDown + i] = c &+ change
            v[down + i] = d &- change
        }
    }

    /// The filter for four values in a line across a border, at the corners of the picture for a square.
    private func filterLine(_ v: JpegXrValues, _ first: Int, _ second: Int, _ third: Int, _ fourth: Int) {
        var a = v[first] &+ v[fourth]
        var b = v[second] &+ v[third]
        var c = v[third] &- ((b &+ 1) &>> 1)
        var d = v[fourth] &- ((a &+ 1) &>> 1)
        if !isOld {
            (a, d) = stretch(a, d)
            (b, c) = stretch(b, c)
        }
        c &-= (d &+ 1) &>> 1
        d &+= (c &+ 1) &>> 1
        d &+= (a &+ 1) &>> 1
        c &+= (b &+ 1) &>> 1
        if isOld {
            a &-= d &- ((d &* 3 &+ 16) &>> 5)
            b &-= c &- ((c &* 3 &+ 16) &>> 5)
            d &+= (a &* 3 &+ 8) &>> 4
            c &+= (b &* 3 &+ 8) &>> 4
            a &+= (d &* 3 &+ 16) &>> 5
            b &+= (c &* 3 &+ 16) &>> 5
        } else {
            a &-= d
            b &-= c
        }
        v[first] = a
        v[second] = b
        v[third] = c
        v[fourth] = d
    }

    /// The filter for two chroma values at a side of the picture.
    private func filterPair(_ v: JpegXrValues, _ first: Int, _ second: Int) {
        if !isOld {
            (v[first], v[second]) = turn(v[first], v[second])
            return
        }
        var b = v[second] &+ ((v[first] &+ 4) &>> 3)
        let a = v[first] &+ ((b &+ 2) &>> 2)
        b &+= (a &+ 4) &>> 3
        v[first] = a
        v[second] = b
    }

    /// The filter for one chroma value of each of four macroblocks.
    private func filterSquare(_ v: JpegXrValues, _ first: Int, _ second: Int, _ third: Int, _ fourth: Int) {
        var a = v[first] &+ v[fourth]
        var b = v[second] &+ v[third]
        var d = v[fourth] &- ((a &+ 1) &>> 1)
        var c = v[third] &- ((b &+ 1) &>> 1)
        if isOld {
            b &+= (a &+ 2) &>> 2
            a &+= (b &+ 1) &>> 1
            b &+= (a &+ 2) &>> 2
        } else {
            (a, b) = turn(a, b)
        }
        d &+= (a &+ 1) &>> 1
        c &+= (b &+ 1) &>> 1
        v[first] = a &- d
        v[second] = b &- c
        v[third] = c
        v[fourth] = d
    }

    private func turn(_ first: Int32, _ second: Int32) -> (Int32, Int32) {
        var a = first
        var b = second &+ ((a &+ 2) &>> 2)
        a &+= (b &+ 1) &>> 1
        a &+= b &>> 5
        a &+= b &>> 9
        a &+= b &>> 13
        b &+= (a &+ 2) &>> 2
        return (a, b)
    }

    private func stretch(_ first: Int32, _ second: Int32) -> (Int32, Int32) {
        var a = first &+ second
        var d = (a &>> 1) &- second
        a &+= (d &* 3) &>> 3
        d &+= (a &* 3) &>> 4
        d &+= a &>> 7
        d &-= a &>> 10
        a &+= (d &* 3 &+ 4) &>> 3
        d &-= a &>> 1
        return (a &+ d, 0 &- d)
    }

    /// The transform of 2 x 2 values.
    @inline(__always)
    private func even(_ v: JpegXrValues, _ first: Int, _ second: Int, _ third: Int, _ fourth: Int, _ rounding: Int32 = 0) {
        let a = v[first] &+ v[fourth]
        let b = v[second] &- v[third]
        let half = (a &- b &+ rounding) &>> 1
        let c = half &- v[fourth]
        let d = half &- v[third]
        v[first] = a &- d
        v[second] = b &+ c
        v[third] = c
        v[fourth] = d
    }

    /// The transform of 2 x 2 values that are rotated in one direction.
    private func odd(_ v: JpegXrValues, _ first: Int, _ second: Int, _ third: Int, _ fourth: Int) {
        var b = v[second] &+ v[fourth]
        var a = v[first] &- v[third]
        var d = v[fourth] &- (b &>> 1)
        var c = v[third] &+ ((a &+ 1) &>> 1)
        a &-= (b &* 3 &+ 4) &>> 3
        b &+= (a &* 3 &+ 4) &>> 3
        c &-= (d &* 3 &+ 4) &>> 3
        d &+= (c &* 3 &+ 4) &>> 3
        c &-= (b &+ 1) &>> 1
        d = ((a &+ 1) &>> 1) &- d
        v[first] = a &- d
        v[second] = b &+ c
        v[third] = c
        v[fourth] = d
    }

    /// The transform of 2 x 2 values that are rotated in both directions.
    private func oddOdd(_ v: JpegXrValues, _ first: Int, _ second: Int, _ third: Int, _ fourth: Int) {
        let d = v[fourth] &+ v[first]
        let c = v[third] &- v[second]
        let halfD = d &>> 1
        let halfC = c &>> 1
        var a = v[first] &- halfD
        var b = v[second] &+ halfC
        a &-= (b &* 3 &+ 3) &>> 3
        b &+= (a &* 3 &+ 3) &>> 2
        a &-= (b &* 3 &+ 4) &>> 3
        b &-= halfC
        a &+= halfD
        v[first] = a
        v[second] = 0 &- b
        v[third] = 0 &- (c &+ b)
        v[fourth] = d &- a
    }
}
