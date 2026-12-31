// Based on LibProsperoPkg - A library for building and inspecting PS5 packages.
// Copyright (C) 2026 SvenGDK
// License: GNU General Public License, version 3
import Foundation
import simd

/// Encodes blocks of 4 x 4 pixels in the texture format BC7. A block has 16 bytes. It stores two end colors, or more of them for groups of pixels, and for each pixel
/// an index of a color between them. There are eight block types: some have many colors on one line, others two or three groups with a line each, or an own index for
/// one of the channels. The encoder tries the ones that fit and takes the best result.
///
/// The steps work on four channels or on all 16 pixels at once. The order of the calculations decides about the last bits of the fractions, and they decide about the
/// result. So it has to stay as it is. An instance is not for several threads at once.
final class Bc7Encoder {
    /// Size of an encoded block.
    static let blockSize = 16

    /// A result with this error or less is good enough, so the slower block types are not tried.
    private static let goodError: Int32 = 2

    private static let groupingCount = 64

    /// The most promising groupings of a type that are tried.
    private static let groupingsToTry = 8

    /// The end colors are improved at most this many times.
    private static let rounds = 3

    /// Place of the end colors for the channel with its own index.
    private static let ownEnds = 6

    private static let smallestAxis: Float = 1e-6
    private static let smallestDivisor: Float = 1e-4

    /// Red, green, blue and alpha.
    private typealias Color = SIMD4<Float>
    private typealias WholeColor = SIMD4<Int32>

    /// One number for each pixel.
    private typealias Numbers = SIMD16<Int32>
    private typealias Fractions = SIMD16<Float>
    private typealias EightFractions = SIMD8<Float>

    /// The lowest bit of the end colors.
    private enum LowBit {
        /// It is a normal part of the color.
        case none
        /// Both end colors of a group have the same one for all channels.
        case perGroup
        /// Each end color has one for all channels.
        case perColor
    }

    private struct BlockType {
        let number: Int
        /// Number of pixel groups.
        let groups: Int
        /// Bits for the number of the grouping.
        let groupingBits: Int
        /// Bits for each color channel, without the common low bit.
        let colorBits: Int
        /// Bits for alpha, or for the channel that has its own index.
        let alphaBits: Int
        /// Bits for the index of a pixel.
        let indexBits: Int
        let lowBit: LowBit

        static let type0 = BlockType(number: 0, groups: 3, groupingBits: 4, colorBits: 4, alphaBits: 0, indexBits: 3, lowBit: .perColor)
        static let type1 = BlockType(number: 1, groups: 2, groupingBits: 6, colorBits: 6, alphaBits: 0, indexBits: 3, lowBit: .perGroup)
        static let type2 = BlockType(number: 2, groups: 3, groupingBits: 6, colorBits: 5, alphaBits: 0, indexBits: 2, lowBit: .none)
        static let type3 = BlockType(number: 3, groups: 2, groupingBits: 6, colorBits: 7, alphaBits: 0, indexBits: 2, lowBit: .perColor)
        static let type4 = BlockType(number: 4, groups: 1, groupingBits: 0, colorBits: 5, alphaBits: 6, indexBits: 2, lowBit: .none)
        static let type5 = BlockType(number: 5, groups: 1, groupingBits: 0, colorBits: 7, alphaBits: 8, indexBits: 2, lowBit: .none)
        static let type6 = BlockType(number: 6, groups: 1, groupingBits: 0, colorBits: 7, alphaBits: 7, indexBits: 4, lowBit: .perColor)
        static let type7 = BlockType(number: 7, groups: 2, groupingBits: 6, colorBits: 5, alphaBits: 5, indexBits: 2, lowBit: .perColor)
    }

    /// The 16 pixels of a block. Without alpha it counts as zero.
    private final class Pixels {
        // The channels with a number for each pixel.
        private(set) var red = Numbers.zero
        private(set) var green = Numbers.zero
        private(set) var blue = Numbers.zero
        private(set) var alpha = Numbers.zero

        /// Sum of the squares of all channels.
        private(set) var squares = Numbers.zero

        /// The color of each pixel.
        let colors = UnsafeMutablePointer<Color>.allocate(capacity: 16)

        deinit { colors.deallocate() }

        func set(_ red: Numbers, _ green: Numbers, _ blue: Numbers, _ alpha: Numbers) {
            self.red = red
            self.green = green
            self.blue = blue
            self.alpha = alpha
            squares = red &* red &+ green &* green &+ blue &* blue &+ alpha &* alpha
            for i in 0..<16 { colors[i] = simd_float(WholeColor(red[i], green[i], blue[i], alpha[i])) }
        }
    }

    /// The best line through the pixels of a group, from the first to the last pixel on it.
    private struct Line {
        var first = Color.zero
        var second = Color.zero

        /// Sum of the colors of the pixels.
        var sum = WholeColor.zero

        /// Number of the block with these pixels.
        var block = 0
    }

    private let tables = Bc7Groups.all

    private let pixels = Pixels()

    /// The same pixels without alpha, for the block types that only have colors.
    private let opaquePixels = Pixels()

    // The pixels after one color changed places with alpha, and the channel that has its own index.
    private let otherPixels = Pixels()
    private var ownValues = Numbers.zero
    private var otherLine = Line()
    private var ownFirst: Float = 0
    private var ownSecond: Float = 0

