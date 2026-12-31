// Based on LibProsperoPkg - A library for building and inspecting PS5 packages.
// Copyright (C) 2026 SvenGDK
// License: GNU General Public License, version 3
// The library names "ooz" by Powzix as the source of this part, https://github.com/powzix/ooz. License: GPL-3.0
import Foundation

/// How often each byte value occurs in an array, separately for its three streams: the bytes 0, 3, 6 ..., then 1, 4, 7 ... and 2, 5, 8 ...
final class KrakenCounts {
    static let values = 256

    /// The counts of the three streams one after the other.
    let numbers = UnsafeMutablePointer<Int32>.allocate(capacity: 3 * values)

    /// Number of bytes.
    private(set) var size = 0

    deinit { numbers.deallocate() }

    /// How often a value occurs in the whole array.
    @inline(__always) subscript(value: Int) -> Int {
        Int(numbers[value]) &+ Int(numbers[value &+ Self.values]) &+ Int(numbers[value &+ 2 &* Self.values])
    }

    /// Counts the bytes of an array.
    func count(_ data: UnsafePointer<UInt8>, _ size: Int) {
        self.size = size
        let first = numbers
        let second = numbers + Self.values
        let third = numbers + 2 * Self.values
        first.update(repeating: 0, count: 3 * Self.values)
        var i = 0
        while i &+ 2 < size {
            first[Int(data[i])] &+= 1
            second[Int(data[i &+ 1])] &+= 1
            third[Int(data[i &+ 2])] &+= 1
            i &+= 3
        }
        if i < size { first[Int(data[i])] += 1 }
        if i + 1 < size { second[Int(data[i + 1])] += 1 }
    }

    /// A quick estimate of the size of the coded array in bits: the ideal length of all codes, and the counts of all byte values with the gaps between them.
    func estimateBits() -> Int {
        let factor = 0x4000_0000 / size
        let bitsOfShare = Self.bitsOfShare
        var bits = 0
        var header = 0
        var gap = 1
        for value in 0..<Self.values {
            let count = self[value]
            if count == 0 {
                gap += 1
                continue
            }
            bits += count * Int(bitsOfShare[(count * factor) >> 17])
            header += KrakenBitWriter.bitsOfNumber(count, 1) + KrakenBitWriter.bitsOfNumber(gap, 1)
            gap = 1
        }
        return bits >> 13 + header + KrakenBitWriter.bitsOfNumber(gap, 1)
    }

    /// The ideal length of a code in 1/8192 bit. The index is the share of the byte value in 1/8192, rounded down. Rare values have the index 0. The official packer
    /// counts a little more than 14.2 bits for them, and the exact number decides whether literals are stored as differences.
    private static let bitsOfShare: UnsafeBufferPointer<Int32> = {
        var bits = [Int32](repeating: 0, count: 8193)
        for i in 1...8192 { bits[i] = Int32((8192 * log2(8192 / Double(i))).rounded(.toNearestOrEven)) }
        bits[0] = bits[1] + 10_000
        return permanentTable(bits)
    }()
}

/// Finds the lengths of the codes for an array, so that frequent bytes need fewer bits. ``KrakenArrayCode`` writes the array with them.
final class KrakenCodeLengths {
    private static let values = KrakenCounts.values

    /// Arrays with at most this many bytes are not coded.
    static let longestStored = 32

    /// The same for the literals. They are coded from 32 bytes on.
    static let longestStoredLiterals = 31

    /// Size of the bytes in front of a stored array.
    static let storedHeader = 3

    /// Longest code in bits.
    static let longestCode = 11
    private static let mostCounts = 0xFFFF

    // The byte values that occur, their counts, and the lengths of their codes.
    private let values = UnsafeMutablePointer<Int32>.allocate(capacity: values)
    private let sorted = UnsafeMutablePointer<Int32>.allocate(capacity: values)
    private let lengths = UnsafeMutablePointer<Int32>.allocate(capacity: values)

    // For limit().
    private var sums = UnsafeMutablePointer<Int32>.allocate(capacity: 2 * values)
    private var earlierSums = UnsafeMutablePointer<Int32>.allocate(capacity: 2 * values)
    private let isPair = UnsafeMutablePointer<Bool>.allocate(capacity: longestCode * 2 * values)

    deinit {
        for memory in [values, sorted, lengths, sums, earlierSums] { memory.deallocate() }
        isPair.deallocate()
    }

    /// Finds the codes for an array.
    /// - Parameter quick: True for the quick way to keep the codes within 11 bits. It is good enough to compare results.
    func createCode(_ counts: KrakenCounts, _ quick: Bool) -> KrakenArrayCode {
        var used = 0
        for i in 0..<Self.values {
            let count = counts[i]
            if count == 0 { continue }
            values[used] = Int32(i)
            sorted[used] = Int32(count)
            used += 1
        }
        if used == 1 { return KrakenArrayCode(count: counts.size, onlyValue: Int(values[0])) }

        if counts.size > Self.mostCounts { scale(used, counts.size) }
        sortByCount(used)
        lengths.update(from: sorted, count: used)
        findIdealLengths(used)
        if lengths[0] > Self.longestCode { if quick { limitQuickly(used) } else { limit(used) } }
        var result = bytes(Self.values)
        for i in 0..<used { result[Int(values[i])] = UInt8(lengths[i]) }
        return KrakenArrayCode(lengths: result, counts: counts)
    }

    /// Lowers the counts so that their sum is at most 65,535. None of them becomes 0.
    private func scale(_ used: Int, _ size: Int) {
        let factor = Float(Self.mostCounts) / Float(size)
        var sum = 0
        var most = 0
        for i in 1..<used where sorted[i] > sorted[most] { most = i }
        for i in 0..<used {
            sorted[i] = max(1, Int32(Float(sorted[i]) * factor + 0.5))
            sum += Int(sorted[i])
        }
        if sum > Self.mostCounts { sorted[most] -= Int32(sum - Self.mostCounts) }
    }

