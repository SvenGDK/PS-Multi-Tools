// Based on LibOrbisPkg, Copyright (c) 2018-2020 Maxton. License: LGPL-3.0
import Foundation

/// The header and the metadata files of a PS4 package.
struct Ps4Container {
    private static let magic = 0x7F43_4E54
    private static let smallest = 0x1000
    private static let mostEntries = 1 << 14

    /// The PS5 uses the same container, with other types of content.
    private static let firstPs5Type = 0x20

    let contentId: String

    /// False for packages that Sony finished.
    let isFake: Bool
    let imageOffset: Int
    let imageSize: Int

    /// Images of newer packages mix the key with the seed once more.
    let hasNewKeys: Bool

    /// Size of the package as its header states it.
    let size: Int
    let entries: [PackageEntry]

    private init(_ head: [UInt8], _ entries: [PackageEntry]) {
        contentId = head.zeroTerminatedAscii(0x40, 0x30)
        isFake = head.i32be(0x04) >= 0
        imageOffset = head.i64be(0x410)
        imageSize = head.i64be(0x418)
        hasNewKeys = head.i64be(0x408) & 0x2000_0000_0000_0000 != 0
        size = head.i64be(0x430)
        self.entries = entries
    }

    func find(_ id: Int) -> PackageEntry? { entries.first { $0.id == id } }

    /// - Parameter name: Name of the file for messages.
    static func read(_ file: RandomSource, _ name: String) throws -> Ps4Container {
        if file.size < smallest { throw UserException(t("{0} is not a PS4 package.", name)) }
        let head = try file.readAt(0, smallest)
        if head.i32be(0) != magic { throw UserException(t("{0} is not a PS4 package.", name)) }
        if head.u32be(0x74) >= firstPs5Type { throw UserException(t("{0} is a PS5 package.", name)) }
        let count = head.u32be(0x10)
        let table = head.u32be(0x18)
        do {
            if count > mostEntries || table + count * PackageEntry.rowSize > file.size { throw EOFException() }
            return Ps4Container(head, try PackageEntry.readTable(file, 0, table, count, true))
        } catch let error as EOFException {
            throw UserException(t("{0} is damaged or incomplete.", name), cause: error)
        }
    }
}