    // Two end colors for each group, and an index for each pixel. The last two end colors and the second indices belong to the channel with its own index.
    private let ends = UnsafeMutablePointer<WholeColor>.allocate(capacity: 8)
    private let indices = UnsafeMutablePointer<Numbers>.allocate(capacity: 2)
    private let bestEnds = UnsafeMutablePointer<WholeColor>.allocate(capacity: 8)
    private let bestIndices = UnsafeMutablePointer<Numbers>.allocate(capacity: 2)

    // What the best result uses.
    private var type = BlockType.type6
    private var grouping = 0
    private var rotation = 0
    private var isSwapped = false
    private var error: Int32 = 0

    /// Number of the current block, for the lines that are known already.
    private var block = 0
    private let lines = UnsafeMutablePointer<Line>.allocate(capacity: Bc7Groups.count)

    // Memory for the ranking of the groupings.
    private let rowSums = UnsafeMutablePointer<Fractions>.allocate(capacity: 4 * 16)
    private let groupSums = UnsafeMutablePointer<Fractions>.allocate(capacity: 3 * groupingCount)
    private let losses = UnsafeMutablePointer<Float>.allocate(capacity: groupingCount)
    private let order = UnsafeMutablePointer<UInt8>.allocate(capacity: groupingCount)

    init() {
        ends.initialize(repeating: .zero, count: 8)
        indices.initialize(repeating: .zero, count: 2)
        bestEnds.initialize(repeating: .zero, count: 8)
        bestIndices.initialize(repeating: .zero, count: 2)
        lines.initialize(repeating: Line(), count: Bc7Groups.count)
        rowSums.initialize(repeating: .zero, count: 4 * 16)
        groupSums.initialize(repeating: .zero, count: 3 * Self.groupingCount)
    }

    deinit {
        ends.deallocate()
        indices.deallocate()
        bestEnds.deallocate()
        bestIndices.deallocate()
        lines.deallocate()
        rowSums.deallocate()
        groupSums.deallocate()
        losses.deallocate()
        order.deallocate()
    }

    /// Encodes a block of 16 pixels with alpha, red, green and blue from the highest to the lowest byte.
    /// - Parameter target: Gets the ``blockSize`` bytes.
    func encode(_ colors: SIMD16<UInt32>, _ target: UnsafeMutableRawPointer) {
        block += 1
        error = Int32.max
        let differences = colors ^ SIMD16(repeating: colors[0])
        if simd_reduce_max(differences) == 0 {
            useOneColor(colors[0])
        } else {
            let numbers = Numbers(truncatingIfNeeded: colors)
            let red = numbers &>> 16 & 255
            let green = numbers &>> 8 & 255
            let blue = numbers & 255
            let alpha = Numbers(truncatingIfNeeded: colors &>> 24)
            pixels.set(red, green, blue, alpha)
            let isOpaque = simd_reduce_min(colors) >= 0xFF00_0000
            if isOpaque { opaquePixels.set(red, green, blue, .zero) }
            findBest(isOpaque)
        }
        write(target)
    }

    /// All pixels get the index 1 of type 5, whose colors can have every value.
    private func useOneColor(_ color: UInt32) {
        type = .type5
        grouping = 0
        rotation = 0
        isSwapped = false
        let ends = Self.endsOfValue
        let red = Int(color >> 16 & 255)
        let green = Int(color >> 8 & 255)
        let blue = Int(color & 255)
        for end in 0..<2 {
            bestEnds[end] = WholeColor(Int32(ends[2 * red + end]), Int32(ends[2 * green + end]), Int32(ends[2 * blue + end]), 0)
            bestEnds[Self.ownEnds + end].x = Int32(color >> 24)
        }
        bestIndices[0] = Numbers(repeating: 1)
        bestIndices[1] = .zero
    }

    /// Tries the block types until the result is good enough.
    private func findBest(_ isOpaque: Bool) {
        tryGrouping(.type6, 0)
        var turn = 0
        while turn < 4 && error > Self.goodError {
            rotate(turn)
            tryOwnIndex(.type5, turn, false)
            tryOwnIndex(.type4, turn, false)
            tryOwnIndex(.type4, turn, true)
            turn += 1
        }

        if error > Self.goodError {
            rankGroupings(2)
            // The types with many bits for the colors have no alpha.
            tryGroupings(isOpaque ? .type1 : .type7)
            if isOpaque { tryGroupings(.type3) }
        }
        if error > Self.goodError && isOpaque {
            rankGroupings(3)
            tryGroupings(.type2)
            tryGroupings(.type0)
        }
    }

    // MARK: Block types with groups

    /// Tries the best groupings of ``rankGroupings``.
    private func tryGroupings(_ type: BlockType) {
        var tried = 0
        var i = 0
        while i < Self.groupingCount && tried < Self.groupingsToTry && error > Self.goodError {
            let grouping = Int(order[i])
            i += 1
            if grouping >= 1 << type.groupingBits { continue }
            tryGrouping(type, grouping)
            tried += 1
        }
    }

    private func tryGrouping(_ type: BlockType, _ grouping: Int) {
        let hasAlpha = type.alphaBits > 0
        let pixels = hasAlpha ? pixels : opaquePixels
        let first = Bc7Groups.first(type.groups, grouping)
        var sum: Int32 = 0
        var group = 0
        while group < type.groups && sum < error {
            // Several types try the same groupings.
            if lines[first + group].block != block { lines[first + group] = findLine(pixels, first + group) }
            sum += fitLine(pixels, first + group, lines[first + group], type.colorBits, type.lowBit, type.indexBits, hasAlpha, group * 2)
            group += 1
        }
        keep(type, grouping, 0, false, sum)
    }

