// Based on LibProsperoPkg - A library for building and inspecting PS5 packages.
// Copyright (C) 2026 SvenGDK
// License: GNU General Public License, version 3
import Foundation

/// Splits a half into literals and matches so that all of them together cost as little as possible.
///
/// The parser goes through the bytes and keeps the cheapest way to each position. The prices depend on the commands themselves, so it works in short pieces: when the
/// cheapest way for a piece is clear, its commands are fixed and counted, and the next piece gets new prices.
final class KrakenOptimalParser {
    /// A piece has at least this many bytes.
    private static let shortestPiece = 256

    /// A piece ends when a match goes farther than this.
    private static let longestPiece = 4096

    /// A match of this size is only used as a whole, and the parser goes on behind it.
    private static let veryLongMatch = KrakenPrices.longestInTable

    /// The fixed commands count twice, compared with the ones the parser starts with.
    private static let weight: Int32 = 2

    /// No way to the position is known.
    private static let unknown = Int32.max

    /// The most matches with a new distance for a position: the known ones and one with the smallest distance.
    private static let mostMatches = KrakenBlock.mostMatches + 1

    /// The most steps in a piece. Its matches start in the first 4096 bytes, or a few more at the end of the half. A position has at most four sources with three last
    /// distances and the new ones, and every match can have a second one.
    private static let mostSteps = (longestPiece + 2 * KrakenFormat.noStartAtEnd) * 4 * (3 + mostMatches) * 2

    /// Costs are compared in groups of eight, so there is some room behind the last one.
    private static let edge = KrakenPrices.edge

    /// The last match on the way to one or several positions. A second one with the same distance can follow it.
    private struct Step {
        /// Start of the match.
        var position: Int32
        /// Number of literals in front of the match.
        var literals: Int32
        var distance: Int32
        var slot: Int32
        // The other two last distances behind the match.
        var second: Int32
        var third: Int32
        // Literals and length of the second match. The length is 0 when there is none.
        var moreLiterals: Int32 = 0
        var moreLength: Int32 = 0
    }

    private let block: KrakenBlock
    private let data: UnsafePointer<UInt8>
    private let prices = KrakenPrices()

    // The way to each position: what it costs, and the number of its last step. The start of the half has the index 0.
    private let costs = UnsafeMutablePointer<Int32>.allocate(capacity: KrakenFormat.halfSize + edge)
    private let lastSteps = UnsafeMutablePointer<Int32>.allocate(capacity: KrakenFormat.halfSize + edge)

    /// The steps of the current piece. There are only a few hundred of them for most data.
    private let steps = UnsafeMutablePointer<Step>.allocate(capacity: mostSteps)
    private var stepCount = 0

    private var start = 0
    private var end = 0
    private var limit = 0
    private var lastStart = 0

    /// The farthest position with a known way, but at least the shortest size of the piece.
    private var reached = 0

    /// The costs up to this position belong to the current piece.
    private var ready = 0

    /// The last position that a way with literals only does not reach as cheaply.
    private var anchor = 0

    // The matches of the current position that have a new distance.
    private let lengths = UnsafeMutablePointer<Int>.allocate(capacity: mostMatches)
    private let distances = UnsafeMutablePointer<Int>.allocate(capacity: mostMatches)

    init(_ block: KrakenBlock) {
        self.block = block
        data = UnsafePointer(block.data)
        costs.initialize(repeating: 0, count: KrakenFormat.halfSize + Self.edge)
        lastSteps.initialize(repeating: 0, count: KrakenFormat.halfSize + Self.edge)
    }

    deinit {
        costs.deallocate()
        lastSteps.deallocate()
        steps.deallocate()
        lengths.deallocate()
        distances.deallocate()
    }

