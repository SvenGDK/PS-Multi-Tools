import Foundation

/// The patches for system libraries. They are files of the app, so the app sets the function that loads them.
enum PatchFiles {
    /// Gets a path such as "6xx/libSceAgc.bps" and returns the content of the file, nil when it does not exist.
    static let load = Atomic<(String) throws -> [UInt8]?> { _ in nil }
}

/// Sets a lower SDK version in decrypted programs. For 6.xx and 7.xx it also patches system libraries into "fakelib".
enum Backport {
    /// The console loads the libraries in this folder of a game instead of its own.
    static let fakeLibraries = "fakelib"

    private static let backup = ".bak"
    private static let maxLibrary = 128 << 20

    /// Names of the libraries with a patch.
    private static let patched: [Int: [String]] = [
        6: ["libSceAgc", "libSceAgcDriver", "libSceFiber", "libSceNpAuth", "libSceNpAuthAuthorizedAppDialog", "libScePsml", "libSceSaveData.native"],
        7: ["libSceAgc", "libSceAgcDriver", "libSceNpAuth", "libSceNpAuthAuthorizedAppDialog", "libSceSaveData.native"],
    ]

    /// True when there are patches for system libraries.
    static func hasPatches(_ sdk: Ps5Sdk) -> Bool { patched[sdk.firmware] != nil }

    /// The patches for a firmware by the name of the library.
    static func patches(_ sdk: Ps5Sdk) throws -> [String: BpsPatch] {
        var patches: [String: BpsPatch] = [:]
        for name in patched[sdk.firmware] ?? [] {
            let path = "\(sdk.firmware)xx/\(name).bps"
            guard let data = try PatchFiles.load.value(path) else { throw FileNotFoundException(path) }
            patches[name] = try BpsPatch.parse(data)
        }
        return patches
    }

    /// A program or library with its folder.
    private struct Program {
        let path: String
        let file: StorageFile
        let folder: StorageFolder

        var name: String { path.substringAfterLast("/") }

        /// The name of the library in the list of patches.
        var library: String { FileNames.stem(name).lowercased() }

        func backup() throws -> StorageFile? { try folder.find(name + Backport.backup) as? StorageFile }
    }

    /// Changes all decrypted programs in a folder and its subfolders.
    /// - Parameters:
    ///   - keepOriginals: Copies each program to a file with .bak at the end of its name first.
    ///   - patches: Patches for system libraries, normally those of ``patches(_:)``. The patched libraries are saved fake-signed in "fakelib".
    static func run(_ folder: StorageFolder, _ sdk: Ps5Sdk, _ keepOriginals: Bool, _ patches: [String: BpsPatch], _ operation: Operation) throws -> Outcome {
        let folders = KnownFolders(folder)
        let programs = try Ps5Executables.find(folder, withoutFolders: [fakeLibraries], operation: operation).map {
            Program(path: $0.0, file: $0.1, folder: try folders.of($0.0))
        }
        if programs.isEmpty { throw UserException(t("There are no programs or libraries in this folder.")) }

        // The patches are made for unchanged libraries, so they come first.
        let libraries = patches.isEmpty ? 0 : try patchLibraries(programs, folder, patches, operation.part(0, 0.5))
        let step = patches.isEmpty ? operation : operation.part(0.5, 1)
        var changed = 0
        var same = 0
        var signed = 0
        var failed = 0
        for (index, program) in programs.enumerated() {
            try step.report(index, programs.count, text: t("Checking {0}", program.path))
            let isDone = try attempt(program.path, operation) {
                switch try Ps5Executables.identify(program.file) {
                case .signed:
                    operation.log(t("{0} is signed and was left out.", program.path))
                    signed += 1
                case .decrypted:
                    if try setVersion(program, sdk, keepOriginals, operation) { changed += 1 } else { same += 1 }
                default: break
                }
            }
            if !isDone { failed += 1 }
        }
        try operation.report(1, 1)

        let state: OutcomeState = failed > 0 || changed + same == 0 ? .warning : .good
        if failed == 0 && changed + same == 0 && signed > 0 {
            return Outcome(message: t("All programs are signed. Decrypt them on the console first."), state: state, files: [folder])
        }
        let text = Texts.sentences(
            t(changed, "{0} program was changed for {1}.", "{0} programs were changed for {1}.", changed, sdk.label),
            libraries > 0 ? t(libraries, "{0} library was saved in {1}.", "{0} libraries were saved in {1}.", libraries, fakeLibraries) : nil,
            failed > 0 ? t(failed, "{0} program could not be changed. See the log.", "{0} programs could not be changed. See the log.", failed) : nil
        )
        return Outcome(message: text, state: state, files: [folder])
    }

