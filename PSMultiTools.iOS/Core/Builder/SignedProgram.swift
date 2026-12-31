// From LibProsperoPkg, a library for building and inspecting PS5 packages.
// Copyright (C) 2026 SvenGDK. License: GNU General Public License, version 3
import Foundation

/// A fake-signed program (SELF) in the form of the publishing tools, which kstuff accepts too. It is put together while it is read, so a large program is never
/// complete in memory. All values are little-endian:
///
///     header     32 bytes  magic, version 16, mode 1, 1 = little-endian, attributes 0x12; type 0x10000101 (4 bytes);
///                          size of everything up to the metadata (2), size of the metadata (2), size of the file
///                          without the version data (8), number of entries (2), flags 0x32 (2), 0 (4)
///     entries    32 each   flags, place, size and size in memory, 8 bytes each. Two for every segment: one for its
///                          digests, one for its data
///     ELF header 64 bytes  followed by the program headers, both as in the ELF file. Filled up to 16 bytes
///     extended   64 bytes  authority id, program type (1 = fake-signed), versions of the application and the
///                          firmware, SHA-256 of the ELF file
///     control    48 bytes  3, then zeros
///     metadata             96 bytes for each entry and 432 bytes more
///     segments             32 bytes for the digest of every 16 KiB, then the data. Each one starts at a multiple of 16
///     version              the version data of the ELF file, directly behind the last segment
///
/// Metadata and digests are zero. kstuff copies the blocks of a program with the type 1 without checking them. It gives a program rights that depend on its ELF
/// header: the type 0xFE18 is a library, and an ABI version below 2 is a PS4 program. The metadata can hold other rights behind 80 bytes for each entry and 80
/// bytes more: the number 0x88 (8 bytes) and 0x88 bytes.
///
/// Older tools wrote other forms: the magic 1D3D154F, the type 0x101 without the mark of a PS5 title, a shorter signature, or no version data. Such programs
/// start from a folder, but not from a package. ``renew(_:_:_:)`` brings them into the form above.
final class SignedProgram {
    /// A part of the signed program: bytes of the original one from `offset` on, or `data`. Everything between the pieces is zero.
    private struct Piece {
        let place: Int
        let size: Int
        let offset: Int
        let data: [UInt8]?
    }

    /// The content of a segment or of the version data, see ``Piece``.
    private struct Content {
        let header: Int
        let size: Int
        let offset: Int
        var data: [UInt8]?
    }

    /// Values of the extended information. Without an authority id the program gets the usual one for its type.
    private struct Identity {
        let authorityId: Int?
        let appVersion: Int
        let firmwareVersion: Int
        let digest: [UInt8]
    }

    private let pieces: [Piece]
    let size: Int

    private init(pieces: [Piece], size: Int) {
        self.pieces = pieces
        self.size = size
    }

    /// Opens the signed program. `program` is the original one, and it is closed together with it.
    func open(_ program: RandomSource) -> RandomSource { Reader(self, program) }

    private final class Reader: RandomSource {
        private let signed: SignedProgram
        private let program: RandomSource

        init(_ signed: SignedProgram, _ program: RandomSource) {
            self.signed = signed
            self.program = program
        }

        var size: Int { signed.size }

        func read(_ position: Int, _ buffer: UnsafeMutableRawPointer, _ count: Int) throws -> Int {
            if position >= size { return -1 }
            let wanted = min(count, size - position)
            buffer.initializeMemory(as: UInt8.self, repeating: 0, count: wanted)
            for piece in signed.pieces {
                let from = max(position, piece.place)
                let part = min(position + wanted, piece.place + piece.size) - from
                if part <= 0 { continue }
                let target = buffer + (from - position)
                let inside = from - piece.place
                if let data = piece.data {
                    data.withUnsafeBytes { target.copyMemory(from: $0.baseAddress! + inside, byteCount: part) }
                } else {
                    try program.readFully(piece.offset + inside, target, part)
                }
            }
            return wanted
        }

