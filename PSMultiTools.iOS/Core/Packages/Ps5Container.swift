// The layout comes from LibProsperoPkg - A library for building and inspecting PS5 packages.
// Copyright (C) 2026 SvenGDK
// License: GNU General Public License, version 3
import Foundation

/// The first block of a complete PS5 package (FIH). Its numbers are little-endian. The image and the container are behind it.
struct Ps5FirstBlock {
    static let size = 0x10000
    static let requiredVersion = 3

    /// 0x80 for packages of the store, 0 for all others.
    let signedByte: Int
    /// The console needs ``requiredVersion``.
    let formatVersion: Int
    let imageOffset: Int
    let imageSize: Int
    /// Place of the superblock of the image. It is behind the files.
    let superblockOffset: Int
    let containerOffset: Int

    init(data: [UInt8]) {
        signedByte = data.u8(5)
        formatVersion = data.u16le(6)
        imageOffset = data.i64le(0x10)
        imageSize = data.i64le(0x18)
        superblockOffset = data.i64le(0x20)
        containerOffset = data.i64le(0x58)
    }

    var isOfficial: Bool { signedByte == 0x80 }
}

/// The header of the container (CNT). Its numbers are big-endian.
struct Ps5ContainerHeader {
    let flags: Int
    let entryCount: Int
    let tableOffset: Int
    let bodyOffset: Int
    let bodySize: Int
    let contentId: String
    let drmType: Int
    let contentType: Int
    let contentFlags: Int
    /// Size of the package up to the end of the container, or 0.
    let packageSize: Int

    init(data: [UInt8]) {
        flags = data.u32be(0x04)
        entryCount = data.u32be(0x10)
        tableOffset = data.u32be(0x18)
        bodyOffset = data.i64be(0x20)
        bodySize = data.i64be(0x28)
        contentId = data.zeroTerminated(0x40, 0x30, encoding: .ascii)
        drmType = data.u32be(0x70)
        contentType = data.u32be(0x74)
        contentFlags = data.u32be(0x78)
        packageSize = data.i64be(0x430)
    }
}

/// A row in the table of the container.
struct Ps5ContainerEntry {
    let id: Int
    let nameOffset: Int
    let dataOffset: Int
    let dataSize: Int
    /// The first 24 bytes and eight zeros, which are a part of the key for this entry.
    let row: [UInt8]
    let isEncrypted: Bool
    /// Number of the key for an encrypted entry.
    let keyIndex: Int
    /// The file name, or nil when the container has none for this entry.
    var name: String?

    init(row: [UInt8], offset: Int) {
        id = row.u32be(offset)
        nameOffset = row.u32be(offset + 4)
        dataOffset = row.u32be(offset + 16)
        dataSize = row.u32be(offset + 20)
        self.row = row.part(offset, 24) + bytes(8)
        isEncrypted = row.u32be(offset + 8) & 0x8000_0000 != 0
        keyIndex = (row.u32be(offset + 12) & 0xF000) >> 12
    }

    /// Encrypted data is always a multiple of 16 bytes.
    var storedSize: Int { isEncrypted ? (dataSize + 15) & ~15 : dataSize }
}

/// What an update changes.
enum Ps5PatchKind: String {
    /// The package is not an update.
    case none = "None"
    /// The first update of an application.
    case first = "First"
    /// A later update.
    case subsequent = "Subsequent"
    /// An update with only the changed parts.
    case delta = "Delta"
    /// An update with all earlier ones.
    case cumulative = "Cumulative"
}

/// The headers of a PS5 package and the table of its container.
final class Ps5Container {
    static let headerSize = 0x5A0

    /// The mark of a fake-signed package. It is in the place of the seed in the superblock and tells kstuff that the image is not encrypted.
    private static let plainImage = "PPRPLAIN-NOAUTH!".utf8Bytes
    private static let seedField = 0x370
    private static let rowSize = 0x20
    private static let mostEntries = 0x10000
    private static let mostNames = 16 << 20
    private static let checkedKey = 3

