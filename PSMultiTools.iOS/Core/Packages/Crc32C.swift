// Comes from LibProsperoPkg - A library for building and inspecting PS5 packages.
// Copyright (C) 2026 SvenGDK
// License: GNU General Public License, version 3
import Foundation

/// The checksum CRC-32C (Castagnoli) of playgo-chunk.crc and of disc backups. The checksum of "123456789" is 0xE3069283.
enum Crc32C {
    /// The polynomial 0x1EDC6F41 with its bits in the other order.
    private static let polynomial: UInt32 = 0x82F6_3B78

    /// Eight tables one after the other, so eight bytes go into the checksum at once.
    private static let tables: [UInt32] = {
        var tables = [UInt32](repeating: 0, count: 8 * 256)
        for i in 0..<256 {
            var value = UInt32(i)
            for _ in 0..<8 { value = value & 1 != 0 ? value >> 1 ^ polynomial : value >> 1 }
            tables[i] = value
        }
        for i in 256..<tables.count {
            let before = tables[i - 256]
            tables[i] = before >> 8 ^ tables[Int(before & 0xFF)]
        }
        return tables
    }()

    static func of(_ data: [UInt8], offset: Int = 0, count: Int? = nil) -> Int {
        let count = count ?? data.count - offset
        precondition(offset >= 0 && count >= 0 && offset + count <= data.count)
        return data.withUnsafeBytes { of(UnsafeRawBufferPointer(rebasing: $0[offset..<offset + count])) }
    }

    static func of(_ data: UnsafeRawBufferPointer) -> Int {
        guard let start = data.baseAddress else { return 0 }
        return tables.withUnsafeBufferPointer { tables in
            let t0 = tables.baseAddress!
            let t1 = t0 + 256, t2 = t0 + 512, t3 = t0 + 768, t4 = t0 + 1024, t5 = t0 + 1280, t6 = t0 + 1536, t7 = t0 + 1792
            var crc = UInt32.max
            var at = 0
            let count = data.count
            while count - at >= 8 {
                let eight = UInt64(littleEndian: (start + at).loadUnaligned(as: UInt64.self)) ^ UInt64(crc)
                let low = t7[Int(eight & 0xFF)] ^ t6[Int(eight >> 8 & 0xFF)] ^ t5[Int(eight >> 16 & 0xFF)] ^ t4[Int(eight >> 24 & 0xFF)]
                let high = t3[Int(eight >> 32 & 0xFF)] ^ t2[Int(eight >> 40 & 0xFF)] ^ t1[Int(eight >> 48 & 0xFF)] ^ t0[Int(eight >> 56)]
                crc = low ^ high
                at += 8
            }
            while at < count {
                crc = crc >> 8 ^ t0[Int((crc ^ UInt32((start + at).load(as: UInt8.self))) & 0xFF)]
                at += 1
            }
            return Int(~crc)
        }
    }
}