        func close() { program.close() }
    }

    /// The first bytes that always have the header with the program headers.
    static let headerWindow = 0x10000
    static let elfHeaderSize = 0x40

    private static let magic = 0xEEF5_1454

    /// The magic of the older form. Everything behind it is the same. Many fake-signed programs have it, and a console starts them too.
    private static let olderMagic = 0x1D3D_154F
    private static let programType = 0x1000_0101

    /// The type in the extended information of a fake-signed program.
    private static let fakeProgram = 1

    private static let headerSize = 0x20
    private static let entrySize = 0x20
    private static let programHeaderSize = 0x38
    private static let extendedSize = 0x40
    private static let controlSize = 0x30
    private static let metaEntrySize = 0x60
    private static let metaBaseSize = 0x1B0
    private static let rightsSize = 0x88
    private static let digestSize = 0x20
    private static let blockSize = 0x4000

    /// Places and sizes of a program have 31 bits.
    private static let mostBytes = Int(Int32.max)

    private static let programAuthority = 0x4100_0000_0000_0001
    private static let libraryAuthority = 0x4100_0000_0000_0002

    /// The usual ids of other tools and of this one. They are replaced. Others were chosen for a reason.
    private static let usualAuthorities = [0x3100_0000_0000_0001, 0x3100_0000_0000_0002, programAuthority, libraryAuthority]

    // A program header becomes a segment of a signed program when it has content and one of these types.
    private static let load = 0x0000_0001
    private static let moduleData = 0x6100_0000
    private static let relro = 0x6100_0010
    private static let comment = 0x6FFF_FF00
    private static let version = 0x6FFF_FF01

    // Flags of the entries.
    private static let encrypted = 0x2
    private static let packed = 0x8
    private static let inBlocks = 0x800

    // Types of ELF files.
    private static let executable = 2
    private static let libraries = [3, 0xFE0C, 0xFE18]

    /// An ELF file with a program for the graphics processor is data of the application.
    private static let graphicsProcessor = 0xE0

    // One record of the version data for each library that is a part of the program: 0 (2 bytes), size of the rest (2), 8 (1), the name with a colon behind it,
    // and twice the version of the SDK (8 bytes, big-endian).
    private static let recordHeader = 5
    private static let sdkVersionSize = 8

    static func isElf(_ start: [UInt8], offset: Int = 0) -> Bool { start.count - offset >= elfHeaderSize && start.hasAt(offset, "\u{7F}ELF") }

    /// True for a signed program in the newer or the older form.
    static func isSigned(_ start: [UInt8]) -> Bool { start.count >= headerSize && (start.u32le(0) == magic || start.u32le(0) == olderMagic) }

    /// True for a file that is stored as it is in the image. The console reads the blocks of signed programs directly.
    static func isModule(_ start: [UInt8]) -> Bool { start.count >= 4 && start.u32le(0) == magic }

    /// True for an ELF file with a program for the graphics processor. It is never signed.
    static func isGraphicsProgram(_ start: [UInt8]) -> Bool { isElf(start) && start.u16le(0x10) == executable && start.u16le(0x12) == graphicsProcessor }

    /// True for a fake-signed program for the PS5 with the form of the publishing tools. `start` has its first ``headerWindow`` bytes.
    static func hasPackageForm(_ start: [UInt8]) -> Bool {
        if start.count < headerSize || start.u32le(0) != magic || start.u8(4) != 0x10 || start.u32le(8) != programType { return false }
        let entries = start.u16le(0x18)
        let elf = headerSize + entries * entrySize
        // kstuff gives a program the rights of a PS4 program when its ABI version is below 2.
        return start.u16le(0x0E) == metaSize(entries) && elf + elfHeaderSize <= start.count && start.u8(elf + 8) >= 2
    }