    /// Splits the bytes from `start` to `end`.
    /// - Parameters:
    ///   - start: The first byte that is not stored in front of the commands.
    ///   - statistics: Counts for the first prices. The parser adds its commands to them.
    ///   - differences: True when the literals will be stored as differences.
    func parse(_ start: Int, _ end: Int, _ statistics: KrakenStatistics, _ differences: Bool, _ commands: KrakenCommands) {
        self.start = start
        self.end = end
        limit = end - KrakenFormat.literalsAtEnd
        lastStart = end - KrakenFormat.noStartAtEnd
        prices.differences = differences
        prices.update(statistics)
        var last = KrakenLastDistances()
        var step = Step(position: 0, literals: 0, distance: Int32(last.first), slot: 0, second: Int32(last.second), third: Int32(last.third))
        costs[0] = 0
        commands.clear()

        var piece = start
        while true {
            steps[0] = step
            stepCount = 1
            lastSteps[piece - start] = 0
            var next = findPiece(piece)
            let isLast = next >= end - KrakenFormat.noStartAtEnd - 2
            if isLast { next = findEnd(max(piece, anchor - 8)) }

            let count = commands.count
            step = lastStep(next)
            var position = next
            while position > piece {
                let step = lastStep(position)
                let distance = Int(step.distance)
                if step.moreLength > 0 {
                    commands.add(KrakenCommand.of(Int(step.moreLiterals), Int(step.moreLength), distance, 0))
                    position -= Int(step.moreLiterals + step.moreLength)
                }
                commands.add(KrakenCommand.of(Int(step.literals), position - Int(step.position), distance, Int(step.slot)))
                position = Int(step.position - step.literals)
            }
            commands.reverse(count)
            if isLast { return }

            statistics.add(commands, count, data, piece, Self.weight, &last)
            prices.update(statistics)
            piece = next
        }
    }

    @inline(__always)
    private func lastStep(_ position: Int) -> Step { steps[Int(lastSteps[position &- start])] }

    /// Finds the ways to the positions behind `piece`, until one of them is clear. Returns the end of the piece.
    private func findPiece(_ piece: Int) -> Int {
        let farthest = ahead(piece, Self.longestPiece)
        reached = ahead(piece, Self.shortestPiece)
        ready = piece
        prepare(reached)

        anchor = piece
        var distance = Int(lastStep(piece).distance)
        var costOfAnchor = Int(costs[piece &- start])
        // The price of all literals behind the anchor.
        var literals = 0
        var position = piece
        while position < lastStart {
            if reached > farthest { return reached }
            if position > ready { prepare(position) }

            if position != anchor {
                literals &+= prices.ofLiteral(data, position &- 1, distance)
                // Unknown costs are larger than all others.
                let cost = Int(costs[position &- start])
                if cost < costOfAnchor &+ prices.ofLiteralCount(position &- anchor) &+ literals {
                    anchor = position
                    distance = Int(lastStep(position).distance)
                    costOfAnchor = cost
                    literals = 0
                    if position >= reached { return position }
                }
            }

            let longest = addMatches(position, piece, literals)
            if longest >= Self.veryLongMatch {
                let target = min(position &+ longest, lastStart)
                let cost = costs[target &- start]
                if cost != Self.unknown {
                    anchor = target
                    distance = Int(lastStep(target).distance)
                    costOfAnchor = Int(cost)
                    literals = 0
                    if target >= reached { return target }
                    position = target
                    continue
                }
            }
            position &+= 1
        }
        return reached > farthest ? reached : end
    }

    /// A position some bytes behind another one. Near the end of the half it is the last start of a match.
    private func ahead(_ position: Int, _ bytes: Int) -> Int { position + bytes < lastStart - KrakenFormat.noStartAtEnd ? position + bytes : lastStart }

    /// Forgets the costs of the earlier piece up to `position`.
    private func prepare(_ position: Int) {
        let target = min(max(position, ready + Self.shortestPiece), limit)
        (costs + ready + 1 - start).update(repeating: Self.unknown, count: target - ready)
        ready = target
    }

    /// Finds the cheapest end of the last command. All bytes behind it are literals.
    private func findEnd(_ from: Int) -> Int {
        let differences = prices.differences
        var best = from
        var lowest = Int(Self.unknown)
        // The price of the literals up to the end. Differences depend on the last distance, so every position needs its own sum.
        var literals = differences ? 0 : prices.ofLiterals(data, from, end - from, 0)
        var position = from
        while position <= min(ready, limit) {
            let known = costs[position - start]
            if known != Self.unknown {
                if differences { literals = prices.ofLiterals(data, position, end - position, Int(lastStep(position).distance)) }
                if Int(known) + literals < lowest {
                    best = position
                    lowest = Int(known) + literals
                }
            }
            if !differences { literals -= prices.ofLiteral(data, position, 0) }
            position += 1
        }
        return best
    }