    private func keep(_ type: BlockType, _ grouping: Int, _ rotation: Int, _ isSwapped: Bool, _ error: Int32) {
        if error >= self.error { return }
        self.type = type
        self.grouping = grouping
        self.rotation = rotation
        self.isSwapped = isSwapped
        self.error = error
        bestEnds.update(from: ends, count: 8)
        bestIndices.update(from: indices, count: 2)
    }

    /// Sorts the groupings by the distance of the pixels from the best line of their group. That is much faster than trying all of them.
    ///
    /// The products of the channels are added up for each group. They are whole numbers with at most 20 bits, so the fractions are exact. The sums of every selection of
    /// pixels in a row are made first, so a group only needs one of them from each row.
    private func rankGroupings(_ groups: Int) {
        for row in 0..<4 {
            let sums = rowSums + 16 * row
            for column in 0..<4 {
                let single = 1 << column
                sums[single] = Self.sums(pixels.colors[row * 4 + column])
                // All selections with this pixel and the ones in front of it.
                for others in 1..<single { sums[single + others] = sums[single] + sums[others] }
            }
        }

        let all = sumsOf(0xFFFF)
        let first = groupSums
        let second = groupSums + Self.groupingCount
        let third = groupSums + 2 * Self.groupingCount
        for number in 0..<Self.groupingCount {
            let selections = tables.selections + 3 * number
            second[number] = sumsOf(selections[groups == 2 ? 0 : 1])
            first[number] = all - second[number]
            if groups == 3 {
                third[number] = sumsOf(selections[2])
                first[number] -= third[number]
            }
            order[number] = UInt8(number)
        }
        for number in stride(from: 0, to: Self.groupingCount, by: 8) {
            var loss = Self.lossesOf(first + number) + Self.lossesOf(second + number)
            if groups == 3 { loss += Self.lossesOf(third + number) }
            UnsafeMutableRawPointer(losses + number).storeBytes(of: loss, as: EightFractions.self)
        }
        PairSort.sort(losses, order, Self.groupingCount)
    }

    /// The products of the channels with each other, then the channels themselves and 1.
    @inline(__always)
    private static func sums(_ color: Color) -> Fractions {
        let red = color.x
        let green = color.y
        let blue = color.z
        let alpha = color.w
        return Fractions(
            red * red, red * green, red * blue, red * alpha, green * green, green * blue, green * alpha, blue * blue, blue * alpha, alpha * alpha,
            red, green, blue, alpha, 1, 0)
    }

    /// The sums for the pixels of a group.
    /// - Parameter selection: Bit n stands for pixel n.
    @inline(__always)
    private func sumsOf(_ selection: UInt16) -> Fractions {
        let pixels = Int(selection)
        let upper = rowSums[pixels & 15] + rowSums[16 &+ pixels &>> 4 & 15]
        let lower = rowSums[32 &+ pixels &>> 8 & 15] + rowSums[48 &+ pixels &>> 12]
        return upper + lower
    }

    /// The squared distances of the pixels of eight groups from their best lines.
    private static func lossesOf(_ groups: UnsafePointer<Fractions>) -> EightFractions {
        let sums = UnsafeRawPointer(groups).assumingMemoryBound(to: Float.self)
        let rr = eight(sums), rg = eight(sums + 1), rb = eight(sums + 2), ra = eight(sums + 3), gg = eight(sums + 4)
        let gb = eight(sums + 5), ga = eight(sums + 6), bb = eight(sums + 7), ba = eight(sums + 8), aa = eight(sums + 9)
        let red = eight(sums + 10), green = eight(sums + 11), blue = eight(sums + 12), alpha = eight(sums + 13), count = eight(sums + 14)
        let redMean = red / count, greenMean = green / count, blueMean = blue / count, alphaMean = alpha / count

        // Row k of the matrix has the products with the channel k. Both halves of it differ a little, because the numbers are rounded.
        let m00 = rr - red * redMean, m01 = rg - green * redMean, m02 = rb - blue * redMean, m03 = ra - alpha * redMean
        let m10 = rg - red * greenMean, m11 = gg - green * greenMean, m12 = gb - blue * greenMean, m13 = ga - alpha * greenMean
        let m20 = rb - red * blueMean, m21 = gb - green * blueMean, m22 = bb - blue * blueMean, m23 = ba - alpha * blueMean
        let m30 = ra - red * alphaMean, m31 = ga - green * alphaMean, m32 = ba - blue * alphaMean, m33 = aa - alpha * alphaMean

        // The main direction of the colors. It starts with the row of the largest channel.
        let all = m00 + m11 + m22 + m33
        var x = m00, y = m01, z = m02, w = m03
        var largest = m00
        @inline(__always) func start(_ channel: EightFractions, _ a: EightFractions, _ b: EightFractions, _ c: EightFractions, _ d: EightFractions) {
            let isLarger = unsafeBitCast(channel .> largest, to: SIMD8<Int32>.self)
            largest = simd_select(largest, channel, isLarger)
            x = simd_select(x, a, isLarger)
            y = simd_select(y, b, isLarger)
            z = simd_select(z, c, isLarger)
            w = simd_select(w, d, isLarger)
        }
        start(m11, m10, m11, m12, m13)
        start(m22, m20, m21, m22, m23)
        start(m33, m30, m31, m32, m33)

        // Groups without a direction keep the complete distance. Their other numbers are not used.
        var hasNone = SIMD8<Int32>.zero
        for _ in 0..<3 {
            let most = simd_max(simd_max(simd_abs(x), simd_abs(y)), simd_max(simd_abs(z), simd_abs(w)))
            hasNone |= unsafeBitCast(most .< EightFractions(repeating: smallestAxis), to: SIMD8<Int32>.self)
            let vx = x / most, vy = y / most, vz = z / most, vw = w / most
            x = (m00 * vx + m01 * vy) + (m02 * vz + m03 * vw)
            y = (m10 * vx + m11 * vy) + (m12 * vz + m13 * vw)
            z = (m20 * vx + m21 * vy) + (m22 * vz + m23 * vw)
            w = (m30 * vx + m31 * vy) + (m32 * vz + m33 * vw)
        }
        let length = (x * x + y * y) + (z * z + w * w)
        hasNone |= ~unsafeBitCast(length .> EightFractions(repeating: 0), to: SIMD8<Int32>.self)
        let px = (m00 * x + m01 * y) + (m02 * z + m03 * w)
        let py = (m10 * x + m11 * y) + (m12 * z + m13 * w)
        let pz = (m20 * x + m21 * y) + (m22 * z + m23 * w)
        let pw = (m30 * x + m31 * y) + (m32 * z + m33 * w)
        let rest = all - ((px * x + py * y) + (pz * z + pw * w)) / length
        return simd_select(simd_max(rest, EightFractions(repeating: 0)), all, hasNone)
    }

