import Foundation

/// CRC-64 of XZ files.
final class Crc64 {
    /// Eight tables, so eight bytes can be added in one step.
    private static let tables: [UInt64] = {
        var tables = [UInt64](repeating: 0, count: 8 * 256)
        for i in 0..<256 { tables[i] = (0..<8).reduce(UInt64(i)) { value, _ in value & 1 == 1 ? value >> 1 ^ 0xC96C_5795_D787_0F42 : value >> 1 } }
        for i in 256..<tables.count { tables[i] = tables[i - 256] >> 8 ^ tables[Int(tables[i - 256] & 0xFF)] }
        return tables
    }()

    private(set) var value: UInt64 = 0

    func update(_ data: UnsafeRawBufferPointer) {
        guard var next = data.baseAddress else { return }
        let end = next + data.count
        value = Self.tables.withUnsafeBufferPointer { tables in
            var crc = ~value
            while end - next >= 8 {
                crc ^= UInt64(littleEndian: next.loadUnaligned(as: UInt64.self))
                let low = tables[1792 + Int(crc & 0xFF)] ^ tables[1536 + Int(crc >> 8 & 0xFF)] ^ tables[1280 + Int(crc >> 16 & 0xFF)] ^ tables[1024 + Int(crc >> 24 & 0xFF)]
                let high = tables[768 + Int(crc >> 32 & 0xFF)] ^ tables[512 + Int(crc >> 40 & 0xFF)] ^ tables[256 + Int(crc >> 48 & 0xFF)] ^ tables[Int(crc >> 56)]
                crc = low ^ high
                next += 8
            }
            while next < end {
                crc = crc >> 8 ^ tables[Int((crc ^ UInt64(next.load(as: UInt8.self))) & 0xFF)]
                next += 1
            }
            return ~crc
        }
    }
}
