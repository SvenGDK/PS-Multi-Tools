import Foundation

/// Patches decrypted libraries with BPS files, creates such files and has the libc patch for firmware 6.xx. The result has the name of the library, so the library
/// itself is replaced when the output folder is its own.
enum LibraryPatcher {
    /// The original keeps this at the end of its name.
    static let backup = "_unpatched.bak"

    /// What a patch is made for, for example "a file with 1,000 bytes and CRC-32 12345678".
    static func describe(_ patch: StorageFile) throws -> String {
        let patch = try BpsPatch.open(patch)
        return t("a file with {0} bytes and CRC-32 {1}", Texts.number(patch.sourceSize), BpsPatch.crcText(patch.sourceCrc))
    }

    /// Fails when the library is signed.
    static func check(_ library: StorageFile) throws {
        if try Ps5Executables.identify(library) == .signed { throw UserException(t("{0} is signed. Only decrypted libraries can be patched.", library.name)) }
        try checkSize(library)
    }

    private static func checkSize(_ file: StorageFile) throws {
        if file.size > BpsPatch.maxSize { throw UserException(t("{0} is larger than 1 GB.", file.name)) }
    }

    /// - Parameter keepOriginal: Copies the library to the output folder, too.
    static func applyPatch(_ library: StorageFile, _ patch: StorageFile, _ folder: StorageFolder, _ keepOriginal: Bool, _ operation: Operation) throws -> Outcome {
        try check(library)
        let file = try BpsPatch.open(patch)
        operation.log(t("Patch for CRC-32 {0}, result {1}", BpsPatch.crcText(file.sourceCrc), BpsPatch.crcText(file.targetCrc)))
        let saved = try save(library, folder, keepOriginal, operation) { try file.apply($0, $1, operation) }
        return Outcome(message: t("{0} was patched.", library.name), files: [saved])
    }

    /// Changes libc.prx of a game for firmware 6.xx.
    static func applyLibcPatch(_ library: StorageFile, _ folder: StorageFolder, _ keepOriginal: Bool, _ operation: Operation) throws -> Outcome {
        try check(library)
        let saved = try save(library, folder, keepOriginal, operation) { source, target in
            let count = try LibcPatch.apply(source, target, operation)
            if count == 0 {
                if try LibcPatch.isApplied(source, operation: operation) { throw UserException(t("This library is already patched.")) }
                throw UserException(t("This library does not contain the function that the patch changes. Choose the libc.prx of the game."))
            }
            operation.log(t(count, "{0} place changed.", "{0} places changed.", count))
        }
        return Outcome(message: t("libc was patched."), files: [saved])
    }

    /// The file name for a new patch. Without a name from the user it gets the one of the library.
    static func patchName(_ name: String, _ library: String) -> String {
        (FileNames.clean(name.trim(), fallback: "").removeSuffix(".bps").nilIfEmpty ?? FileNames.stem(library)) + ".bps"
    }

    /// Creates a patch that turns the original library into the changed one.
    static func createPatch(_ original: StorageFile, _ changed: StorageFile, _ folder: StorageFolder, _ name: String, _ operation: Operation) throws -> Outcome {
        try check(original)
        try checkSize(changed)
        let saved = try use(original.open()) { source in
            try use(changed.open()) { target in try folder.write(name) { try BpsPatch.create(source, target, $0, operation) } }
        }
        return Outcome(message: t("The patch was saved ({0}).", ByteSize.format(saved.size)), files: [saved])
    }

    /// Writes the result of a patch under the name of the library.
    private static func save(
        _ library: StorageFile, _ folder: StorageFolder, _ keepOriginal: Bool, _ operation: Operation, _ patch: (RandomSource, RandomTarget) throws -> Void
    ) throws -> StorageFile {
        let output = try folder.create(library.name)
        defer { output.close() }
        try use(library.open()) { source in
            try patch(source, output.target)
            if !keepOriginal { return }
            let name = library.name + backup
            if try folder.find(name) != nil { operation.log(t("{0} already exists and is kept.", name)) } else { try folder.write(name) { try source.copyTo($0, operation) } }
        }
        return try output.commit()
    }
}