    /// The same number of eight groups.
    @inline(__always)
    private static func eight(_ sums: UnsafePointer<Float>) -> EightFractions {
        EightFractions(sums[0], sums[16], sums[32], sums[48], sums[64], sums[80], sums[96], sums[112])
    }

    @inline(__always)
    private static func product(_ a: Color, _ b: Color, _ c: Color, _ d: Color, _ v: Color) -> Color { (a * v.x + b * v.y) + (c * v.z + d * v.w) }

    @inline(__always)
    private static func total(_ v: Color) -> Float { (v.x + v.y) + (v.z + v.w) }

    // MARK: Block types where one channel has its own index

    /// Exchanges alpha with red, green or blue, or with nothing.
    private func rotate(_ rotation: Int) {
        switch rotation {
        case 0:
            otherPixels.set(pixels.red, pixels.green, pixels.blue, .zero)
            ownValues = pixels.alpha
        case 1:
            otherPixels.set(pixels.alpha, pixels.green, pixels.blue, .zero)
            ownValues = pixels.red
        case 2:
            otherPixels.set(pixels.red, pixels.alpha, pixels.blue, .zero)
            ownValues = pixels.green
        default:
            otherPixels.set(pixels.red, pixels.green, pixels.alpha, .zero)
            ownValues = pixels.blue
        }
        otherLine = findLine(otherPixels, 0)
        (ownFirst, ownSecond) = findRange()
    }

    private func tryOwnIndex(_ type: BlockType, _ rotation: Int, _ isSwapped: Bool) {
        let other = type.number == 4 ? 3 : 2
        var sum = fitLine(otherPixels, 0, otherLine, type.colorBits, .none, isSwapped ? other : type.indexBits, false, 0)
        if sum < error { sum += fitValues(type.alphaBits, isSwapped ? type.indexBits : other) }
        keep(type, 0, rotation, isSwapped, sum)
    }

    // MARK: The colors on a line

    /// Finds two end colors and the best index of each pixel. Returns the squared error.
    /// - Parameters:
    ///   - group: The pixels, see ``Bc7Groups``.
    ///   - colorBits: Bits of a channel without the common low bit.
    ///   - hasAlpha: False when alpha does not count.
    ///   - endsAt: Place of the end colors in ``ends``.
    private func fitLine(
        _ pixels: Pixels, _ group: Int, _ line: Line, _ colorBits: Int, _ lowBit: LowBit, _ indexBits: Int, _ hasAlpha: Bool, _ endsAt: Int
    ) -> Int32 {
        var best = Int32.max
        let bits = lowBit == .none ? colorBits : colorBits + 1
        let mask = tables.masks[group]
        var first = line.first
        var second = line.second
        var round = 0
        while round < Self.rounds && best > 0 {
            var from: WholeColor
            var to: WholeColor
            if lowBit == .none {
                from = Self.round(first, bits, 1, 0)
                to = Self.round(second, bits, 1, 0)
            } else {
                from = Self.round(first, bits, 2, 0)
                to = Self.round(second, bits, 2, 0)
                let odd = Self.round(first, bits, 2, 1)
                let otherOdd = Self.round(second, bits, 2, 1)
                let loss = Self.loss(first, from, bits, hasAlpha)
                let oddLoss = Self.loss(first, odd, bits, hasAlpha)
                let otherLoss = Self.loss(second, to, bits, hasAlpha)
                let otherOddLoss = Self.loss(second, otherOdd, bits, hasAlpha)
                if lowBit == .perGroup {
                    if oddLoss + otherOddLoss < loss + otherLoss {
                        from = odd
                        to = otherOdd
                    }
                } else {
                    if oddLoss < loss { from = odd }
                    if otherOddLoss < otherLoss { to = otherOdd }
                }
            }
            let (sum, newIndices) = Self.findIndices(pixels, mask, hasAlpha, Self.expand(from, bits), Self.expand(to, bits), indexBits)
            if sum >= best { break }
            best = sum
            ends[endsAt] = from
            ends[endsAt + 1] = to
            indices[0] = (indices[0] & ~mask) | (newIndices & mask)
            if !Self.improve(pixels, mask, tables.sizes[group], line.sum, newIndices, indexBits, &first, &second) { break }
            round += 1
        }
        return best
    }