    /// Signs a decrypted program.
    /// - Parameter versionData: Version data for a program that has none, see ``createVersion(_:_:)``.
    static func sign(_ program: RandomSource, _ versionData: [UInt8]?, _ operation: Operation) throws -> SignedProgram {
        var start = try program.readUpTo(0, elfHeaderSize)
        if !isElf(start) { throw FormatException(t(mark("LibProsperoPkg", "This is not an ELF file."))) }
        if start.u8(4) != 2 || start.u8(5) != 1 {
            throw FormatException(t(mark("LibProsperoPkg", "This ELF file is not for the PS5. Its programs have 64 bits and are little-endian.")))
        }
        try correctHeader(&start)
        let size = start.u16le(0x36)
        if size != programHeaderSize {
            throw FormatException(t(mark("LibProsperoPkg", "The ELF file is damaged. Its program headers have {0} instead of {1} bytes."), size, programHeaderSize))
        }
        let table = start.i64le(0x20)
        if table != elfHeaderSize {
            throw FormatException(t(mark("LibProsperoPkg", "The program headers of the ELF file have to be at 0x{0}. They are at 0x{1}."), "40", hex(table)))
        }
        let headers = elfHeaderSize + start.u16le(0x38) * programHeaderSize
        if headers > program.size { throw FormatException(t(mark("LibProsperoPkg", "The ELF file is not complete."))) }
        var elf = try program.readAt(0, headers)
        elf.put(0, start)

        var segments: [Content] = []
        var versionContent: Content?
        for i in 0..<start.u16le(0x38) {
            let header = elfHeaderSize + i * programHeaderSize
            let type = elf.u32le(header)
            let offset = elf.i64le(header + 0x08)
            let length = elf.i64le(header + 0x20)
            if length == 0 || (type != load && type != moduleData && type != relro && type != comment && type != version) { continue }
            if !isInside(offset, length, program.size) {
                // Programs from the memory of a console often end in front of their version. They start without it.
                if type == version || type == comment { continue }
                throw FormatException(t(mark("LibProsperoPkg", "The ELF file is damaged. Segment {0} goes beyond its end."), i))
            }
            let content = Content(header: i, size: length, offset: offset)
            if type == version { versionContent = content } else { segments.append(content) }
        }
        return try create(elf, segments, versionContent ?? contentOf(versionData), nil) {
            Identity(authorityId: nil, appVersion: 0, firmwareVersion: 0, digest: try digestOf(program, elf, operation))
        }
    }

