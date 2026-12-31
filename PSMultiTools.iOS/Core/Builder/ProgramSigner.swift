// From LibProsperoPkg, a library for building and inspecting PS5 packages.
// Copyright (C) 2026 SvenGDK. License: GNU General Public License, version 3
import Foundation

/// Fake-signs the programs of an application, and brings programs of other tools into the form that a package needs, see ``SignedProgram``.
enum ProgramSigner {
    static let mainProgram = "eboot.bin"

    /// Libraries of a console in this folder are loaded in the place of its own ones. Tools for older systems make them, and they are not changed when they are
    /// signed.
    private static let replacedLibraries = "fakelib"

    /// Every package has the encrypted right.sprx here. The console loads it with its own keys.
    private static let systemModules = "sce_sys/about/"

    private static let endings = [".elf", ".prx", ".sprx"]

    /// Large files need time to open, and more threads do not read files faster.
    private static let threads = 8

    /// So many files are looked at in one go of a thread.
    private static let filesAtOnce = 32

    /// True for the names that programs have: eboot.bin and files that end with .elf, .prx or .sprx.
    static func hasProgramName(_ path: String) -> Bool {
        let name = SourceTree.split(path).name.lowercased()
        return name == mainProgram || endings.contains { name.hasSuffix($0) }
    }

    /// True for an ELF file with the name of a program, or with any name when its type is one of the console. Other ELF files are data of the application.
    /// - Parameter start: Its first bytes, at least the header.
    private static func needsSignature(_ path: String, _ start: [UInt8]) -> Bool {
        if !SignedProgram.isElf(start) || SignedProgram.isGraphicsProgram(start) { return false }
        return hasProgramName(path) || (start[4] == 2 && start[0x11] == 0xFE)
    }

    /// Signs all programs and finds out which files are modules. The files on the drive stay as they are.
    /// - Parameters:
    ///   - sdkVersion: The version of the SDK for programs that do not have it, or 0. The one of the main program counts more.
    ///   - warnings: Gets the programs that could not be signed.
    static func sign(_ files: SourceTree, _ sdkVersion: Int, _ warnings: inout [String], _ operation: Operation) throws -> SourceTree {
        let version = try files.find(mainProgram).flatMap { try use($0.open()) { try SignedProgram.findSdkVersion($0) } } ?? sdkVersion
        let starts = try readStarts(files.files, operation)
        var number = 0
        return try files.change { file in
            try operation.throwIfCancelled()
            let start = starts[number]
            number += 1
            var signed: SourceFile?
            do {
                signed = try signFile(file, start, version, operation)
            } catch let error as FormatException {
                warnings.append(t(mark("LibProsperoPkg", "{0} could not be fake-signed. {1}"), file.path, error.message))
            }
            guard let signed else { return file.asModule(SignedProgram.isModule(start)) }
            operation.log(t(mark("LibProsperoPkg", "Fake-signed {0} ({1} -> {2} bytes)."), file.path, Texts.number(file.size), Texts.number(signed.size)))
            return signed
        }
    }

    /// The first bytes tell what a file is. Every file is opened only once for it, because that is slow in folders of other apps.
    private static func readStarts(_ files: [SourceFile], _ operation: Operation) throws -> [[UInt8]] {
        let workers = Workers(threads: threads)
        defer { workers.close() }
        let parts = files.chunked(filesAtOnce).map { part in
            workers.start {
                try part.map { file in
                    try operation.throwIfCancelled()
                    return try file.readStart(SignedProgram.elfHeaderSize)
                }
            }
        }
        return try parts.flatMap { try $0.await() }
    }

    /// Signs one file. Returns nil when the file stays as it is.
    private static func signFile(_ file: SourceFile, _ start: [UInt8], _ sdkVersion: Int, _ operation: Operation) throws -> SourceFile? {
        let isElf = needsSignature(file.path, start)
        if !isElf {
            if !SignedProgram.isSigned(start) || SourceTree.isIn(file.path, replacedLibraries) { return nil }
            if SignedProgram.hasPackageForm(try file.readStart(SignedProgram.headerWindow)) { return nil }
        }
        let version = sdkVersion == 0 ? nil : SignedProgram.createVersion(SourceTree.split(file.path).name.substringBeforeLast("."), sdkVersion)
        let program = try use(file.open()) { try isElf ? SignedProgram.sign($0, version, operation) : SignedProgram.renew($0, version, operation) }
        guard let program else { return nil }
        return SourceFile(path: file.path, size: program.size, isModule: true) { program.open(try file.open()) }
    }

    /// The programs that are still encrypted, for the notes about a package.
    static func findEncrypted(_ files: SourceTree) throws -> [String] {
        try files.files.filter { file in
            guard hasProgramName(file.path), !file.path.hasPrefixIgnoreCase(systemModules) else { return false }
            return Ps5Programs.inspect(file.path, try file.readStart(Ps5Programs.headerWindow)).kind == .encrypted
        }.map(\.path)
    }
}