    /// The line through the pixels with the smallest distance, from the first to the last pixel on it.
    private func findLine(_ pixels: Pixels, _ group: Int) -> Line {
        let mask = tables.masks[group]
        let members = tables.members + 16 * group
        let count = Int(tables.sizes[group])
        var line = Line(block: block)
        line.sum = Self.sums(pixels.red & mask, pixels.green & mask, pixels.blue & mask, pixels.alpha & mask)
        let mean = simd_float(line.sum) / Float(count)

        // The products of all channels with each of them.
        var a = Color.zero
        var b = Color.zero
        var c = Color.zero
        var d = Color.zero
        for i in 0..<count {
            let distance = pixels.colors[Int(members[i])] - mean
            a += distance * distance.x
            b += distance * distance.y
            c += distance * distance.z
            d += distance * distance.w
        }

        // The main direction of the colors. It starts with the row of the largest channel.
        var axis = a
        var largest = a.x
        if b.y > largest {
            largest = b.y
            axis = b
        }
        if c.z > largest {
            largest = c.z
            axis = c
        }
        if d.w > largest { axis = d }
        for _ in 0..<4 {
            let most = simd_reduce_max(simd_abs(axis))
            if most < Self.smallestAxis {
                axis = .zero
                break
            }
            axis = Self.product(a, b, c, d, axis / most)
        }

        let length = Self.total(axis * axis)
        if length == 0 {
            // Everything has the same color.
            line.first = Self.limit(mean)
            line.second = line.first
            return line
        }
        let red = (simd_float(pixels.red) - mean.x) * axis.x
        let green = (simd_float(pixels.green) - mean.y) * axis.y
        let blue = (simd_float(pixels.blue) - mean.z) * axis.z
        let alpha = (simd_float(pixels.alpha) - mean.w) * axis.w
        let all = ((red + green) + (blue + alpha)) / length
        // The place of the mean is 0. The pixels of other groups get it, too, so they do not count.
        let places = unsafeBitCast(unsafeBitCast(all, to: Numbers.self) & mask, to: Fractions.self)
        line.first = Self.limit(mean + axis * min(0, simd_reduce_min(places)))
        line.second = Self.limit(mean + axis * max(0, simd_reduce_max(places)))
        return line
    }

    @inline(__always)
    private static func limit(_ color: Color) -> Color { simd_clamp(color, Color(repeating: 0), Color(repeating: 255)) }

    /// The nearest numbers with fewer bits that are `rest` more than a multiple of `step`.
    @inline(__always)
    private static func round(_ color: Color, _ bits: Int, _ step: Int32, _ rest: Int32) -> WholeColor {
        let most = Int32(1) &<< Int32(truncatingIfNeeded: bits) &- 1
        // This is never below 0, so cutting the number off gives the next lower one.
        let steps = simd_int((color * (Float(most) / 255) - Float(rest)) / Float(step) + 0.5)
        return simd_min(steps &* step &+ rest, WholeColor(repeating: most &- step &+ 1 &+ rest))
    }

    /// A color with fewer bits as one with 8 bits.
    @inline(__always)
    private static func expand(_ color: WholeColor, _ bits: Int) -> WholeColor {
        let bits = Int32(truncatingIfNeeded: bits)
        return color &<< WholeColor(repeating: 8 &- bits) | color &>> WholeColor(repeating: 2 &* bits &- 8)
    }

    @inline(__always)
    private static func loss(_ color: Color, _ rounded: WholeColor, _ bits: Int, _ hasAlpha: Bool) -> Float {
        let distance = color - simd_float(expand(rounded, bits))
        let squares = distance * distance
        return hasAlpha ? total(squares) : (squares.x + squares.y) + squares.z
    }

    /// The sums of four lists.
    @inline(__always)
    private static func sums(_ a: Numbers, _ b: Numbers, _ c: Numbers, _ d: Numbers) -> WholeColor {
        WholeColor(simd_reduce_add(a), simd_reduce_add(b), simd_reduce_add(c), simd_reduce_add(d))
    }

    /// Finds the nearest color on the line for each pixel. Returns the squared error of the group and the indices. The squared distance of two colors is the sum of both
    /// squares without twice the products of their channels.
    @inline(__always)
    private static func findIndices(
        _ pixels: Pixels, _ mask: Numbers, _ hasAlpha: Bool, _ from: WholeColor, _ to: WholeColor, _ indexBits: Int
    ) -> (Int32, Numbers) {
        let red = pixels.red
        let green = pixels.green
        let blue = pixels.blue
        let alpha = pixels.alpha
        let start = from &* 64 &+ 32
        let step = to &- from
        var best = Numbers(repeating: .max)
        for i in 0..<(1 << indexBits) {
            var color = (start &+ step &* weightOf(Int32(i), indexBits)) &>> 6
            if !hasAlpha { color.w = 0 }
            let squares = color &* color
            // The lowest four bits have the index, so the first one of several colors with the same distance wins.
            let constant = (squares.x &+ squares.y &+ squares.z &+ squares.w) &<< 4 &+ Int32(i)
            let double = color &<< 5
            let products = red &* double.x &+ green &* double.y &+ blue &* double.z &+ alpha &* double.w
            best = simd_min(best, constant &- products)
        }
        let distances = best &>> 4 &+ pixels.squares
        return (simd_reduce_add(distances & mask), best & 15)
    }

    /// How much of the second end color a pixel has, in 1/64: the index divided by the largest one.
    @inline(__always)
    private static func weightOf(_ index: Int32, _ indexBits: Int) -> Int32 { (index &* partOfIndex(indexBits) &+ 0x8000) &>> 16 }