    /// Brings a program that another tool has fake-signed into the form of this app. Its code, version and rights stay the same.
    /// - Parameter versionData: Version data for a program that has none, see ``createVersion(_:_:)``.
    /// - Returns: Nil when the program is not fake-signed or already has this form.
    static func renew(_ program: RandomSource, _ versionData: [UInt8]?, _ operation: Operation) throws -> SignedProgram? {
        // The sizes of the header and of the metadata have 16 bits.
        let start = try program.readUpTo(0, 2 * headerWindow)
        if !isSigned(start) { return nil }
        let entries = start.u16le(0x18)
        let wholeHeader = start.u16le(0x0C)
        let elfStart = headerSize + entries * entrySize
        if elfStart > program.size { throw FormatException(t(mark("LibProsperoPkg", "The table of the segments is damaged."))) }
        if wholeHeader > program.size { throw FormatException(t(mark("LibProsperoPkg", "The program is not complete."))) }
        if elfStart + elfHeaderSize > wholeHeader || !isElf(start, offset: elfStart) { return nil }
        let count = start.u16le(elfStart + 0x38)
        let elfEnd = elfStart + elfHeaderSize + count * programHeaderSize
        let extended = align(elfEnd)
        if extended + extendedSize > wholeHeader || start.i64le(extended + 0x08) != fakeProgram { return nil }
        let flags = (0..<entries).map { start.i64le(headerSize + $0 * entrySize) }
        if flags.contains(where: { $0 & (encrypted | packed) != 0 }) { return nil }

        var segments: [Content] = []
        var end = 0
        for i in 0..<entries where flags[i] & inBlocks != 0 {
            let number = flags[i] >> 20 & 0xFFFF
            let offset = start.i64le(headerSize + i * entrySize + 0x08)
            let size = start.i64le(headerSize + i * entrySize + 0x10)
            if !isInside(offset, size, program.size) {
                if number < count && start.u32le(elfStart + elfHeaderSize + number * programHeaderSize) == comment { continue }
                throw FormatException(t(mark("LibProsperoPkg", "The signed program is damaged. Segment {0} goes beyond its end."), number))
            }
            segments.append(Content(header: number, size: size, offset: offset))
            end = max(end, offset + size)
        }
        if segments.isEmpty { return nil }

        let versionContent = try findVersion(program, end).map { Content(header: 0, size: program.size - $0, offset: $0) }
        let rights = wholeHeader + placeOfRights(entries)
        let metaEnd = wholeHeader + start.u16le(0x0E)
        let hasRights = rights + 8 + rightsSize <= min(start.count, metaEnd) && start.i64le(rights) == rightsSize

        let authority = start.i64le(extended)
        let identity = Identity(
            authorityId: usualAuthorities.contains(authority) ? nil : authority, appVersion: start.i64le(extended + 0x10), firmwareVersion: start.i64le(extended + 0x18),
            digest: start.part(extended + 0x20, 0x20)
        )
        var elf = start.part(elfStart, elfEnd - elfStart)
        try correctHeader(&elf)
        let result = try create(elf, segments, versionContent ?? contentOf(versionData), hasRights ? start.part(rights + 8, rightsSize) : nil) { identity }
        return try result.isSameAs(program, operation) ? nil : result
    }

    /// Corrects an ELF header for a console: a header without a processor gets x86-64, the system becomes FreeBSD, an ABI version below 2 becomes 2, and a missing
    /// type becomes a program. Without it kstuff treats the program as one for the PS4. Other values are kept.
    private static func correctHeader(_ elf: inout [UInt8]) throws {
        if elf.u8(4) != 2 { throw FormatException(t(mark("LibProsperoPkg", "This ELF file is not for the PS5. Its programs have 64 bits."))) }
        if elf.u8(5) != 1 { throw FormatException(t(mark("LibProsperoPkg", "This ELF file is not for the PS5. Its programs are little-endian."))) }
        let machine = elf.u16le(0x12)
        if machine != 0 && machine != 0x3E {
            throw FormatException(t(mark("LibProsperoPkg", "The program is for another processor (machine 0x{0}). A console needs x86-64."), hex(machine, digits: 4)))
        }
        elf.putU16le(0x12, 0x3E)
        if elf[7] == 0 || elf[7] == 3 { elf[7] = 9 }
        if elf[8] < 2 { elf[8] = 2 }
        if elf.u16le(0x10) == 0 { elf.putU16le(0x10, executable) }
    }

    private static func contentOf(_ data: [UInt8]?) -> Content? { data.map { Content(header: 0, size: $0.count, offset: 0, data: $0) } }

    private static func isInside(_ offset: Int, _ size: Int, _ end: Int) -> Bool { offset >= 0 && size >= 0 && offset <= end && size <= end - offset }

