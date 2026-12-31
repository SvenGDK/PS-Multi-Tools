// From LibProsperoPkg, a library for building and inspecting PS5 packages.
// Copyright (C) 2026 SvenGDK. License: GNU General Public License, version 3
import Foundation

/// Writes naps_pkg_layout.dat, the table with the place of every block of the inner image. The image itself has only the bare packed blocks, so nothing in it
/// can be read without this table.
///
///     header    16 bytes  number of starts - 1 (24 bits), 2 = Kraken (2), number of keys - 1 (2), number of patterns (4), number of units of 256 KB (24);
///                         number of 64 KB blocks of the packed image (24), number of records - 2 (24)
///     blocks     8 each   one empty entry for each 64 KB block of the packed image
///     starts     6 each   place in the plain image (5 bytes) and a mark: 0x40 for gaps and for the end
///     index     10 each   for 8 units: number of the first record (3 bytes) and 7 distances to it. One entry more than needed when the number of units is a
///                         multiple of 8
///     records    9 each   on the next multiple of 8
///
/// A record is a block or a full position:
///
///     block      place in the package modulo 256 KB (18 bits), 0 (2), place in the plain image modulo 256 KB (18), packed size of the first
///                128 KB - 1 (17), kind of both halves (3 + 3), 0
///     position   end of the block in front of it modulo 256 KB (18), 1 (1), place of the next block in steps of 32 KB, always even (28), key (2), the same
///                in steps of 128 KB, always even (24)
///
/// The packed size of a block follows from the place of the next one. Every 16th record is a position. The table ends with a position and one more record.
enum BlockTableWriter {
    static let fileName = "naps_pkg_layout.dat"

    private static let headerSize = 16
    private static let startSize = 6
    private static let unitsPerGroup = 8
    private static let groupSize = 10
    private static let recordSize = 9
    private static let unused: UInt8 = 0x40
    private static let unitSize = ImageLayout.unitSize
    private static let unitMask = unitSize - 1
    private static let position = 1 << 18

    /// Builds the table. All blocks of the layout have to be packed.
    /// - Parameter imageBlocks: Number of 64 KB blocks of the packed image.
    static func write(_ layout: ImageLayout, _ imageBlocks: Int) -> [UInt8] {
        let units = (layout.end + unitSize - 1) / unitSize
        let starts = layout.starts.count
        let startsAt = headerSize + imageBlocks * 8
        let indexAt = startsAt + starts * startSize
        let groups = units / unitsPerGroup + 1
        let recordsAt = (indexAt + groups * groupSize + 7) & ~7
        var table = bytes((recordsAt + (layout.records + 2) * recordSize + 14) & ~7)
        table.putI64le(0, (starts - 1) | 2 << 24 | units << 32)
        table.putI64le(8, imageBlocks | layout.records << 24)
        for (i, start) in layout.starts.enumerated() {
            let entry = startsAt + i * startSize
            table.putI32le(entry, start)
            table[entry + 4] = UInt8(truncatingIfNeeded: start >> 32)
            table[entry + 5] = layout.isUnused(i) ? unused : 0
        }

        var record = 0

        func put(_ bits: Int, last: Int = 0) {
            table.putI64le(recordsAt + record * recordSize, bits)
            table[recordsAt + record * recordSize + 8] = UInt8(truncatingIfNeeded: last)
            record += 1
        }

        func putPosition(_ previousEnd: Int, _ block: Int, _ place: Int) {
            put(previousEnd & unitMask | position | (block * 2) << 19 | (place * 2) << 49, last: (place * 2) >> 15)
        }

        // The first record of every unit. Units behind the last block have the number of the last record.
        var first = [Int](repeating: layout.records + 1, count: groups * unitsPerGroup)
        var unit = 0
        var end = 0
        for block in layout.blocks {
            if block.hasPosition { putPosition(end, block.offset / FileSystem.blockSize, block.offset / unitSize) }
            while unit * unitSize <= block.start {
                first[unit] = record
                unit += 1
            }
            // The mark for stored halves is not written. It follows from the sizes.
            let kinds = Int(block.kinds)
            put(block.offset & unitMask | (block.start & unitMask) << 20 | (block.firstPackedSize - 1) << 38 | (kinds & 7) << 55 | (kinds >> 4 & 7) << 58)
            end = block.end
        }
        putPosition(end, 0, end / unitSize)
        put(end & unitMask | 1 << 19 | (layout.end & unitMask) << 20)

        for group in 0..<groups {
            let entry = indexAt + group * groupSize
            let start = first[group * unitsPerGroup]
            table[entry] = UInt8(truncatingIfNeeded: start)
            table[entry + 1] = UInt8(truncatingIfNeeded: start >> 8)
            table[entry + 2] = UInt8(truncatingIfNeeded: start >> 16)
            for i in 1..<unitsPerGroup { table[entry + 2 + i] = UInt8(truncatingIfNeeded: first[group * unitsPerGroup + i] - start) }
        }
        return table
    }
}
