import Foundation

/// One part of the program in a SELF file.
struct SelfSegment: Hashable {
    let offset: Int
    let size: Int
    let compression: Int
    let encryption: Int
    let unknown1: Int
    let unknown2: Int

    var isCompressed: Bool { compression == 2 }

    var isEncrypted: Bool { encryption == 1 }
}

/// A block of additional data: 1 = control flags, 2 = digests and required firmware, 3 = NP-DRM data.
struct SelfControlInfo {
    let type: Int
    let position: Int
    let data: [UInt8]
}

struct ElfProgramHeader: Hashable {
    let type: Int
    let flags: Int
    let offset: Int
    let virtualAddress: Int
    let physicalAddress: Int
    let fileSize: Int
    let memorySize: Int
    let alignment: Int
}

struct ElfSectionHeader: Hashable {
    let name: Int
    let type: Int
    let flags: Int
    let address: Int
    let offset: Int
    let size: Int
    let link: Int
    let info: Int
    let alignment: Int
    let entrySize: Int
}

/// Header of an ELF file.
struct ElfHeader: Hashable {
    let is64Bit: Bool
    let type: Int
    let machine: Int
    let version: Int
    let entry: Int
    let programHeaders: Int
    let sectionHeaders: Int
    let flags: Int
    let headerSize: Int
    let programHeaderSize: Int
    let programHeaderCount: Int
    let sectionHeaderSize: Int
    let sectionHeaderCount: Int
    let nameSection: Int
}

/// The readable header of a signed PS3 program (SELF, SPRX, EBOOT.BIN). Encrypted parts are not touched. Numbers with 64 bits have no sign: large ones are negative here.
final class SelfFile {
    /// The "SCE" signature.
    static let magic = 0x5343_4500
    private static let maxHeaders = 512

    /// Number of the key pair. 0x8000 marks programs for debug consoles, which are not encrypted.
    let keyRevision: Int
    let category: Int
    let metadataOffset: Int
    let headerLength: Int
    /// Size of the program without the header.
    let fileSize: Int
    let infoOffset: Int
    let elfOffset: Int
    let programHeaderOffset: Int
    let sectionHeaderOffset: Int
    let segmentInfoOffset: Int
    let versionOffset: Int
    let controlOffset: Int
    let controlSize: Int
    let authorityId: Int
    let vendorId: Int
    /// 4 = application, 8 = NP-DRM application, others belong to the system.
    let programType: Int
    let programVersion: Int
    let elf: ElfHeader
    let controlInfos: [SelfControlInfo]
    let segments: [SelfSegment]
    let programHeaders: [ElfProgramHeader]
    /// Nil when they are outside of the readable file, which is normal for games.
    let sectionHeaders: [ElfSectionHeader]?

    private init(_ file: RandomSource) throws {
        let head = try file.readAt(0, 0x70)
        if head.u32be(0) != Self.magic { throw UserException(t("This is not a signed PS3 program. It has no SCE header.")) }
        try Self.checkKind(head)
        keyRevision = head.u16be(8)
        category = head.u16be(0x0A)
        metadataOffset = head.u32be(0x0C)
        headerLength = head.i64be(0x10)
        fileSize = head.i64be(0x18)
        infoOffset = head.i64be(0x28)
        elfOffset = head.i64be(0x30)
        programHeaderOffset = head.i64be(0x38)
        sectionHeaderOffset = head.i64be(0x40)
        segmentInfoOffset = head.i64be(0x48)
        versionOffset = head.i64be(0x50)
        controlOffset = head.i64be(0x58)
        controlSize = head.i64be(0x60)

        let info = try file.readAt(infoOffset, 0x18)
        authorityId = info.i64be(0)
        vendorId = info.u32be(8)
        programType = info.u32be(0x0C)
        programVersion = info.i64be(0x10)

        elf = try Self.readElf(file.readAt(elfOffset, 0x40))
        controlInfos = try Self.readControlInfos(file, controlOffset, controlSize)
        segments = segmentInfoOffset == 0 ? [] : try Self.readTable(file, segmentInfoOffset, elf.programHeaderCount, 0x20) { data, i in
            SelfSegment(
                offset: data.i64be(i), size: data.i64be(i + 8), compression: data.u32be(i + 0x10), encryption: data.u32be(i + 0x1C), unknown1: data.u32be(i + 0x14),
                unknown2: data.u32be(i + 0x18))
        }
        programHeaders = try Self.readProgramHeaders(file, programHeaderOffset, elf)
        sectionHeaders = try Self.readSectionHeaders(file, sectionHeaderOffset, elf)
    }

    /// Reads the header of a program. The positions in it count from the start of the source.
    static func read(_ source: RandomSource) throws -> SelfFile {
        do {
            return try SelfFile(source)
        } catch let error as EOFException {
            throw UserException(t("The program is damaged or incomplete: its header points outside of the file."), cause: error)
        }
    }

    static func read(_ file: StorageFile) throws -> SelfFile { try use(file.open()) { try read($0) } }

    /// Stops when the header belongs to something else than a program of the PS3.
    static func checkKind(_ head: [UInt8]) throws {
        let category = head.u16be(0x0A)
        switch category {
        case 1: break
        case 2: throw UserException(t("This is a revoke list, not a program."))
        case 3: throw UserException(t("This is a system package, not a program."))
        default: throw UserException(t("The file type {0} is unknown. Only SELF and SPRX files can be read.", category))
        }
        if head.u32be(4) != 2 { throw UserException(t("This program is not for the PS3.")) }
    }

    var isDebug: Bool { keyRevision & 0x8000 != 0 }