    private static func create(_ elf: [UInt8], _ segments: [Content], _ version: Content?, _ rights: [UInt8]?, _ identify: () throws -> Identity) throws -> SignedProgram {
        if segments.isEmpty { throw FormatException(t(mark("LibProsperoPkg", "The program has no segments with content."))) }
        let entries = segments.count * 2
        let elfStart = headerSize + entries * entrySize
        let extended = align(elfStart + elf.count)
        let wholeHeader = extended + extendedSize + controlSize
        let metaSize = metaSize(entries)
        if wholeHeader > 0xFFFF || metaSize > 0xFFFF { throw FormatException(t(mark("LibProsperoPkg", "The program has too many segments ({0})."), segments.count)) }

        var header = bytes(wholeHeader + metaSize)
        var pieces: [Piece] = []
        var end = header.count
        for (i, segment) in segments.enumerated() {
            // The digests have the number of the entry with the data, the data has the one of its program header.
            let digests = align(end)
            let digestsSize = (segment.size + blockSize - 1) / blockSize * digestSize
            let data = digests + digestsSize
            putEntry(&header, i * 2, (i * 2 + 1) << 20 | 0x10004, digests, digestsSize)
            putEntry(&header, i * 2 + 1, segment.header << 20 | 0x2804, data, segment.size)
            pieces.append(Piece(place: data, size: segment.size, offset: segment.offset, data: nil))
            end = data + segment.size
            if end > mostBytes { throw FormatException(t(mark("LibProsperoPkg", "The program is too large."))) }
        }
        if let version { pieces.append(Piece(place: end, size: version.size, offset: version.offset, data: version.data)) }
        let size = end + (version?.size ?? 0)
        if size > mostBytes { throw FormatException(t(mark("LibProsperoPkg", "The program is too large."))) }

        header.putI32le(0x00, magic)
        header[0x04] = 0x10
        header[0x05] = 1
        header[0x06] = 1
        header[0x07] = 0x12
        header.putI32le(0x08, programType)
        header.putU16le(0x0C, wholeHeader)
        header.putU16le(0x0E, metaSize)
        header.putI64le(0x10, end)
        header.putU16le(0x18, entries)
        header.putU16le(0x1A, 0x32)
        header.put(elfStart, elf)
        let identity = try identify()
        header.putI64le(extended, identity.authorityId ?? (libraries.contains(elf.u16le(0x10)) ? libraryAuthority : programAuthority))
        header.putI64le(extended + 0x08, fakeProgram)
        header.putI64le(extended + 0x10, identity.appVersion)
        header.putI64le(extended + 0x18, identity.firmwareVersion)
        header.put(extended + 0x20, identity.digest)
        header.putI64le(extended + extendedSize, 3)
        if let rights {
            let place = wholeHeader + placeOfRights(entries)
            header.putI64le(place, rightsSize)
            header.put(place + 8, rights)
        }
        pieces.insert(Piece(place: 0, size: header.count, offset: 0, data: header), at: 0)
        return SignedProgram(pieces: pieces, size: size)
    }

    private static func putEntry(_ header: inout [UInt8], _ number: Int, _ flags: Int, _ place: Int, _ size: Int) {
        let at = headerSize + number * entrySize
        header.putI64le(at, flags)
        header.putI64le(at + 0x08, place)
        header.putI64le(at + 0x10, size)
        header.putI64le(at + 0x18, size)
    }

    private static func metaSize(_ entries: Int) -> Int { entries * metaEntrySize + metaBaseSize }

    /// The place in the metadata where kstuff looks for rights.
    private static func placeOfRights(_ entries: Int) -> Int { (entries + 1) * 0x50 }

    private static func align(_ value: Int) -> Int { (value + 15) & ~15 }

    /// SHA-256 of the ELF file with its corrected header.
    private static func digestOf(_ program: RandomSource, _ elf: [UInt8], _ operation: Operation) throws -> [UInt8] {
        let digest = Digests.sha256()
        digest.update(elf)
        var buffer = bytes(min(1 << 20, max(1, program.size - elf.count)))
        var position = elf.count
        while position < program.size {
            try operation.throwIfCancelled()
            let count = min(buffer.count, program.size - position)
            try program.readFully(position, &buffer, offset: 0, count: count)
            digest.update(buffer, offset: 0, count: count)
            position += count
        }
        return digest.digest()
    }

