// The rules come from LibProsperoPkg - A library for building and inspecting PS5 packages.
// Copyright (C) 2026 SvenGDK
// License: GNU General Public License, version 3
import Foundation

/// What a program or library is.
enum Ps5ProgramKind {
    /// The file is no program.
    case notExecutable
    /// A plain ELF file. It starts after the package builder has signed it.
    case plainElf
    /// A fake-signed program. It can start.
    case fakeSigned
    /// A readable program with another signature. It cannot start.
    case otherSignature
    /// A program whose header is damaged or not complete.
    case damaged
    /// An encrypted program. Only the console that it was made for can start it.
    case encrypted
}

/// A program or library of an app.
struct Ps5Program: CustomStringConvertible {
    /// Its path in the folder of the app.
    let path: String
    let kind: Ps5ProgramKind
    /// The authority ID in its signature, or 0 when it has none.
    let authorityId: Int
    /// True when it can start: in a folder after the package builder has packed it, in a package as it is.
    let canStart: Bool
    /// The same in one sentence for the user.
    let note: String

    var description: String { path }
}

/// Tells whether a console with kstuff can start a program. It starts when it is readable and fake-signed. The package builder signs plain ELF files and renews
/// older signatures, so both are only a problem in a finished package.
///
/// A signed program starts with a header of 32 bytes and 32 bytes for each part. The header of the ELF file and its program headers follow, filled up to 16
/// bytes, then the authority ID and the type of the program (1 = fake-signed). All values are little-endian.
enum Ps5Programs {
    /// The header has its size in 16 bits, so this is always enough.
    static let headerWindow = 0x10000

    static let mainProgram = "eboot.bin"

    private static let magic = 0xEEF5_1454
    /// The magic of the older form. Everything behind it is the same.
    private static let olderMagic = 0x1D3D_154F
    private static let headerSize = 0x20
    private static let partSize = 0x20
    private static let elfHeaderSize = 0x40
    private static let programHeaderSize = 0x38
    private static let signatureSize = 0x40
    private static let publishingType = 0x1000_0101
    private static let fakeProgram = 1

    private static let encrypted = 0x2
    private static let packed = 0x8

    /// Every package has the encrypted right.sprx here. The console loads it with its own keys.
    private static let systemModules = "sce_sys/about/"

    /// Libraries in this folder take the place of the ones of the console.
    private static let replacedLibraries = "fakelib/"

    /// What the header of a signed program tells.
    private struct SignedProgram {
        /// The flags of all parts together.
        let flags: Int
        var hasElf = false
        var isForPs4 = false
        var authorityId = 0
        var programType: Int?
    }

    /// True for the files that the console loads: eboot.bin is found by its name, libraries by their ending.
    static func hasModuleName(_ path: String) -> Bool {
        path.equalsIgnoreCase(mainProgram) || ((path.hasSuffixIgnoreCase(".prx") || path.hasSuffixIgnoreCase(".sprx")) && !path.hasPrefixIgnoreCase(systemModules))
    }

    /// For sorting: eboot.bin first, then the libraries by name.
    static func order(_ a: Ps5Program, _ b: Ps5Program) -> Bool {
        let isMain = a.path.equalsIgnoreCase(mainProgram)
        return isMain == b.path.equalsIgnoreCase(mainProgram) ? a.path.lowercased() < b.path.lowercased() : isMain
    }

    static func inspect(_ path: String, _ source: RandomSource) throws -> Ps5Program { inspect(path, try source.readUpTo(0, headerWindow)) }