    private var digest: SelfControlInfo? { controlInfos.first { $0.type == 2 && $0.data.count >= 0x40 } }

    /// Position of the 8 bytes with the required firmware from the start of the file, or nil when the program does not state one.
    var firmwarePosition: Int? { digest.map { $0.position + 0x38 } }

    /// Required firmware as decimal number: 42100 for 4.21. Nil when the program does not state one.
    var firmware: Int? {
        guard let value = digest?.data.i64be(0x38), value != 0 else { return nil }
        return value
    }

    /// "4.21", or "" when the program does not state a firmware.
    var firmwareText: String {
        guard let firmware, (10_000..<100_000).contains(firmware) else { return "" }
        return "\(firmware / 10_000).\(two(firmware % 10_000 / 100))"
    }

    /// Content ID of NP-DRM programs, or "".
    var contentId: String {
        guard let info = controlInfos.first(where: { $0.type == 3 && $0.data.count >= 0x50 }) else { return "" }
        return info.data.zeroTerminated(0x20, 0x30, encoding: .ascii).replacingOccurrences(of: "\u{FFFD}", with: "?")
    }

    private static func readElf(_ data: [UInt8]) throws -> ElfHeader {
        if data.u32be(0) != 0x7F45_4C46 { throw UserException(t("The program is damaged: it has no ELF header.")) }
        // The addresses in front have another size, and everything behind them stands at another place.
        let is64Bit = data[4] == 2
        let rest = is64Bit ? 48 : 36
        return ElfHeader(
            is64Bit: is64Bit, type: data.u16be(16), machine: data.u16be(18), version: data.u32be(20), entry: is64Bit ? data.i64be(24) : data.u32be(24),
            programHeaders: is64Bit ? data.i64be(32) : data.u32be(28), sectionHeaders: is64Bit ? data.i64be(40) : data.u32be(32), flags: data.u32be(rest),
            headerSize: data.u16be(rest + 4), programHeaderSize: data.u16be(rest + 6), programHeaderCount: data.u16be(rest + 8), sectionHeaderSize: data.u16be(rest + 10),
            sectionHeaderCount: data.u16be(rest + 12), nameSection: data.u16be(rest + 14))
    }

    private static func readControlInfos(_ file: RandomSource, _ offset: Int, _ size: Int) throws -> [SelfControlInfo] {
        var list: [SelfControlInfo] = []
        let size = UInt(bitPattern: size)
        var position = 0
        // The numbers of a damaged program can be anything, so sums must not stop the app.
        while size >= UInt(position) + 16 && list.count < 32 {
            let start = try file.readAt(offset &+ position, 8)
            let length = start.u32be(4)
            if length < 16 || UInt(position + length) > size || length > 1 << 16 { break }
            list.append(SelfControlInfo(type: start.u32be(0), position: offset &+ position, data: try file.readAt(offset &+ position, length)))
            position += length
        }
        return list
    }

    private static func readProgramHeaders(_ file: RandomSource, _ position: Int, _ elf: ElfHeader) throws -> [ElfProgramHeader] {
        try readTable(file, position, elf.programHeaderCount, max(elf.is64Bit ? 0x38 : 0x20, elf.programHeaderSize)) { data, i in
            if elf.is64Bit {
                return ElfProgramHeader(
                    type: data.u32be(i), flags: data.u32be(i + 4), offset: data.i64be(i + 8), virtualAddress: data.i64be(i + 16), physicalAddress: data.i64be(i + 24),
                    fileSize: data.i64be(i + 32), memorySize: data.i64be(i + 40), alignment: data.i64be(i + 48))
            }
            return ElfProgramHeader(
                type: data.u32be(i), flags: data.u32be(i + 24), offset: data.u32be(i + 4), virtualAddress: data.u32be(i + 8), physicalAddress: data.u32be(i + 12),
                fileSize: data.u32be(i + 16), memorySize: data.u32be(i + 20), alignment: data.u32be(i + 28))
        }
    }

    private static func readSectionHeaders(_ file: RandomSource, _ position: Int, _ elf: ElfHeader) throws -> [ElfSectionHeader]? {
        if elf.sectionHeaderCount == 0 { return [] }
        let step = max(elf.is64Bit ? 0x40 : 0x28, elf.sectionHeaderSize)
        if position <= 0 || position > file.size - min(elf.sectionHeaderCount, maxHeaders) * step { return nil }
        return try readTable(file, position, elf.sectionHeaderCount, step) { data, i in
            if elf.is64Bit {
                return ElfSectionHeader(
                    name: data.u32be(i), type: data.u32be(i + 4), flags: data.i64be(i + 8), address: data.i64be(i + 16), offset: data.i64be(i + 24), size: data.i64be(i + 32),
                    link: data.u32be(i + 40), info: data.u32be(i + 44), alignment: data.i64be(i + 48), entrySize: data.i64be(i + 56))
            }
            return ElfSectionHeader(
                name: data.u32be(i), type: data.u32be(i + 4), flags: data.u32be(i + 8), address: data.u32be(i + 12), offset: data.u32be(i + 16), size: data.u32be(i + 20),
                link: data.u32be(i + 24), info: data.u32be(i + 28), alignment: data.u32be(i + 32), entrySize: data.u32be(i + 36))
        }
    }

    /// Reads the entries of a table. `entry` gets the data and the place of its entry.
    private static func readTable<T>(_ file: RandomSource, _ position: Int, _ count: Int, _ step: Int, _ entry: ([UInt8], Int) -> T) throws -> [T] {
        let used = min(count, maxHeaders)
        let data = try file.readAt(position, used * step)
        return (0..<used).map { entry(data, $0 * step) }
    }
}
