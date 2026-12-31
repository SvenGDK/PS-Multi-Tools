import Foundation

/// What a file with the extension of a program is.
enum Ps5ExecutableKind {
    /// Data with an extension such as .bin.
    case other
    /// Decrypted program or library of a PS4 or PS5. It can be changed and signed.
    case decrypted
    /// ELF file made for something else, for example a payload.
    case otherElf
    /// Signed by Sony or with a fake signature.
    case signed
}

/// Programs and libraries in the folder of a PS5 app.
enum Ps5Executables {
    private static let endings: Set<String> = [".prx", ".sprx", ".elf", ".self", ".bin"]

    static func identify(_ file: StorageFile) throws -> Ps5ExecutableKind { try use(file.open()) { try identify($0) } }

    static func identify(_ source: RandomSource) throws -> Ps5ExecutableKind {
        let head = try source.readUpTo(0, 0x40)
        if head.count < 4 { return .other }
        if [0x4F15_3D1D, 0x5414_F5EE].contains(head.u32be(0)) { return .signed }
        if head.count < 0x40 || !head.hasAt(0, "\u{7F}ELF") { return .other }
        // 64-bit file whose type is one of Sony's: program (FE00, FE10) or library (FE0C, FE18).
        return head.u8(4) == 2 && head.u16le(0x10) >= 0xFE00 ? .decrypted : .otherElf
    }

    /// True for a program that starts from a package: a decrypted one, which gets its signature there, or one with a fake signature. The programs of the store
    /// are encrypted.
    static func canStart(_ file: StorageFile) throws -> Bool { try use(file.open()) { try Ps5Programs.inspect(file.name, $0).canStart } }

    /// All files with the extension of a program and their paths, sorted by path. Folders with the given names are left out.
    static func find(_ folder: StorageFolder, withoutFolders: Set<String> = [], operation: Operation? = nil) throws -> [(path: String, file: StorageFile)] {
        let left = Set(withoutFolders.map { $0.lowercased() })
        var files: [(path: String, file: StorageFile)] = []
        try folder.visit(operation) { path, entry in
            let isLeft = path.split(separator: "/").dropLast().contains { left.contains($0.lowercased()) }
            if let file = entry as? StorageFile, !isLeft, endings.contains(FileNames.ending(file.name)) { files.append((path, file)) }
            return true
        }
        return files.sortedBy { $0.path.lowercased() }
    }
}
