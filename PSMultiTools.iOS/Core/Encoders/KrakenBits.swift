// Based on LibProsperoPkg - A library for building and inspecting PS5 packages.
// Copyright (C) 2026 SvenGDK
// License: GNU General Public License, version 3
// The library names "ooz" by Powzix as the source of this part, https://github.com/powzix/ooz. License: GPL-3.0
import Foundation

/// Writes bits into bytes, the top bit first. A writer can go backwards, for a part that is read from its end.
struct KrakenBitWriter {
    private var target: UnsafeMutablePointer<UInt8>
    private let step: Int
    private var bits: UInt64 = 0
    private var waiting = 0

    /// Starts at `target`, or with the byte in front of it when the writer goes backwards.
    init(_ target: UnsafeMutablePointer<UInt8>, isBackwards: Bool = false) {
        self.target = isBackwards ? target - 1 : target
        step = isBackwards ? -1 : 1
    }

    /// Writes the low `count` bits of a value, at most 32.
    mutating func write(_ value: Int, _ count: Int) {
        bits = bits &<< UInt64(truncatingIfNeeded: count) | UInt64(UInt32(truncatingIfNeeded: value))
        waiting += count
        while waiting >= 8 {
            waiting -= 8
            target.pointee = UInt8(truncatingIfNeeded: bits &>> UInt64(truncatingIfNeeded: waiting))
            target += step
        }
    }

    /// Writes a number of at least 1. The zeros in front of it tell how many bits it has.
    /// - Parameter saved: How many bits of the longest form are left out. Numbers have a smallest length then.
    mutating func writeNumber(_ value: Int, _ saved: Int) { write(value, Self.bitsOfNumber(value, saved)) }

    /// Fills the last byte up with zeros. Returns the place of the next byte.
    mutating func finish() -> UnsafeMutablePointer<UInt8> {
        if waiting > 0 { write(0, 8 - waiting) }
        return target
    }

    /// Number of bits that ``writeNumber`` needs.
    static func bitsOfNumber(_ value: Int, _ saved: Int) -> Int { 2 * (Int.bitWidth - value.leadingZeroBitCount) - saved }
}

/// Size of a part that is read from both ends: entries with an even number from the front, the others from the back.
struct KrakenTwoWayBits {
    private var count = 0
    private var front = 0
    private var back = 0

    /// Size of the part in bytes.
    var size: Int { (front + 7) >> 3 + (back + 7) >> 3 }

    /// Counts an entry with this many bits.
    mutating func add(_ bits: Int) {
        if count & 1 == 0 { front += bits } else { back += bits }
        count += 1
    }
}

/// Writes a part whose size is known from both ends.
struct KrakenTwoWayWriter {
    private var front: KrakenBitWriter
    private var back: KrakenBitWriter
    private var written = 0

    init(_ target: UnsafeMutablePointer<UInt8>, _ size: Int) {
        front = KrakenBitWriter(target)
        back = KrakenBitWriter(target + size, isBackwards: true)
    }

    /// Writes the next entry, see ``KrakenBitWriter/write``.
    mutating func write(_ value: Int, _ count: Int) {
        if written & 1 == 0 { front.write(value, count) } else { back.write(value, count) }
        written += 1
    }

    mutating func finish() {
        _ = front.finish()
        _ = back.finish()
    }
}
