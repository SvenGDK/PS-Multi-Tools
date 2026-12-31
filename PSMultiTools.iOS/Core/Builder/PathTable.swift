// From LibProsperoPkg, a library for building and inspecting PS5 packages.
// Copyright (C) 2026 SvenGDK. License: GNU General Public License, version 3
import Foundation

/// A table of an image with the hash of every path: one has the numbers of the nodes, the other one the sizes of the files. It starts with a header of 64
/// bytes. Behind it are 16 bytes for each path, sorted by the hash.
struct PathTable {
    private struct Row {
        let hash: UInt64
        let value: Int
    }

    /// The mark of tables with hashes: 0x7F and "FLT".
    static let magic = 0x544C_467F

    private static let headerSize = 0x40
    private static let rowSize = 16

    // The start values and the constant of the hash. They are the same for all packages.
    private static let seed1: UInt64 = 0x92CA_8AAB_26A2_4F51
    private static let seed2: UInt64 = 0x09BB_B761_A41B_C44D
    private static let round: UInt64 = 0x8000_0000_8000_8081

    private static let empty = 0x2000_0000
    private static let folder = 0x4000_0000
    private static let system = 0x8000_0000
    private static let noFile = 0xFF_FFFF

    private var rows: [Row] = []

    /// Adds a node.
    /// - Parameter file: Number of the file in the order of the data. Folders have none.
    mutating func addNode(_ path: String, _ node: Int, _ isFolder: Bool, _ isSystem: Bool, _ file: Int, isEmpty: Bool = false) {
        var value = node & 0xFF_FFFF
        if isEmpty { value |= Self.empty }
        if isFolder { value |= Self.folder }
        if isSystem { value |= Self.system }
        rows.append(Row(hash: Self.hash(path), value: value | (isFolder ? Self.noFile : file) << 40))
    }

    /// Adds the size of a file.
    mutating func addSize(_ path: String, _ size: Int, _ file: Int) {
        rows.append(Row(hash: Self.hash(path), value: size & 0xFF_FFFF_FFFF | file << 40))
    }

    func toBytes() -> [UInt8] {
        var table = bytes(Self.headerSize + rows.count * Self.rowSize)
        table.putI32le(0x00, 1)
        table.putI32le(0x04, Self.rowSize)
        table.putI32le(0x08, Self.headerSize)
        table.putI32le(0x20, Self.magic)
        table.putI32le(0x2C, rows.count)
        Self.writeSeed(&table, 0x30)
        for (i, row) in rows.sorted(by: { $0.hash < $1.hash }).enumerated() {
            table.putI64le(Self.headerSize + i * Self.rowSize, Int(bitPattern: UInt(row.hash)))
            table.putI64le(Self.headerSize + i * Self.rowSize + 8, row.value)
        }
        return table
    }

    /// Writes the 16 bytes that the hashes start with.
    static func writeSeed(_ target: inout [UInt8], _ place: Int) {
        target.putI64le(place, Int(bitPattern: UInt(seed1)))
        target.putI64le(place + 8, Int(bitPattern: UInt(seed2)))
    }

    /// The hash of a path. Upper and lower case are the same.
    static func hash(_ path: String) -> UInt64 {
        let text = FileSystem.bytesOf(path.uppercased())
        var a = seed1
        var b = left(seed1, 11)
        var c = left(seed1, 23)
        var tail: UInt64 = 0
        if !text.isEmpty {
            let words = (text.count - 1) >> 3
            for i in 0..<words {
                a ^= word(text, i * 8, 8)
                let first = right(left(c ^ b, 5) ^ a, 11)
                let second = left(left(c ^ a, 17) ^ b, 11)
                let third = right(left(b ^ a, 1) ^ c, 5)
                a = (~second & third) ^ first ^ round
                b = (~third & first) ^ second
                c = (~first & second) ^ third
            }
            tail = word(text, words * 8, text.count - words * 8)
        }
        let last = tail ^ a ^ seed2
        let first = left(c ^ b, 5) ^ last
        let second = left(c ^ last, 17) ^ b
        let third = left(b ^ last, 1) ^ c
        return (~left(second, 11) & right(third, 5)) ^ right(first, 11) ^ round
    }

    private static func left(_ value: UInt64, _ by: UInt64) -> UInt64 { value << by | value >> (64 - by) }

    private static func right(_ value: UInt64, _ by: UInt64) -> UInt64 { value >> by | value << (64 - by) }

    private static func word(_ text: [UInt8], _ offset: Int, _ count: Int) -> UInt64 {
        var word: UInt64 = 0
        for i in 0..<count { word |= UInt64(text[offset + i]) << (8 * UInt64(i)) }
        return word
    }
}
