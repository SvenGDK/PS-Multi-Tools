import Foundation

/// Fake-signs all decrypted programs in the folder of an app and can bring the originals back.
enum SignedPrograms {
    private static let backup = ".esbak"

    /// The programs in a folder.
    struct Content {
        /// Programs that can be signed.
        let decrypted: Int
        /// Programs with a signature.
        let signed: Int
        /// Originals from earlier runs.
        let backups: Int
        /// Decrypted programs that have an original from an earlier run.
        let older: Int
    }

    static func read(_ folder: StorageFolder, _ operation: Operation) throws -> Content {
        let kinds = try Ps5Executables.find(folder, operation: operation).map { (path: $0.0, kind: try Ps5Executables.identify($0.1)) }
        let backups = Set(try backups(folder, operation).map { $0.path })
        let decrypted = kinds.filter { $0.kind == .decrypted }
        return Content(
            decrypted: decrypted.count, signed: kinds.filter { $0.kind == .signed }.count, backups: backups.count,
            older: decrypted.filter { backups.contains($0.path + backup) }.count
        )
    }

    /// Signs every decrypted program. A program that cannot be signed stays as it is.
    /// - Parameters:
    ///   - keepsOriginals: Keeps the unsigned program with .esbak at the end of its name.
    ///   - replacesBackups: Replaces originals of earlier runs, too.
    static func sign(_ folder: StorageFolder, _ keepsOriginals: Bool, _ replacesBackups: Bool, _ operation: Operation) throws -> Outcome {
        let programs = try Ps5Executables.find(folder, operation: operation).filter { try Ps5Executables.identify($0.1) == .decrypted }
        if programs.isEmpty { throw UserException(t("There are no decrypted programs in this folder. Signed ones do not have to be signed again.")) }
        let folders = KnownFolders(folder)
        var done = 0
        var failed = 0
        for (index, (path, file)) in programs.enumerated() {
            let step = operation.part(Double(index) / Double(programs.count), Double(index + 1) / Double(programs.count))
            try step.report(0, 1, text: t("Signing {0}", path))
            do {
                try sign(file, folders.of(path), keepsOriginals, replacesBackups, step)
                operation.log(t("Signed {0}", path))
                done += 1
            } catch let error where !(error is CancellationException) {
                operation.log(Texts.titled(path, describe(error)))
                failed += 1
            }
        }
        try operation.report(1, 1)
        let signed = t(done, "{0} program was signed.", "{0} programs were signed.", done)
        if failed == 0 { return Outcome(message: signed, files: [folder]) }
        let problem = t(failed, "{0} program could not be signed and is unchanged. See the log.", "{0} programs could not be signed and are unchanged. See the log.", failed)
        return Outcome(message: Texts.sentences(signed, problem), state: done > 0 ? .warning : .bad, files: [folder])
    }

    private static func sign(_ file: StorageFile, _ folder: StorageFolder, _ keepsOriginals: Bool, _ replacesBackups: Bool, _ operation: Operation) throws {
        let name = file.name
        let result = try folder.create(name)
        defer { result.close() }
        let output = TargetOutput(result.target)
        try use(file.open()) { try FakeSigner.sign($0, output, operation) }
        try output.flush()
        let old = try folder.find(name + backup)
        if !keepsOriginals || (old != nil && !replacesBackups) {
            _ = try result.commit()
            return
        }
        try old?.delete()
        let original = try file.rename(name + backup)
        do {
            _ = try result.commit()
        } catch {
            quietly { _ = try original.rename(name) }
            throw error
        }
    }

    /// Puts all originals back in the place of the signed programs.
    static func restore(_ folder: StorageFolder, _ operation: Operation) throws -> Outcome {
        let backups = try backups(folder, operation)
        if backups.isEmpty { throw UserException(t("There are no backups (.esbak) in this folder.")) }
        let folders = KnownFolders(folder)
        for (index, (path, file)) in backups.enumerated() {
            try operation.throwIfCancelled()
            let original = String(path.dropLast(backup.count))
            try operation.report(index, backups.count, text: original)
            let name = original.substringAfterLast("/")
            try folders.of(path).find(name)?.delete()
            _ = try file.rename(name)
            operation.log(t("Restored {0}", original))
        }
        return Outcome(message: t(backups.count, "{0} program was restored.", "{0} programs were restored.", backups.count), files: [folder])
    }

    private static func backups(_ folder: StorageFolder, _ operation: Operation) throws -> [(path: String, file: StorageFile)] {
        var found: [(path: String, file: StorageFile)] = []
        try folder.visit(operation) { path, entry in
            if let file = entry as? StorageFile, entry.name.count > backup.count, path.hasSuffixIgnoreCase(backup) { found.append((path, file)) }
            return true
        }
        return found
    }
}

/// Looks up the folder of each path only once.
final class KnownFolders {
    private let root: StorageFolder
    private var known: [String: StorageFolder] = [:]

    init(_ root: StorageFolder) { self.root = root }

    /// The folder of a file, whose path starts at the root.
    func of(_ path: String) throws -> StorageFolder {
        let parent = path.substringBeforeLast("/", "")
        if let folder = known[parent] { return folder }
        guard let folder = try root.at(parent) as? StorageFolder else { throw FileNotFoundException(parent) }
        known[parent] = folder
        return folder
    }
}
