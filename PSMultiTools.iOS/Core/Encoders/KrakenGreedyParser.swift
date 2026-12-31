// Based on LibProsperoPkg - A library for building and inspecting PS5 packages.
// Copyright (C) 2026 SvenGDK
// License: GNU General Public License, version 3
import Foundation

/// The quick way to split a half into literals and matches. It takes the best match of a position, but looks one and two positions ahead for a better one first. The
/// encoder uses it with three different shortest lengths. The best of the three results is the start for ``KrakenOptimalParser``.
struct KrakenGreedyParser {
    /// With more literals than this in front of it, a match has to be one byte longer.
    private static let manyLiterals = 55

    /// Without a match the length is 0.
    private struct Match {
        var length: Int
        var distance: Int
        var slot: Int

        /// What the match is worth, roughly in quarters of a byte: 4 for each byte, less the bits that a new distance needs.
        @inline(__always) var value: Int {
            if length == 0 { return Int.min / 2 }
            return length &* 4 &- (slot < KrakenFormat.newDistance ? 0 : 66 &- distance.leadingZeroBitCount)
        }
    }

    private let block: KrakenBlock
    private var limit = 0
    private var shortest = 0
    private var last = KrakenLastDistances()

    init(_ block: KrakenBlock) { self.block = block }

    /// Splits the bytes from `start` to `end`.
    /// - Parameters:
    ///   - start: The first byte that is not stored in front of the commands.
    ///   - shortest: The shortest match with a new distance.
    mutating func parse(_ start: Int, _ end: Int, _ shortest: Int, _ commands: KrakenCommands) {
        self.shortest = shortest
        limit = end - KrakenFormat.literalsAtEnd
        last = KrakenLastDistances()
        commands.clear()

        let lastStart = end - KrakenFormat.noStartAtEnd
        var literals = start
        var position = start
        while position < lastStart {
            var best = find(position, position &- literals)
            if best.length == 0 {
                position &+= 1
                continue
            }

            while position &+ 1 < lastStart {
                var next = find(position &+ 1, position &+ 1 &- literals)
                if next.value >= best.value &+ 5 {
                    position &+= 1
                } else {
                    if position &+ 2 >= lastStart { break }
                    next = find(position &+ 2, position &+ 2 &- literals)
                    if next.value < best.value &+ 8 { break }
                    position &+= 2
                }
                best = next
            }

            // At the start of the half all last distances are the same. The second one is used then.
            if position == start && best.slot == 0 { best.slot = 1 }
            commands.add(KrakenCommand.of(position &- literals, best.length, best.distance, best.slot))
            last.use(best.slot, best.distance)
            position &+= best.length
            literals = position
        }
    }

    /// Finds the best match of a position.
    @inline(__always)
    private func find(_ position: Int, _ literals: Int) -> Match {
        // The last distances first. Two bytes are enough because no distance has to be stored.
        var known = Match(length: block.countEqual(position, last.first, limit), distance: last.first, slot: 0)
        var count = block.countEqual(position, last.second, limit)
        if count > known.length { known = Match(length: count, distance: last.second, slot: 1) }
        count = block.countEqual(position, last.third, limit)
        if count > known.length { known = Match(length: count, distance: last.third, slot: 2) }
        if known.length >= 4 { return known }

        var shortest = shortest
        if literals > Self.manyLiterals {
            shortest &+= 1
            if known.length < 3 { known.length = 0 }
        }

        var bestLength = 0
        var bestDistance = 0
        var match = block.matches + Int(block.firstMatches[position])
        let end = block.matches + Int(block.firstMatches[position &+ 1])
        while match < end && Int(match.pointee.length) >= shortest {
            let distance = Int(match.pointee.distance)
            let stored = KrakenBlock.storedDistance(distance)
            let length = stored == distance ? min(Int(match.pointee.length), limit &- position) : block.countEqual(position, stored, limit)
            if length >= shortest && Self.isNearEnough(length, stored) && Self.isBetter(length, stored, bestLength, bestDistance) {
                bestLength = length
                bestDistance = stored
            }
            match += 1
        }

        // A new distance has to win some bytes, the more the farther it goes back.
        let more = bestDistance >= 0x10000 ? 4 : bestDistance >= 0x400 ? 3 : 2
        if known.length < 2 || bestLength >= known.length &+ more { return Match(length: bestLength, distance: bestDistance, slot: KrakenFormat.newDistance) }
        return known
    }

    /// A short match does not pay when its distance is large.
    @inline(__always)
    private static func isNearEnough(_ length: Int, _ distance: Int) -> Bool {
        switch length {
        case 3: distance < 0x4000
        case 4: distance < 0x20000
        default: true
        }
    }

    /// The longer match is better, and the nearer one when both have the same length. One byte more is not worth a distance that is more than 128 times as large.
    @inline(__always)
    private static func isBetter(_ length: Int, _ distance: Int, _ bestLength: Int, _ bestDistance: Int) -> Bool {
        length > bestLength &+ 1 || (length == bestLength &+ 1 && distance &>> 7 <= bestDistance) || (length == bestLength && distance < bestDistance)
    }
}