    /// Tries all matches that start at a position. Returns the length of the longest one.
    /// - Parameters:
    ///   - piece: Start of the piece. The commands may not start before it.
    ///   - literalsBehindAnchor: Price of the literals between the anchor and the position.
    private func addMatches(_ position: Int, _ piece: Int, _ literalsBehindAnchor: Int) -> Int {
        let limit = limit
        let anchor = anchor
        let count = findMatches(position)
        var longest = 0
        var lowest = Int.max

        // 0, 1 or 2 literals in front of the match, and then all of them back to the anchor.
        for i in 0...KrakenFormat.manyLiterals {
            let literals = i < KrakenFormat.manyLiterals ? i : max(i, position &- anchor)
            let source = position &- literals
            if source < piece { break }
            let known = costs[source &- start]
            if known == Self.unknown { continue }
            let step = lastStep(source)
            let first = Int(step.distance)
            let second = Int(step.second)
            let third = Int(step.third)
            let cost = Int(known) &+ prices.ofLiteralCount(literals) &+ (source == anchor ? literalsBehindAnchor : prices.ofLiterals(data, source, literals, first))

            var longestKnown = 0
            var length = block.countEqual(position, first, limit)
            if length >= 2 {
                longestKnown = length
                addMatch(position, length, literals, first, 0, second, third, cost, 2)
            }
            length = block.countEqual(position, second, limit)
            if length >= 2 && length > longestKnown {
                longestKnown = length
                addMatch(position, length, literals, second, 1, first, third, cost, 2)
            }
            length = block.countEqual(position, third, limit)
            if length >= 2 && length > longestKnown {
                longestKnown = length
                addMatch(position, length, literals, third, 2, first, second, cost, 2)
            }
            longest = max(longest, longestKnown)
            if longest >= Self.veryLongMatch { break }

            // A new distance does not depend on the source, so it is only tried again from a cheaper one.
            if cost >= lowest { continue }
            lowest = cost
            var k = 0
            while k < count && lengths[k] > longestKnown {
                let distance = distances[k]
                if distance != first && distance != second && distance != third {
                    longest = max(longest, lengths[k])
                    addMatch(position, lengths[k], literals, distance, KrakenFormat.newDistance, first, second, cost &+ prices.ofDistance(distance), 3)
                }
                k &+= 1
            }
        }
        return longest
    }

    /// Collects the matches of a position that have a new distance. Returns their number.
    private func findMatches(_ position: Int) -> Int {
        var count = 0
        var match = block.matches + Int(block.firstMatches[position])
        let end = block.matches + Int(block.firstMatches[position &+ 1])
        while match < end {
            let distance = Int(match.pointee.distance)
            let stored = KrakenBlock.storedDistance(distance)
            let length = stored == distance ? min(Int(match.pointee.length), limit &- position) : block.countEqual(position, stored, limit)
            match += 1
            if length < (stored == distance ? 3 : 4) { continue }
            lengths[count] = length
            distances[count] = stored
            count &+= 1
        }

        // The smallest distance is always worth a try.
        let repeated = block.countEqual(position, KrakenFormat.smallestDistance, limit)
        if repeated >= 3 {
            lengths[count] = repeated
            distances[count] = KrakenFormat.smallestDistance
            count &+= 1
        }
        return count
    }

