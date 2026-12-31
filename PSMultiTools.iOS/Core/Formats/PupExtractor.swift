import Foundation

/// Splits a decrypted PUP update of the PS4 or PS5 into its parts, or a downloaded PS4 update into its two files.
enum PupExtractor {
    /// Usual name of the folder for the parts: the name of the file without its endings.
    static func folderName(_ file: String) -> String {
        for ending in [".pup.dec", ".dec", ".pup"] where file.hasSuffixIgnoreCase(ending) { return String(file.dropLast(ending.count)) }
        return FileNames.stem(file)
    }

    /// What the file is, for example "Decrypted PS4 update with 12 parts". Fails for other files.
    static func describe(_ file: StorageFile) throws -> String {
        try use(PupFile.open(file)) { pup in
            let console = pup.isPs5 ? "PS5" : "PS4"
            let count = pup.parts.count
            return pup.isContainer ? t(count, "Downloaded {0} update with {1} encrypted file", "Downloaded {0} update with {1} encrypted files", console, count)
                : t(count, "Decrypted {0} update with {1} part", "Decrypted {0} update with {1} parts", console, count)
        }
    }

    /// Writes the parts into a folder. Files with the same name are replaced.
    /// - Parameter withTables: Also writes the block tables, which only matter for research.
    static func extract(_ file: StorageFile, _ folder: StorageFolder, _ withTables: Bool, _ operation: Operation) throws -> Outcome {
        let result = try use(PupFile.open(file)) { try $0.extract(folder, withTables, operation) }
        let failed = result.failed
        let message = Texts.sentences(
            t(result.written, "{0} part was written.", "{0} parts were written.", result.written),
            failed.isEmpty ? nil : t(failed.count, "{0} part could not be read: {1}.", "{0} parts could not be read: {1}.", failed.count, Texts.listOf(failed))
        )
        return Outcome(message: message, state: failed.isEmpty ? .good : .warning, files: [folder])
    }
}