    @inline(__always)
    private static func partOfIndex(_ indexBits: Int) -> Int32 { indexBits == 2 ? 1_398_101 : indexBits == 3 ? 599_186 : 279_620 }

    /// Finds better end colors for the indices. Returns false when all pixels have the same index.
    /// - Parameter sum: Sum of the colors of the group.
    @inline(__always)
    private static func improve(
        _ pixels: Pixels, _ mask: Numbers, _ count: Int32, _ sum: WholeColor, _ indices: Numbers, _ indexBits: Int, _ first: inout Color, _ second: inout Color
    ) -> Bool {
        // All sums are whole numbers of 1/64 or 1/4096.
        let weights = (indices &* partOfIndex(indexBits) &+ 0x8000) &>> 16 & mask
        let sums = sums(pixels.red &* weights, pixels.green &* weights, pixels.blue &* weights, pixels.alpha &* weights)
        guard let parts = Parts(count, simd_reduce_add(weights), simd_reduce_add(weights &* weights)) else { return false }
        let toFirst = simd_float(sum &* 64 &- sums) / 64
        let toSecond = simd_float(sums) / 64
        first = limit((toFirst * parts.second - toSecond * parts.both) / parts.divisor)
        second = limit((toSecond * parts.first - toFirst * parts.both) / parts.divisor)
        return true
    }

    /// The sums of the squares and products of the parts that both ends have of the pixels.
    private struct Parts {
        let first: Float
        let second: Float
        let both: Float
        let divisor: Float

        /// Nil when all pixels have the same index.
        @inline(__always) init?(_ count: Int32, _ weights: Int32, _ squares: Int32) {
            first = Float(4096 &* count &- 128 &* weights &+ squares) / 4096
            second = Float(squares) / 4096
            both = Float(64 &* weights &- squares) / 4096
            divisor = first * second - both * both
            if divisor < smallestDivisor { return nil }
        }
    }

    /// The first and the last value of the channel with its own index, the same way as ``findLine``.
    private func findRange() -> (Float, Float) {
        let center = Float(simd_reduce_add(ownValues)) / 16
        let distances = simd_float(ownValues) - center
        let products = distances * distances
        var squares: Float = 0
        for i in 0..<16 { squares += products[i] }
        let length = squares * squares
        if !(squares >= Self.smallestAxis && length != 0) { return (center, center) }
        let places = distances * squares / length
        let start = min(0, simd_reduce_min(places))
        let end = max(0, simd_reduce_max(places))
        return (Self.limit(center + squares * start), Self.limit(center + squares * end))
    }

    @inline(__always)
    private static func limit(_ value: Float) -> Float { min(max(value, 0), 255) }

    /// The same as ``fitLine`` for the channel with its own index. All pixels belong to it.
    private func fitValues(_ bits: Int, _ indexBits: Int) -> Int32 {
        let values = ownValues
        let sum = simd_reduce_add(values)
        var first = ownFirst
        var second = ownSecond
        var best = Int32.max
        var round = 0
        while round < Self.rounds && best > 0 {
            let ends = Self.round(Color(first, second, 0, 0), bits, 1, 0)
            let expanded = Self.expand(ends, bits)
            var nearest = Numbers(repeating: .max)
            for i in 0..<(1 << indexBits) {
                let value = (expanded.x &* 64 &+ 32 &+ (expanded.y &- expanded.x) &* Self.weightOf(Int32(i), indexBits)) &>> 6
                let difference = values &- value
                nearest = simd_min(nearest, (difference &* difference) &<< 4 &+ Int32(i))
            }
            let error = simd_reduce_add(nearest &>> 4)
            if error >= best { break }
            best = error
            let newIndices = nearest & 15
            self.ends[Self.ownEnds].x = ends.x
            self.ends[Self.ownEnds + 1].x = ends.y
            indices[1] = newIndices

            let weights = (newIndices &* Self.partOfIndex(indexBits) &+ 0x8000) &>> 16
            guard let parts = Parts(16, simd_reduce_add(weights), simd_reduce_add(weights &* weights)) else { break }
            let products = simd_reduce_add(values &* weights)
            let toFirst = Float(64 &* sum &- products) / 64
            let toSecond = Float(products) / 64
            first = Self.limit((toFirst * parts.second - toSecond * parts.both) / parts.divisor)
            second = Self.limit((toSecond * parts.first - toFirst * parts.both) / parts.divisor)
            round += 1
        }
        return best
    }

    // MARK: Writing

    /// Collects the 128 bits of a block, the lowest first.
    private struct Bits {
        var low: UInt64 = 0
        var high: UInt64 = 0
        var position: UInt64 = 0

        @inline(__always) mutating func put(_ number: Int32, _ count: Int) {
            let value = UInt64(UInt32(bitPattern: number))
            if position < 64 {
                low |= value &<< position
                if position &+ UInt64(count) > 64 { high |= value &>> (64 &- position) }
            } else {
                high |= value &<< (position &- 64)
            }
            position &+= UInt64(count)
        }
    }

