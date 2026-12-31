// The layout of the header and of the table comes from LibOrbisPkg, a library for reading and writing PS4 packages.
// Copyright (C) maxton and contributors
// License: GNU Lesser General Public License, version 3
import Foundation

/// A metadata file of a PS4 package.
struct Ps4Entry: CustomStringConvertible {
    let name: String
    let id: Int
    let size: Int
    let isEncrypted: Bool
    let offset: Int

    var description: String { name }
}

/// PS4 package (CNT). Reads the header and the metadata files. The encrypted image with the program files is not touched.
/// All methods can be used from several threads. The source is closed with this object.
final class Ps4Package: Closeable, @unchecked Sendable {
    private static let headerSize = 0x1000
    private static let rowSize = 32
    private static let maxEntries = 1 << 14
    private static let maxNames = 1 << 20

    private static let finalized = 0x8000_0000
    private static let encrypted = 0x8000_0000
    private static let firstPatch = 0x0010_0000
    private static let subsequentPatch = 0x4000_0000

    private static let gameData = 0x1A
    private static let addOn = 0x1B
    private static let addOnLicense = 0x1C
    private static let deltaPatch = 0x1E

    private let source: RandomSource
    private let index: NameIndex<Ps4Entry>

    let name: String
    let contentId: String
    /// Size of the file.
    let size: Int
    /// Size the header states, 0 when it states none. A smaller file is incomplete.
    let expectedSize: Int
    let flags: Int
    let contentType: Int
    let drmType: Int
    let contentFlags: Int
    /// True for themes of the system and of SHAREfactory, which are stored as add-ons.
    let isTheme: Bool
    /// Date of the packaging tool in the form 2019-08-01, or nil.
    let toolDate: String?
    /// Size of the encrypted image with the program files.
    let imageSize: Int
    /// The SHA-256 of the header. The installation service of the console asks for it.
    let headerDigest: [UInt8]
    let entries: [Ps4Entry]

    private init(_ source: RandomSource, _ name: String) throws {
        self.source = source
        self.name = name
        size = source.size
        let head = try source.readUpTo(0, Self.headerSize)
        if head.count < Self.headerSize || !head.hasAt(0, "\u{7F}CNT") { throw UserException(t("{0} is not a PS4 package.", name)) }
        contentType = head.u32be(0x74)
        // The PS5 uses the same container for its metadata packages, with other content types.
        if contentType >= 0x20 { throw UserException(t("{0} is a PS5 package.", name)) }
        flags = head.u32be(0x04)
        contentId = head.zeroTerminated(0x40, 0x30, encoding: .ascii)
        drmType = head.u32be(0x70)
        contentFlags = head.u32be(0x78)
        toolDate = PackageDates.of(head.toHex(0x80, 4))
        isTheme = head.u32be(0x98) != 0
        imageSize = max(0, head.i64be(0x418))
        expectedSize = max(0, head.i64be(0x430))
        headerDigest = head.part(0xFE0, 0x20)
        entries = try Self.readEntries(source, name, head.u32be(0x10), head.u32be(0x18))
        index = NameIndex(entries) { $0.name }
    }

    static func open(_ file: StorageFile) throws -> Ps4Package { try open(file.open(), file.name) }

    /// Opens a package from any source, for example a web server. Only the first part of it is read. The source is also closed when this fails.
    static func open(_ source: RandomSource, _ name: String) throws -> Ps4Package { try source.closeOnError { try Ps4Package(ReadAheadSource.of($0), name) } }

    var titleId: String { NpPackage.titleIdOf(contentId) }

    var isComplete: Bool { size >= expectedSize }

    /// True for packages that were not finalized by Sony: fake packages and homebrew.
    var isFake: Bool { flags & Self.finalized == 0 }

    /// True for a patch that only contains the difference to an older one.
    var isDeltaPatch: Bool { contentType == Self.deltaPatch }

    /// The name that the installation service of the console uses for the content type: GD, AC, AL, DP or "".
    var contentTypeName: String {
        switch contentType {
        case Self.gameData: "GD"
        case Self.addOn: "AC"
        case Self.addOnLicense: "AL"
        case Self.deltaPatch: "DP"
        default: ""
        }
    }

    /// Themes have a kind of their own here.
    var kind: PackageKind {
        if isTheme { return .theme }
        switch contentType {
        case Self.deltaPatch: return .update
        case Self.gameData: return contentFlags & (Self.firstPatch | Self.subsequentPatch) != 0 ? .update : .game
        case Self.addOn, Self.addOnLicense: return .addOn
        default: return .other
        }
    }

    /// The param.sfo of the package, or nil when there is none.
    func readSfo() throws -> SfoFile? { try readFile("param.sfo").flatMap { SfoFile.tryParse($0) } }

    func find(_ name: String) -> Ps4Entry? { index[name.replacingOccurrences(of: "\\", with: "/")] }

    /// A metadata file, for example "icon0.png" or "changeinfo/changeinfo.xml". Nil when it is missing, encrypted, larger than `maxSize` or cut off.
    func readFile(_ name: String, maxSize: Int = 64 << 20) throws -> [UInt8]? {
        guard let entry = find(name), !entry.isEncrypted, entry.size <= maxSize, entry.offset + entry.size <= size else { return nil }
        return try source.readAt(entry.offset, entry.size)
    }

    /// The bytes of a metadata file. Encrypted files are returned as they are stored. Closing the result leaves the package open.
    func openFile(_ entry: Ps4Entry) throws -> RandomSource { try source.slice(entry.offset, entry.size) }

    func close() { source.close() }

    private static func readEntries(_ source: RandomSource, _ name: String, _ count: Int, _ offset: Int) throws -> [Ps4Entry] {
        if count > maxEntries || offset + count * rowSize > source.size { throw FormatException(t("{0} is damaged or incomplete.", name)) }
        let table = try source.readAt(offset, count * rowSize)
        let rows = stride(from: 0, to: table.count, by: rowSize)
        var names: [UInt8] = []
        if let row = rows.first(where: { table.u32be($0) == EntryNames.names }) {
            let start = table.u32be(row + 16)
            let length = table.u32be(row + 20)
            if length < maxNames && start + length <= source.size { names = try source.readAt(start, length) }
        }
        return rows.map { row in
            let id = table.u32be(row)
            let isEncrypted = table.u32be(row + 8) & encrypted != 0
            return Ps4Entry(name: nameOf(id, table.u32be(row + 4), names), id: id, size: table.u32be(row + 20), isEncrypted: isEncrypted, offset: table.u32be(row + 16))
        }
    }

    private static func nameOf(_ id: Int, _ nameOffset: Int, _ names: [UInt8]) -> String {
        // Offset 0 is the first name of the table, but also the value of all entries without a name.
        let stored = nameOffset > 0 || id == EntryNames.paramSfo ? names.zeroTerminated(nameOffset, 256, encoding: .ascii) : ""
        if !stored.isEmpty && !stored.hasControlSigns { return stored }
        return EntryNames.ofPs4(id) ?? "entry_\(String(id, radix: 16).padStart(4, "0")).bin"
    }
}
