// Based on LibProsperoPkg - A library for building and inspecting PS5 packages.
// Copyright (C) 2026 SvenGDK
// License: GNU General Public License, version 3
import Foundation

/// An earlier place in a block that has the same bytes.
struct KrakenMatch {
    /// Number of bytes. It does not stop at the end of a half.
    let length: Int32
    let distance: Int32
}

/// The bytes of a block together with the matches of every position. A match never leaves its block. The memory is used for every block again.
final class KrakenBlock {
    /// At most this many matches are known for a position.
    static let mostMatches = 4

    /// The bytes are compared in groups of eight, so this many bytes behind the block can be read. They do not change a result.
    private static let edge = 16

    /// The caller fills it before ``findMatches``.
    let data = UnsafeMutablePointer<UInt8>.allocate(capacity: KrakenFormat.blockSize + edge)

    /// The matches of all positions, the longest one of a position first. Most positions have few of them, so only a part of the memory is really used.
    let matches = UnsafeMutablePointer<KrakenMatch>.allocate(capacity: KrakenFormat.blockSize * mostMatches)

    /// The place in ``matches`` where the ones of a position begin. They end where those of the next position begin.
    let firstMatches = UnsafeMutablePointer<Int32>.allocate(capacity: KrakenFormat.blockSize + 1)

    private let matcher: KrakenMatcher

    init() {
        data.initialize(repeating: 0, count: KrakenFormat.blockSize + Self.edge)
        matcher = KrakenMatcher(data: data, matches: matches, firstMatches: firstMatches)
    }

    deinit {
        data.deallocate()
        matches.deallocate()
        firstMatches.deallocate()
    }

    func findMatches(_ size: Int) { matcher.run(size) }

    /// Number of bytes at `position` that are the same as the ones `distance` bytes before them. Stops at `limit`.
    @inline(__always) func countEqual(_ position: Int, _ distance: Int, _ limit: Int) -> Int {
        distance > position ? 0 : Self.countEqual(data + position, data + (position &- distance), limit &- position)
    }

    /// Number of bytes that are the same at two places, at most `count`.
    @inline(__always) static func countEqual(_ a: UnsafePointer<UInt8>, _ b: UnsafePointer<UInt8>, _ count: Int) -> Int {
        let a = UnsafeRawPointer(a)
        let b = UnsafeRawPointer(b)
        var i = 0
        while i < count {
            let difference = a.loadUnaligned(fromByteOffset: i, as: UInt64.self) ^ b.loadUnaligned(fromByteOffset: i, as: UInt64.self)
            if difference != 0 { return min(i &+ difference.trailingZeroBitCount &>> 3, count) }
            i &+= 8
        }
        return count
    }

    /// The distance to store for a match of the table. Distances below 8 cannot be stored. A multiple of the distance repeats the same bytes, so the match uses the
    /// first one that can be stored.
    @inline(__always) static func storedDistance(_ distance: Int) -> Int {
        if distance >= KrakenFormat.smallestDistance { return distance }
        // The numbers 0, 8, 8, 9, 8, 10, 12 and 14, one byte for each distance.
        return Int(truncatingIfNeeded: 0x0E0C_0A08_0908_0800 as UInt64 &>> (distance &* 8)) & 0xFF
    }
}