    private func write(_ target: UnsafeMutableRawPointer) {
        let type = type
        let hasOwnIndex = type.number == 4 || type.number == 5
        let colorIndexBits = type.number == 4 && isSwapped ? 3 : type.indexBits
        let ownIndexBits = type.number == 4 && !isSwapped ? 3 : 2
        let groups = Bc7Groups.first(type.groups, grouping)
        for group in 0..<type.groups { clearFirstBit(groups + group, colorIndexBits, group * 2, 0) }
        if hasOwnIndex { clearFirstBit(groups, ownIndexBits, Self.ownEnds, 1) }

        var bits = Bits()
        bits.put(1 << Int32(type.number), type.number + 1)
        bits.put(Int32(grouping), type.groupingBits)
        if hasOwnIndex { bits.put(Int32(rotation), 2) }
        if type.number == 4 { bits.put(isSwapped ? 1 : 0, 1) }

        let lowBits: Int32 = type.lowBit == .none ? 0 : 1
        for channel in 0..<(type.alphaBits > 0 && !hasOwnIndex ? 4 : 3) {
            for i in 0..<(2 * type.groups) { bits.put(bestEnds[i][channel] >> lowBits, type.colorBits) }
        }
        if hasOwnIndex {
            bits.put(bestEnds[Self.ownEnds].x, type.alphaBits)
            bits.put(bestEnds[Self.ownEnds + 1].x, type.alphaBits)
        }
        if type.lowBit != .none {
            for i in stride(from: 0, to: 2 * type.groups, by: type.lowBit == .perGroup ? 2 : 1) { bits.put(bestEnds[i].x & 1, 1) }
        }

        // The indices with fewer bits come first.
        let isOwnFirst = hasOwnIndex && isSwapped
        putIndices(groups, isOwnFirst ? 1 : 0, isOwnFirst ? ownIndexBits : colorIndexBits, &bits)
        if hasOwnIndex { putIndices(groups, isOwnFirst ? 0 : 1, isOwnFirst ? colorIndexBits : ownIndexBits, &bits) }

        target.storeBytes(of: bits.low.littleEndian, as: UInt64.self)
        target.storeBytes(of: bits.high.littleEndian, toByteOffset: 8, as: UInt64.self)
    }

    /// The first bit of an index is not stored for the first pixel of each group.
    private func putIndices(_ groups: Int, _ indicesAt: Int, _ count: Int, _ bits: inout Bits) {
        let indices = UnsafeRawPointer(bestIndices + indicesAt).assumingMemoryBound(to: Int32.self)
        for i in 0..<16 { bits.put(indices[i], tables.isFirst(i, groups, type.groups) ? count - 1 : count) }
    }

    /// Exchanges the end colors of a group when the first bit that is not stored would be 1.
    private func clearFirstBit(_ group: Int, _ indexBits: Int, _ endsAt: Int, _ indicesAt: Int) {
        let most = Int32(1 << indexBits - 1)
        let indices = bestIndices[indicesAt]
        if indices[Int(tables.firstPixels[group])] <= most / 2 { return }
        swap(&bestEnds[endsAt], &bestEnds[endsAt + 1])
        let mask = tables.masks[group]
        bestIndices[indicesAt] = (indices & ~mask) | ((most &- indices) & mask)
    }

    /// End colors of one channel whose color for the index 1 has the value. They have 7 bits and are stored one behind the other.
    private static let endsOfValue: UnsafePointer<UInt8> = {
        var ends = [UInt8](repeating: 0, count: 512)
        let weight = Int(weightOf(1, 2))
        for first in 0..<128 {
            for second in 0..<128 {
                let value = ((64 - weight) * (first << 1 | first >> 6) + weight * (second << 1 | second >> 6) + 32) >> 6
                ends[2 * value] = UInt8(first)
                ends[2 * value + 1] = UInt8(second)
            }
        }
        return permanentTable(ends).baseAddress!
    }()
}

/// The groups of pixels that the format knows. The group 0 has all pixels. Behind it are the ones of all groupings with two groups, then of those with three.
private struct Bc7Groups: @unchecked Sendable {
    static let count = 1 + 64 * 2 + 64 * 3
    static let all = Bc7Groups()

    /// The place of the first group of a grouping.
    @inline(__always) static func first(_ groups: Int, _ grouping: Int) -> Int { groups == 1 ? 0 : groups == 2 ? 1 + 2 * grouping : 129 + 3 * grouping }

    /// All bits are set for the pixels of a group.
    let masks: UnsafePointer<SIMD16<Int32>>

    /// The numbers of the pixels in a group, 16 places for each one.
    let members: UnsafePointer<UInt8>
    let sizes: UnsafePointer<Int32>

    /// The pixel of a group whose index is stored without its first bit.
    let firstPixels: UnsafePointer<UInt8>

    /// The second group of the groupings with two groups, and the second and the third one of those with three. Bit n stands for pixel n.
    let selections: UnsafePointer<UInt16>

    /// True for a pixel whose index is stored without its first bit.
    /// - Parameter first: Place of the first one of `count` groups.
    @inline(__always) func isFirst(_ pixel: Int, _ first: Int, _ count: Int) -> Bool {
        for group in first..<(first + count) where Int(firstPixels[group]) == pixel { return true }
        return false
    }

