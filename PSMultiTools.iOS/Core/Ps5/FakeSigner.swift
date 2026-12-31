import Foundation

/// Makes fake-signed programs (SELF) from decrypted ELF files, see ``SignedProgram``.
enum FakeSigner {
    /// Signs a decrypted program into a new file. An existing file is only replaced by a complete one.
    @discardableResult
    static func sign(_ program: StorageFile, _ folder: StorageFolder, _ name: String, _ operation: Operation) throws -> StorageFile {
        try use(program.open()) { source in try folder.write(name) { try sign(source, $0, operation) } }
    }

    /// Writes the signed form of a decrypted program.
    static func sign(_ program: RandomSource, _ output: ByteOutput, _ operation: Operation) throws {
        try SignedProgram.sign(program, nil, operation).open(program).copyTo(output, operation)
    }
}
