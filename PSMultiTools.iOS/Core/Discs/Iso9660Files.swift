import Foundation

/// Reads ISO 9660. The names come from the basic file system or, when asked for, from the Joliet part. Rock Ridge is ignored.
final class Iso9660Files: DiscFileSystem {
    private static let sectorSize = DiscImage.sectorSize
    private static let maxFolderSize = 64 << 20
    /// Folders are read in pieces that end with a sector.
    private static let pieceSize = 256 * sectorSize

    private let data: RandomSource
    private let isJoliet: Bool
    /// Size of the file system in sectors.
    let sectorCount: Int

    private init(_ data: RandomSource, _ descriptor: [UInt8]) throws {
        self.data = data
        isJoliet = descriptor[0] == 2
        sectorCount = descriptor.u32le(80)
        guard let root = Self.record(descriptor, 156, descriptor.count - 156, isJoliet: isJoliet) else { throw FormatException(t("The disc image has no root folder.")) }
        let label = Self.text(descriptor, 40, 32, isWide: isJoliet).trimEnd(" \0")
        super.init(label, DiscEntry(path: "", isFolder: true, size: 0, firstSector: root.firstSector, parts: root.parts))
    }

    override func read(_ folder: DiscEntry) throws -> [DiscEntry] {
        var entries: [DiscEntry] = []
        var open: [DiscPart] = []
        for part in folder.parts {
            let length = min(Self.maxFolderSize, (part.length + Self.sectorSize - 1) / Self.sectorSize * Self.sectorSize)
            for start in stride(from: 0, to: length, by: Self.pieceSize) {
                let content = try data.readUpTo(part.offset + start, min(Self.pieceSize, length - start))
                var position = 0
                while position < content.count {
                    let size = content.u8(position)
                    // Entries never cross the end of a sector, the rest is filled with zeros.
                    if size < 34 || position + size > content.count {
                        position = (position / Self.sectorSize + 1) * Self.sectorSize
                        continue
                    }
                    let record = position
                    position += size
                    let flags = content.u8(record + 25)
                    let isSelfOrParent = content.u8(record + 32) == 1 && content.u8(record + 33) <= 1
                    if isSelfOrParent || flags & 4 != 0 { continue }
                    guard let entry = Self.record(content, record, size, folder.path, isJoliet: isJoliet) else { continue }
                    // All parts of a large file but the last one have the mark for "more to come".
                    if flags & 0x80 != 0 {
                        open += entry.parts
                        continue
                    }
                    if open.isEmpty {
                        entries.append(entry)
                        continue
                    }
                    let parts = open + entry.parts
                    let whole = entry.isFolder ? 0 : parts.reduce(0) { $0 + $1.length }
                    entries.append(DiscEntry(path: entry.path, isFolder: entry.isFolder, size: whole, firstSector: parts[0].offset / Self.sectorSize, parts: parts))
                    open = []
                }
                if content.count < Self.pieceSize { break }
            }
        }
        return entries
    }

    private static func record(_ data: [UInt8], _ start: Int, _ size: Int, _ folder: String = "", isJoliet: Bool) -> DiscEntry? {
        let nameLength = data.u8(start + 32)
        if 33 + nameLength > size { return nil }
        // Byte 1: number of sectors with extended attributes in front of the data.
        let sector = data.u32le(start + 2) + data.u8(start + 1)
        let length = data.u32le(start + 10)
        let name = cleanName(text(data, start + 33, nameLength, isWide: isJoliet))
        let isFolder = data.u8(start + 25) & 2 != 0
        return DiscEntry(
            path: folder.isEmpty ? name : folder + "/" + name, isFolder: isFolder, size: isFolder ? 0 : length, firstSector: sector,
            parts: [DiscPart(offset: sector * sectorSize, length: length)]
        )
    }

    /// Nil when there is no ISO 9660 file system.
    /// - Parameters:
    ///   - data: 2048-byte sectors.
    ///   - preferJoliet: Uses the complete names of the Joliet part when there is one, for example on PS3 discs.
    static func read(_ data: RandomSource, preferJoliet: Bool = false) throws -> Iso9660Files? {
        var basic: [UInt8]?
        for sector in 16..<48 {
            if (sector + 1) * sectorSize > data.size { break }
            let descriptor = try data.readAt(sector * sectorSize, sectorSize)
            let type = descriptor.u8(0)
            if !descriptor.hasAt(1, "CD001") || type == 255 { break }
            if preferJoliet && type == 2 && descriptor.hasAt(88, "%/") { return try Iso9660Files(data, descriptor) }
            if type != 1 || basic != nil { continue }
            basic = descriptor
            if !preferJoliet { break }
        }
        return try basic.map { try Iso9660Files(data, $0) }
    }

    /// "SYSTEM.CNF;1" becomes "SYSTEM.CNF" and "README.;1" becomes "README".
    private static func cleanName(_ name: String) -> String {
        var signs = Array(name.unicodeScalars)
        if let version = signs.lastIndex(of: ";"), version > 0 { signs.removeSubrange(version...) }
        if signs.count > 1 && signs.last == "." { signs.removeLast() }
        return String(String.UnicodeScalarView(signs))
    }
}
