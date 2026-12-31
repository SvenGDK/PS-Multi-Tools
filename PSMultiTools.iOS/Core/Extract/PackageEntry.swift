// Based on LibOrbisPkg, Copyright (c) 2018-2020 Maxton. License: LGPL-3.0
// Based on LibProsperoPkg - A library for building and inspecting PS5 packages.
// Copyright (C) 2026 SvenGDK. License: GPL-3.0
import Foundation

/// A metadata file in the container of a package.
struct PackageEntry {
    /// Size of an entry in the table of the container.
    static let rowSize = 32

    // Entries that every container has.
    static let keys = 0x10
    static let imageKey = 0x20
    static let names = 0x200
    static let paramSfo = 0x1000

    private static let atOnce = 1 << 20
    private static let mostInMemory = 256 << 20
    private static let mostNames = 16 << 20

    let id: Int
    let name: String
    /// Place in the file that holds the container.
    let offset: Int
    let size: Int
    let isEncrypted: Bool
    let keyIndex: Int
    /// The bytes of the entry in the table of the container. They are a part of its key.
    let row: [UInt8]

    /// True for a table or key of the container itself.
    var isTable: Bool { name.hasPrefix(".") }

    /// Size in the file. Encrypted data has whole blocks of 16 bytes.
    private var storedSize: Int { isEncrypted ? Self.wholeBlocks(size) : size }

    private static func wholeBlocks(_ size: Int) -> Int { (size + 15) / 16 * 16 }

    func fitsInto(_ file: RandomSource) -> Bool { storedSize <= file.size - offset }

    /// Writes the content of the entry. Without the key of the package the bytes stay as they are stored.
    func copyTo(_ target: RandomTarget, _ file: RandomSource, _ key: [UInt8]?, _ hash: Hash, _ operation: Operation) throws {
        try readParts(file, key, hash) { position, data, count in
            try operation.throwIfCancelled()
            try target.write(position, data, offset: 0, count: count)
        }
    }

    /// The content of a small entry.
    func read(_ file: RandomSource, key: [UInt8]? = nil, hash: Hash = PackageKeys.sha256) throws -> [UInt8] {
        if !fitsInto(file) || size > Self.mostInMemory { throw EOFException() }
        var result = bytes(size)
        try readParts(file, key, hash) { position, data, count in result.put(position, data, from: 0, count: count) }
        return result
    }

    private func readParts(_ file: RandomSource, _ key: [UInt8]?, _ hash: Hash, _ write: (_ position: Int, _ data: [UInt8], _ count: Int) throws -> Void) throws {
        let cipher = key.map { PackageKeys.cipherOf(row, $0, hash) }
        let total = cipher == nil ? size : Self.wholeBlocks(size)
        var done = 0
        while done < total {
            let count = min(Self.atOnce, total - done)
            let stored = try file.readAt(offset + done, count)
            try write(done, cipher?.update(stored) ?? stored, min(count, size - done))
            done += count
        }
    }

    /// Reads the table of a container.
    /// - Parameter start: Place of the container in the file. All places in the table count from there.
    static func readTable(_ file: RandomSource, _ start: Int, _ table: Int, _ count: Int, _ isPs4: Bool) throws -> [PackageEntry] {
        let rows = try file.readAt(start + table, count * rowSize)
        let places = Array(stride(from: 0, to: rows.count, by: rowSize))
        let list = places.first { rows.u32be($0) == names }
        let names = try list.map { try readNames(file, start + rows.u32be($0 + 16), rows.u32be($0 + 20), isPs4) } ?? []
        return places.map { at in
            let id = rows.u32be(at)
            let place = rows.i32be(at + 4)
            // Place 0 is the first name of the list, but also the value of all entries without a name.
            let stored = place > 0 || isPs4 && place == 0 && id == paramSfo ? names.zeroTerminatedAscii(place, 256) : ""
            // The last bytes of a row have no meaning. They count as zeros.
            let row = rows.part(at, 24) + bytes(8)
            return PackageEntry(
                id: id, name: nameOf(id, stored, isPs4), offset: start + row.u32be(16), size: row.u32be(20),
                isEncrypted: row.i32be(8) < 0, keyIndex: row.u32be(12) >> 12 & 15, row: row
            )
        }
    }

    private static func readNames(_ file: RandomSource, _ place: Int, _ size: Int, _ isPs4: Bool) throws -> [UInt8] {
        if size < mostNames && size <= file.size - place { return try file.readAt(place, size) }
        // Most names are known without the list, but a PS5 package without it is not complete.
        if isPs4 { return [] }
        throw EOFException()
    }

    private static func nameOf(_ id: Int, _ stored: String, _ isPs4: Bool) -> String {
        let isReadable = stored.unicodeScalars.allSatisfy { $0.properties.generalCategory != .control }
        if !stored.isEmpty && isReadable { return stored.replacingOccurrences(of: "\\", with: "/") }
        let number = String(id, radix: 16).padStart(4, "0")
        return isPs4 ? ImageEntryNames.ofPs4(id) ?? "entry_\(number).bin" : ImageEntryNames.ofPs5(id) ?? ".entry_\(number)"
    }
}

extension Array where Element == UInt8 {
    /// Text up to the first zero byte. Bytes that are not ASCII become the replacement character.
    func zeroTerminatedAscii(_ offset: Int, _ maxLength: Int) -> String {
        if offset < 0 || offset >= count { return "" }
        let part = self[offset..<Swift.min(count, offset + maxLength)].prefix { $0 != 0 }
        return String(String.UnicodeScalarView(part.map { $0 < 0x80 ? Unicode.Scalar($0) : "\u{FFFD}" }))
    }
}