    /// Adds the ways that use a match, also with a part of its length. Behind the whole match another one with the same distance often follows after a few literals,
    /// so this pair is tried as well.
    /// - Parameters:
    ///   - position: Start of the match.
    ///   - length: The longest match.
    ///   - second: The other last distances behind the match are `second` and `third`.
    ///   - cost: Price of everything but the command itself.
    ///   - shortest: The shortest length to try.
    private func addMatch(
        _ position: Int, _ length: Int, _ literals: Int, _ distance: Int, _ slot: Int, _ second: Int, _ third: Int, _ cost: Int, _ shortest: Int
    ) {
        let first = position &- start
        var end = first &+ length
        reach(position &+ length)

        var step = Step(
            position: Int32(truncatingIfNeeded: position), literals: Int32(truncatingIfNeeded: literals), distance: Int32(truncatingIfNeeded: distance),
            slot: Int32(truncatingIfNeeded: slot), second: Int32(truncatingIfNeeded: second), third: Int32(truncatingIfNeeded: third))
        steps[stepCount] = step
        var price: Int
        if length < Self.veryLongMatch {
            let row = prices.table + KrakenPrices.rowOf(literals, slot)
            if Self.lowerCosts(costs + first, lastSteps + first, row, Int32(truncatingIfNeeded: cost), Int32(truncatingIfNeeded: stepCount), shortest, length) {
                stepCount &+= 1
            }
            price = cost &+ Int(row[length &- 2])
        } else {
            price = cost &+ prices.ofCommand(literals, length, slot)
            if price < Int(costs[end]) {
                costs[end] = Int32(truncatingIfNeeded: price)
                lastSteps[end] = Int32(truncatingIfNeeded: stepCount)
                stepCount &+= 1
            }
        }

        if position &+ length &+ 5 >= lastStart { return }
        let behind = data + (position &+ length)
        let backwards = behind[2] != behind[2 &- distance] ? 0 : behind[1] != behind[1 &- distance] ? 1 : 2
        let forwards = block.countEqual(position &+ length &+ 3, distance, limit)
        if backwards &+ forwards < 2 { return }
        price &+= prices.ofLiterals(data, position &+ length, 3 &- backwards, distance) &+ prices.ofLiteralCount(3 &- backwards)
            &+ prices.ofCommand(3 &- backwards, backwards &+ forwards, 0)
        end &+= 3 &+ forwards
        reach(end &+ start)
        if price < Int(costs[end]) {
            step.moreLiterals = Int32(truncatingIfNeeded: 3 &- backwards)
            step.moreLength = Int32(truncatingIfNeeded: backwards &+ forwards)
            steps[stepCount] = step
            costs[end] = Int32(truncatingIfNeeded: price)
            lastSteps[end] = Int32(truncatingIfNeeded: stepCount)
            stepCount &+= 1
        }
    }

    /// Enters a step for all lengths of its match that get cheaper with it. Returns false when there is none.
    /// - Parameters:
    ///   - costs: The costs from the start of the match on.
    ///   - prices: The prices of the lengths from 2 on.
    @inline(__always)
    private static func lowerCosts(
        _ costs: UnsafeMutablePointer<Int32>, _ steps: UnsafeMutablePointer<Int32>, _ prices: UnsafePointer<Int32>, _ cost: Int32, _ step: Int32,
        _ shortest: Int, _ longest: Int
    ) -> Bool {
        typealias Group = SIMD8<Int32>
        let costOfAll = Group(repeating: cost)
        let numbers = Group(0, 1, 2, 3, 4, 5, 6, 7)
        var isLower = false
        var length = shortest
        while length <= longest {
            let old = UnsafeRawPointer(costs + length).loadUnaligned(as: Group.self)
            let new = UnsafeRawPointer(prices + (length &- 2)).loadUnaligned(as: Group.self) &+ costOfAll
            // Negative for the lengths that get cheaper. The last group can go over the end.
            let difference = (new &- old) & (numbers &- Group(repeating: Int32(truncatingIfNeeded: longest &- length &+ 1)))
            let pairs = unsafeBitCast(difference, to: SIMD4<UInt64>.self)
            let both = pairs.lowHalf | pairs.highHalf
            if (both.x | both.y) & 0x8000_0000_8000_0000 != 0 {
                isLower = true
                let mask = difference &>> Group(repeating: 31)
                UnsafeMutableRawPointer(costs + length).storeBytes(of: old ^ (old ^ new) & mask, as: Group.self)
                let place = UnsafeMutableRawPointer(steps + length)
                let oldSteps = place.loadUnaligned(as: Group.self)
                place.storeBytes(of: oldSteps ^ (oldSteps ^ Group(repeating: step)) & mask, as: Group.self)
            }
            length &+= 8
        }
        return isLower
    }

    @inline(__always)
    private func reach(_ end: Int) {
        if end <= reached { return }
        reached = end
        if end > ready { prepare(end) }
    }
}