    private init() {
        var masks: [SIMD16<Int32>] = []
        var members: [UInt8] = []
        var sizes: [Int32] = []
        var selections: [UInt16] = []
        func add(_ selection: UInt16) {
            let pixels = (0..<16).filter { selection >> $0 & 1 != 0 }
            var mask = SIMD16<Int32>.zero
            for pixel in pixels { mask[pixel] = -1 }
            masks.append(mask)
            members += pixels.map { UInt8($0) } + [UInt8](repeating: 0, count: 16 - pixels.count)
            sizes.append(Int32(pixels.count))
        }
        func selection(_ grouping: Int, _ group: UInt32) -> UInt16 {
            (0..<16).reduce(0) { $0 | (Self.threeGroups[grouping] >> UInt32(2 * $1) & 3 == group ? 1 << UInt16($1) : 0) }
        }
        add(0xFFFF)
        for second in Self.twoGroups {
            add(~second)
            add(second)
        }
        for grouping in 0..<64 {
            for group in 0..<3 { add(selection(grouping, UInt32(group))) }
            selections += [Self.twoGroups[grouping], selection(grouping, 1), selection(grouping, 2)]
        }
        self.masks = permanentTable(masks).baseAddress!
        self.members = permanentTable(members).baseAddress!
        self.sizes = permanentTable(sizes).baseAddress!
        self.selections = permanentTable(selections).baseAddress!
        var firstPixels: [UInt8] = [0]
        for second in Self.secondOfTwo { firstPixels += [0, second] }
        for (second, third) in zip(Self.secondOfThree, Self.thirdOfThree) { firstPixels += [0, second, third] }
        self.firstPixels = permanentTable(firstPixels).baseAddress!
    }

    /// The groupings with two groups. Bit n is the group of pixel n.
    private static let twoGroups: [UInt16] = [
        0xCCCC, 0x8888, 0xEEEE, 0xECC8, 0xC880, 0xFEEC, 0xFEC8, 0xEC80, 0xC800, 0xFFEC, 0xFE80, 0xE800, 0xFFE8, 0xFF00, 0xFFF0, 0xF000,
        0xF710, 0x008E, 0x7100, 0x08CE, 0x008C, 0x7310, 0x3100, 0x8CCE, 0x088C, 0x3110, 0x6666, 0x366C, 0x17E8, 0x0FF0, 0x718E, 0x399C,
        0xAAAA, 0xF0F0, 0x5A5A, 0x33CC, 0x3C3C, 0x55AA, 0x9696, 0xA55A, 0x73CE, 0x13C8, 0x324C, 0x3BDC, 0x6996, 0xC33C, 0x9966, 0x0660,
        0x0272, 0x04E4, 0x4E40, 0x2720, 0xC936, 0x936C, 0x39C6, 0x639C, 0x9336, 0x9CC6, 0x817E, 0xE718, 0xCCF0, 0x0FCC, 0x7744, 0xEE22,
    ]

    /// The groupings with three groups. The group of pixel n has the bits 2n and 2n + 1.
    private static let threeGroups: [UInt32] = [
        0xAA685050, 0x6A5A5040, 0x5A5A4200, 0x5450A0A8, 0xA5A50000, 0xA0A05050, 0x5555A0A0, 0x5A5A5050,
        0xAA550000, 0xAA555500, 0xAAAA5500, 0x90909090, 0x94949494, 0xA4A4A4A4, 0xA9A59450, 0x2A0A4250,
        0xA5945040, 0x0A425054, 0xA5A5A500, 0x55A0A0A0, 0xA8A85454, 0x6A6A4040, 0xA4A45000, 0x1A1A0500,
        0x0050A4A4, 0xAAA59090, 0x14696914, 0x69691400, 0xA08585A0, 0xAA821414, 0x50A4A450, 0x6A5A0200,
        0xA9A58000, 0x5090A0A8, 0xA8A09050, 0x24242424, 0x00AA5500, 0x24924924, 0x24499224, 0x50A50A50,
        0x500AA550, 0xAAAA4444, 0x66660000, 0xA5A0A5A0, 0x50A050A0, 0x69286928, 0x44AAAA44, 0x66666600,
        0xAA444444, 0x54A854A8, 0x95809580, 0x96969600, 0xA85454A8, 0x80959580, 0xAA141414, 0x96960000,
        0xAAAA1414, 0xA05050A0, 0xA0A5A5A0, 0x96000000, 0x40804080, 0xA9A8A9A8, 0xAAAAAA44, 0x2A4A5254,
    ]

    // The first bit of an index is not stored for one pixel of each group. In the first group it is pixel 0.
    private static let secondOfTwo: [UInt8] = [
        15, 15, 15, 15, 15, 15, 15, 15, 15, 15, 15, 15, 15, 15, 15, 15, 15, 2, 8, 2, 2, 8, 8, 15, 2, 8, 2, 2, 8, 8, 2, 2,
        15, 15, 6, 8, 2, 8, 15, 15, 2, 8, 2, 2, 2, 15, 15, 6, 6, 2, 6, 8, 15, 15, 2, 2, 15, 15, 15, 15, 15, 2, 2, 15,
    ]
    private static let secondOfThree: [UInt8] = [
        3, 3, 15, 15, 8, 3, 15, 15, 8, 8, 6, 6, 6, 5, 3, 3, 3, 3, 8, 15, 3, 3, 6, 10, 5, 8, 8, 6, 8, 5, 15, 15,
        8, 15, 3, 5, 6, 10, 8, 15, 15, 3, 15, 5, 15, 15, 15, 15, 3, 15, 5, 5, 5, 8, 5, 10, 5, 10, 8, 13, 15, 12, 3, 3,
    ]
    private static let thirdOfThree: [UInt8] = [
        15, 8, 8, 3, 15, 15, 3, 8, 15, 15, 15, 15, 15, 15, 15, 8, 15, 8, 15, 3, 15, 8, 15, 8, 3, 15, 6, 10, 15, 15, 10, 8,
        15, 3, 15, 10, 10, 8, 9, 10, 6, 15, 8, 15, 3, 6, 6, 8, 15, 3, 15, 15, 15, 15, 15, 15, 15, 15, 15, 15, 3, 15, 15, 8,
    ]
}