    private static let firstPatch = 0x0010_0000
    private static let subsequentPatch = 0x4000_0000
    private static let deltaPatch = 0x4100_0000
    private static let cumulativePatch = 0x6000_0000

    let type: Ps5PackageType
    /// The first block of a complete package, or nil when the file is only a container.
    let first: Ps5FirstBlock?
    /// The header of the container, or nil when it is not in this file.
    let header: Ps5ContainerHeader?
    let entries: [Ps5ContainerEntry]
    /// True when the image is not encrypted and has the mark of fake-signed packages.
    let hasPlainImage: Bool
    /// Size of the file.
    let length: Int

    private init(_ type: Ps5PackageType, _ first: Ps5FirstBlock?, _ header: Ps5ContainerHeader?, _ entries: [Ps5ContainerEntry], _ hasPlainImage: Bool, _ length: Int) {
        self.type = type
        self.first = first
        self.header = header
        self.entries = entries
        self.hasPlainImage = hasPlainImage
        self.length = length
    }

    /// Place of the container in the file.
    var offset: Int { first?.containerOffset ?? 0 }

    /// The place behind the container. A smaller file is not complete. Packages for debugging have installation data there. Without a header it is the start of
    /// the container.
    var end: Int { header.map { Self.end(offset, $0.bodyOffset, $0.bodySize) } ?? offset }

    var isComplete: Bool { header != nil && end > 0 && end <= length }

    /// The place behind the body of a container. The numbers of a damaged package can be anything: the result is the largest number when one of them is negative
    /// or when they do not fit, so no file is long enough for it.
    static func end(_ offset: Int, _ bodyOffset: Int, _ bodySize: Int) -> Int {
        if offset < 0 || bodyOffset < 0 || bodySize < 0 { return .max }
        let (body, isBodyOver) = bodyOffset.addingReportingOverflow(bodySize)
        let (end, isOver) = offset.addingReportingOverflow(body)
        return isBodyOver || isOver ? .max : end
    }

    var patchKind: Ps5PatchKind {
        let flags = header?.contentFlags ?? 0
        if flags & Self.cumulativePatch == Self.cumulativePatch { return .cumulative }
        if flags & Self.deltaPatch == Self.deltaPatch { return .delta }
        if flags & Self.subsequentPatch != 0 { return .subsequent }
        return flags & Self.firstPatch != 0 ? .first : .none
    }

    func find(_ id: Int) -> Ps5ContainerEntry? { entries.first { $0.id == id } }

    /// Content of an entry, or nil when it is encrypted and the passcode is missing or wrong.
    func read(_ source: RandomSource, _ entry: Ps5ContainerEntry, passcode: String? = nil) throws -> [UInt8]? {
        let data = try source.part(offset + entry.dataOffset, entry.storedSize)
        if !entry.isEncrypted { return data }
        let contentId = header?.contentId.latin1 ?? []
        guard let passcode = passcode?.latin1, passcode.count == 32, contentId.count == 36, try isPasscode(source, contentId, passcode) else { return nil }
        let hash = Sha3.hash(entry.row, Self.keyOf(contentId, passcode, entry.keyIndex))
        return Array(aesCbc(hash.part(16, 16), hash.part(0, 16), data, true).prefix(entry.dataSize))
    }

    /// Checks the passcode. The image of a fake-signed package can be read without it, so a wrong one would only be noticed in the content of the encrypted
    /// files. The container has a digest for each of its seven keys.
    private func isPasscode(_ source: RandomSource, _ contentId: [UInt8], _ passcode: [UInt8]) throws -> Bool {
        guard let keys = find(EntryNames.entryKeys), keys.dataSize >= (Self.checkedKey + 2) * Sha3.size else { return false }
        let key = Self.keyOf(contentId, passcode, Self.checkedKey)
        let digest = zip(Sha3.hash(key), key).map { $0 ^ $1 }
        return try source.part(offset + keys.dataOffset + (Self.checkedKey + 1) * Sha3.size, Sha3.size) == digest
    }