    /// - Parameter start: The first bytes of the file, ``headerWindow`` are enough.
    static func inspect(_ path: String, _ start: [UInt8]) -> Ps5Program {
        func result(_ kind: Ps5ProgramKind, _ authorityId: Int, _ canStart: Bool, _ note: String) -> Ps5Program {
            Ps5Program(path: path, kind: kind, authorityId: authorityId, canStart: canStart, note: note)
        }
        if isElf(start, 0) {
            return result(.plainElf, 0, true, t(mark("LibProsperoPkg", "This is a plain ELF file. It starts after the package builder has signed it.")))
        }
        if !isSigned(start) { return result(.notExecutable, 0, false, t(mark("LibProsperoPkg", "This is not a program."))) }
        if let problem = problemOf(start) { return result(.damaged, 0, false, t(mark("LibProsperoPkg", "The header of the program cannot be read. {0}"), problem)) }

        let program = parse(start)
        if !program.hasElf || program.flags & encrypted != 0 {
            return result(.encrypted, program.authorityId, false, t(mark("LibProsperoPkg", "The program is encrypted and cannot start.")))
        }
        guard let type = program.programType else { return result(.damaged, 0, false, t(mark("LibProsperoPkg", "The signature of the program is not complete."))) }
        if type != fakeProgram {
            return result(.otherSignature, program.authorityId, false, t(mark("LibProsperoPkg", "The program has another signature and cannot start.")))
        }
        if program.flags & packed != 0 {
            let note = t(mark("LibProsperoPkg", "The program is fake-signed, but its data is packed. kstuff cannot read it."))
            return result(.fakeSigned, program.authorityId, false, note)
        }
        return result(.fakeSigned, program.authorityId, true, t(mark("LibProsperoPkg", "The program is fake-signed and can start.")))
    }

    /// In a finished package nothing signs the programs any more.
    static func inspectPacked(_ path: String, _ start: [UInt8]) -> Ps5Program {
        let program = inspect(path, start)
        if !program.canStart || (program.kind == .fakeSigned && (hasPackageForm(start) || path.hasPrefixIgnoreCase(replacedLibraries))) { return program }
        let note: String
        if program.kind == .plainElf {
            note = t(mark("LibProsperoPkg", "The program has no signature and cannot start."))
        } else if parse(start).isForPs4 {
            note = t(mark("LibProsperoPkg", "The program is marked for the PS4, so kstuff gives it the rights of a PS4 program."))
        } else {
            note = t(mark("LibProsperoPkg", "The program has an older signature. It starts from a folder, but not from a package."))
        }
        return Ps5Program(path: path, kind: program.kind, authorityId: program.authorityId, canStart: false, note: note)
    }

    private static func isElf(_ data: [UInt8], _ offset: Int) -> Bool { data.count - offset >= elfHeaderSize && data.hasAt(offset, "\u{7F}ELF") }

    private static func isSigned(_ data: [UInt8]) -> Bool { data.count >= headerSize && [magic, olderMagic].contains(data.u32le(0)) }

    /// True for a fake-signed program for the PS5 with the form of the publishing tools.
    private static func hasPackageForm(_ start: [UInt8]) -> Bool {
        if start.count < headerSize || start.u32le(0) != magic || start.u8(4) != 0x10 || start.u32le(8) != publishingType { return false }
        let parts = start.u16le(0x18)
        let elf = headerSize + parts * partSize
        return start.u16le(0x0E) == parts * 0x60 + 0x1B0 && elf + elfHeaderSize <= start.count && !isForPs4(start, elf)
    }

    /// kstuff gives a program the rights of a PS4 program when the ABI version in its ELF header is below 2.
    private static func isForPs4(_ data: [UInt8], _ elf: Int) -> Bool { data.u8(elf + 8) < 2 }

    private static func problemOf(_ data: [UInt8]) -> String? {
        if headerSize + data.u16le(0x18) * partSize > data.count { return t(mark("LibProsperoPkg", "The table of the segments is damaged.")) }
        return data.u16le(0x0C) > data.count ? t(mark("LibProsperoPkg", "The program is not complete.")) : nil
    }

    private static func parse(_ data: [UInt8]) -> SignedProgram {
        let parts = data.u16le(0x18)
        let elf = headerSize + parts * partSize
        let flags = (0..<parts).reduce(0) { $0 | data.i64le(headerSize + $1 * partSize) }
        if !isElf(data, elf) { return SignedProgram(flags: flags) }
        let end = elf + elfHeaderSize + data.u16le(elf + 0x38) * programHeaderSize
        if end > data.count { return SignedProgram(flags: flags) }
        let signature = (end + 15) & ~15
        if signature + signatureSize > min(data.u16le(0x0C), data.count) { return SignedProgram(flags: flags, hasElf: true, isForPs4: isForPs4(data, elf)) }
        return SignedProgram(flags: flags, hasElf: true, isForPs4: isForPs4(data, elf), authorityId: data.i64le(signature), programType: data.i64le(signature + 8))
    }
}