    /// Sorts the values by their counts, the rarest first. The order of values with the same count decides which one gets the shorter code. With few values it comes
    /// from the way the sorting works.
    private func sortByCount(_ used: Int) {
        if used <= 32 {
            KrakenCountSort(counts: sorted, values: values).sort(used)
            return
        }
        for i in 0..<used { sorted[i] = sorted[i] << 8 | values[i] }
        var all = UnsafeMutableBufferPointer(start: sorted, count: used)
        all.sort()
        for i in 0..<used {
            values[i] = sorted[i] & 0xFF
            sorted[i] >>= 8
        }
    }

    /// Replaces the rising counts in ``lengths`` with the lengths of the ideal codes, without a limit. This is the method of Moffat and Katajainen, which needs no
    /// other memory.
    private func findIdealLengths(_ n: Int) {
        let counts = lengths
        counts[0] += counts[1]
        var root = 0
        var leaf = 2
        for next in 1..<(n - 1) {
            if leaf < n && counts[leaf] <= counts[root] {
                counts[next] = counts[leaf]
                leaf += 1
            } else {
                counts[next] = counts[root]
                counts[root] = Int32(next)
                root += 1
            }
            if leaf < n && (next <= root || counts[leaf] <= counts[root]) {
                counts[next] += counts[leaf]
                leaf += 1
            } else {
                counts[next] += counts[root]
                counts[root] = Int32(next)
                root += 1
            }
        }

        counts[n - 2] = 0
        for i in stride(from: n - 3, through: 0, by: -1) { counts[i] = counts[Int(counts[i])] + 1 }

        var depth: Int32 = 0
        var node = n - 2
        leaf = n - 1
        var free = 1
        while free > 0 {
            var nodes = 0
            while node >= 0 && counts[node] == depth {
                nodes += 1
                node -= 1
            }
            while free > nodes {
                counts[leaf] = depth
                leaf -= 1
                free -= 1
            }
            free = nodes * 2
            depth += 1
        }
    }

    /// Finds the best codes with at most 11 bits. For each bit there is a list with all values and pairs of entries of the list before, rising by their counts. A
    /// value gets one bit for each list that uses it.
    private func limit(_ count: Int) {
        let size = 2 * count - 2
        isPair.update(repeating: false, count: Self.longestCode * size)
        var used = 0
        for list in 0..<Self.longestCode {
            swap(&sums, &earlierSums)
            let sums = sums
            let earlier = earlierSums
            var value = 0
            var pair = 0
            let entries = used
            used = 0
            while used < size {
                if pair + 1 < entries && (value == count || earlier[pair] + earlier[pair + 1] <= sorted[value]) {
                    sums[used] = earlier[pair] + earlier[pair + 1]
                    pair += 2
                    isPair[list * size + used] = true
                } else if value < count {
                    sums[used] = sorted[value]
                    value += 1
                } else {
                    break
                }
                used += 1
            }
        }

        lengths.update(repeating: 0, count: count)
        for list in stride(from: Self.longestCode - 1, through: 0, by: -1) {
            var pairs = 0
            for i in (list * size)..<(list * size + used) where isPair[i] { pairs += 1 }
            for i in 0..<(used - pairs) { lengths[i] += 1 }
            used = pairs * 2
        }
    }

    /// The quick way to keep all codes within the limit. Longer codes are cut, which takes too much of the code space. Then the codes that cost least for the space
    /// they free get one bit more. When too much space is free, the codes that win most get one bit less.
    private func limitQuickly(_ count: Int) {
        let longest = Self.longestCode
        // first[l] is the rarest value with a code of l bits, end[l] the one behind the most frequent.
        var first = [Int](repeating: 0, count: longest + 2)
        var end = first
        var excess = -(1 << longest)
        var i = 0
        for length in stride(from: longest, through: 1, by: -1) {
            first[length] = i
            while i < count && lengths[i] >= length {
                lengths[i] = Int32(length)
                i += 1
                excess += 1 << (longest - length)
            }
            end[length] = i
        }

        // One bit more for a code of l bits frees 2^(10-l) places, one bit less needs 2^(11-l). So the counts can be compared when they are shifted by l. A step may
        // be larger than the excess, but not twice as large.
        var wasTooLarge = false
        while excess != 0 {
            var best = 0
            if excess > 0 {
                var fits = false
                for length in 1..<longest where first[length] != end[length] {
                    let fitsToo = 1 << (longest - 1 - length) < 2 * excess
                    if best == 0 || (fitsToo && !fits) || (fitsToo == fits && shifted(first[length], length) < shifted(first[best], best)) {
                        best = length
                        fits = fitsToo
                    }
                }
                // After a step that is too large, the steps back have to be small, or this would never end.
                if !fits { wasTooLarge = true }
                excess -= 1 << (longest - 1 - best)
                lengths[first[best]] += 1
                first[best] += 1
                end[best + 1] += 1
                continue
            }

            for length in 2...longest {
                let size = 1 << (longest - length)
                if first[length] != end[length] && size < (wasTooLarge ? 1 - excess : -2 * excess) &&
                    (best == 0 || shifted(end[length] - 1, length) > shifted(end[best] - 1, best)) {
                    best = length
                }
            }
            excess += 1 << (longest - best)
            end[best] -= 1
            lengths[end[best]] -= 1
            first[best - 1] -= 1
        }
    }

    private func shifted(_ value: Int, _ bits: Int) -> Int { Int(sorted[value]) << bits }
}