    /// The kind of a package, or nil when the file is not a PS5 package.
    static func detectType(_ source: RandomSource) throws -> Ps5PackageType? {
        let head = try source.readUpTo(0, 6)
        if head.count < 6 { return nil }
        if head.hasAt(0, "\u{7F}CNT") { return .metadata }
        if !head.hasAt(0, "\u{7F}FIH") { return nil }
        switch head.u8(5) {
        case 0x80: return .retail
        case 0: return .debug
        default: return nil
        }
    }

    /// Reads the headers and the table of the container. The data of the entries is not read.
    static func read(_ source: RandomSource) throws -> Ps5Container {
        guard let type = try detectType(source) else { throw FormatException(t(mark("LibProsperoPkg", "This is not a PS5 package."))) }
        let first = type == .metadata ? nil : Ps5FirstBlock(data: try source.part(0, 0x100))
        let hasPlainImage = try first.map { try Self.hasPlainImage(source, $0) } ?? false

        // The container is at the start of the file, or behind the image of a complete package.
        let offset = first?.containerOffset ?? 0
        if first != nil && (offset <= 0 || offset > source.size - headerSize) { return Ps5Container(type, first, nil, [], hasPlainImage, source.size) }
        let header = Ps5ContainerHeader(data: try source.part(offset, headerSize))
        if header.entryCount > mostEntries { throw FormatException(t(mark("LibProsperoPkg", "The container of the package is damaged. It has too many entries."))) }
        let table = try source.part(offset + header.tableOffset, header.entryCount * rowSize)
        var entries = (0..<header.entryCount).map { Ps5ContainerEntry(row: table, offset: $0 * rowSize) }
        try readNames(source, &entries, offset)
        return Ps5Container(type, first, header, entries, hasPlainImage, source.size)
    }

    private static func hasPlainImage(_ source: RandomSource, _ first: Ps5FirstBlock) throws -> Bool {
        if first.superblockOffset < 0 || first.superblockOffset > source.size - seedField - plainImage.count { return false }
        return try source.readAt(first.superblockOffset + seedField, plainImage.count) == plainImage
    }

    /// The names are in an entry of their own. Each one ends with a zero byte.
    private static func readNames(_ source: RandomSource, _ entries: inout [Ps5ContainerEntry], _ offset: Int) throws {
        guard let list = entries.first(where: { $0.id == EntryNames.names }) else { return }
        if list.dataSize > mostNames { throw incomplete() }
        let names = try source.part(offset + list.dataOffset, list.dataSize)
        for i in entries.indices where entries[i].nameOffset > 0 && entries[i].nameOffset < names.count {
            entries[i].name = names.zeroTerminated(entries[i].nameOffset, names.count, encoding: .ascii)
        }
    }

    /// One of the seven keys of a package: the hash of three parts, which are the hash of the number, the hash of the content ID with 48 bytes, and the passcode
    /// with 32 characters.
    private static func keyOf(_ contentId: [UInt8], _ passcode: [UInt8], _ index: Int) -> [UInt8] {
        var number = bytes(4)
        number.putI32be(0, index)
        return Sha3.hash(Sha3.hash(number), Sha3.hash(contentId + bytes(48 - contentId.count)), passcode)
    }

    static func incomplete() -> FormatException { FormatException(t(mark("LibProsperoPkg", "The package is damaged or not complete."))) }
}

/// More than this is never needed at once. The parts of a damaged package can have any size.
private let mostInMemory = 256 << 20

extension RandomSource {
    /// A piece of a package in memory. Fails with a readable message when the package ends before.
    func part(_ position: Int, _ count: Int) throws -> [UInt8] {
        if position < 0 || count < 0 || position > size || count > size - position { throw Ps5Container.incomplete() }
        if count > mostInMemory { throw FormatException(t("The file is too large.")) }
        return try readAt(position, count)
    }
}