    /// Changes the version of a decrypted program. False when it stays as it is.
    private static func setVersion(_ program: Program, _ sdk: Ps5Sdk, _ keepOriginals: Bool, _ operation: Operation) throws -> Bool {
        let path = program.path
        if keepOriginals, try program.backup() == nil {
            try use(program.file.open()) { source in _ = try program.folder.write(program.name + backup) { try source.copyTo($0, Operation()) } }
        }
        let result = try Ps5SdkPatch.apply(program.file, sdk)
        switch result.change {
        case .changed:
            let versions = "PS5 SDK 0x\(Ps5Sdk.hex(result.oldPs5)) to 0x\(Ps5Sdk.hex(sdk.ps5)), PS4 SDK 0x\(Ps5Sdk.hex(result.oldPs4)) to 0x\(Ps5Sdk.hex(sdk.ps4))"
            operation.log("\(path): \(versions)")
        case .same: operation.log(t("{0} already has this SDK version.", path))
        case .noVersion: operation.log(t("{0} does not store an SDK version.", path))
        }
        return result.change == .changed
    }

    /// Patches every library that has a patch, signs it and saves it in the folder "fakelib". Returns the number of saved libraries.
    private static func patchLibraries(_ programs: [Program], _ folder: StorageFolder, _ patches: [String: BpsPatch], _ operation: Operation) throws -> Int {
        let byName = Dictionary(patches.map { ($0.key.lowercased(), $0.value) }) { first, _ in first }
        let libraries = programs.compactMap { program in byName[program.library].map { (program: program, patch: $0) } }
        if libraries.isEmpty { operation.log(t("The folder has none of the libraries that need a patch: {0}", Texts.listOf(patches.keys.sorted()))) }
        var count = 0
        for (index, (library, patch)) in libraries.enumerated() {
            let name = library.name
            try operation.report(index, libraries.count, text: t("Patching {0}", name))
            _ = try attempt(name, operation) {
                // After an earlier run the unchanged library is in the backup.
                guard let original = try findOriginal([library.file, library.backup()], patch, operation) else {
                    operation.log(t("{0} is not the version the patch is made for (CRC-32 {1}). It was left out.", name, BpsPatch.crcText(patch.sourceCrc)))
                    return
                }
                let plain = MemorySource(try patch.apply(original.readAll(maxSize: maxLibrary)))
                do {
                    _ = try folder.folder(fakeLibraries).write(name) { try FakeSigner.sign(plain, $0, Operation()) }
                } catch let error as UserException {
                    throw UserException(Texts.sentences(t("{0} could not be signed.", name), error.message), cause: error)
                }
                operation.log(t("{0}/{1} was patched and signed.", fakeLibraries, name))
                count += 1
            }
        }
        return count
    }

    /// The file that a patch was made for.
    private static func findOriginal(_ files: [StorageFile?], _ patch: BpsPatch, _ operation: Operation) throws -> StorageFile? {
        try files.compactMap { $0 }.first { file in try file.size <= maxLibrary && use(file.open()) { try patch.fits($0, operation: operation) } }
    }

    /// Runs a step for one file. Its error goes to the log, and the result is false then.
    private static func attempt(_ name: String, _ operation: Operation, _ step: () throws -> Void) throws -> Bool {
        do {
            try step()
            return true
        } catch let error where !(error is CancellationException) {
            operation.log(Texts.titled(name, describe(error)))
            return false
        }
    }
}