    /// True when the program already is as this one.
    private func isSameAs(_ program: RandomSource, _ operation: Operation) throws -> Bool {
        if size != program.size { return false }
        let own = open(program)
        var mine = bytes(min(1 << 20, size))
        var other = bytes(mine.count)
        for position in stride(from: 0, to: size, by: mine.count) {
            try operation.throwIfCancelled()
            let count = min(mine.count, size - position)
            try own.readFully(position, &mine, offset: 0, count: count)
            try program.readFully(position, &other, offset: 0, count: count)
            if memcmp(mine, other, count) != 0 { return false }
        }
        return true
    }

    // MARK: Version data

    /// Reads the version of the SDK that a program was made with. Returns nil when the program does not have it.
    static func findSdkVersion(_ program: RandomSource) throws -> Int? {
        let start = try program.readUpTo(0, elfHeaderSize)
        if isElf(start) {
            let table = start.u16le(0x38) * programHeaderSize
            if start.u8(4) != 2 || start.i64le(0x20) != elfHeaderSize || elfHeaderSize + table > program.size { return nil }
            let headers = try program.readAt(elfHeaderSize, table)
            for header in stride(from: 0, to: table, by: programHeaderSize) where headers.u32le(header) == version {
                let offset = headers.i64le(header + 0x08)
                let size = headers.i64le(header + 0x20)
                if isInside(offset, size, program.size) { return try readVersion(program, offset, offset + size) }
            }
            return nil
        }
        if !isSigned(start) { return nil }
        let table = start.u16le(0x18) * entrySize
        if headerSize + table > program.size || start.u16le(0x0C) > program.size { return nil }
        let entries = try program.readAt(headerSize, table)
        var end = 0
        for entry in stride(from: 0, to: table, by: entrySize) where entries.i64le(entry) & inBlocks != 0 {
            // Damaged values can be larger than any file.
            let last = entries.i64le(entry + 0x08) &+ entries.i64le(entry + 0x10)
            if last < 0 || last > program.size { return nil }
            end = max(end, last)
        }
        return end == 0 ? nil : try findVersion(program, end).flatMap { try readVersion(program, $0, program.size) }
    }

    /// The place of the version data behind the segments. Some tools fill the last segment up to 16 bytes in the header, but write the version directly behind it.
    private static func findVersion(_ program: RandomSource, _ end: Int) throws -> Int? {
        try [end, align(end)].first { try readVersion(program, $0, program.size) != nil }
    }

    /// Returns the highest version of the SDK in version data, or nil when it is something else.
    private static func readVersion(_ source: RandomSource, _ start: Int, _ end: Int) throws -> Int? {
        if start >= end { return nil }
        var highest: UInt = 0
        var position = start
        let input = BufferedInput(source.asInput(position: start))
        while position < end {
            let header = try input.readUpTo(min(recordHeader, end - position))
            if header.count < recordHeader || header[0] != 0 || header[1] != 0 || header[4] != 8 { return nil }
            let size = max(0, header.u16le(2) - 1)
            let name = size - 2 * sdkVersionSize
            if name < 1 || size > end - position - recordHeader { return nil }
            let rest = try input.readUpTo(size)
            if rest.count < size || rest[name - 1] != UInt8(ascii: ":") { return nil }
            let version = rest.i64be(name)
            if version != rest.i64be(name + sdkVersionSize) { return nil }
            highest = max(highest, UInt(bitPattern: version))
            position += recordHeader + size
        }
        return Int(bitPattern: highest)
    }

    /// Makes version data for a program without its own. `name` is the name of the program without its ending.
    static func createVersion(_ name: String, _ sdkVersion: Int) -> [UInt8] {
        let text = FileSystem.bytesOf(name + ":")
        var data = bytes(recordHeader + text.count + 2 * sdkVersionSize)
        data.putU16le(2, data.count - 4)
        data[4] = 8
        data.put(recordHeader, text)
        data.putI64be(recordHeader + text.count, sdkVersion)
        data.putI64be(recordHeader + text.count + sdkVersionSize, sdkVersion)
        return data
    }
}
