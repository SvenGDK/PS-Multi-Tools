import Foundation

/// Copies the system libraries of a PS5. ftpsrv decrypts them while it sends them. The files are loaded one after the other, because many
/// requests at the same time can crash the console, and files that are complete are left out, so an interrupted run can be continued.
enum SystemLibraries {
    private static let elf = 0x7F45_4C46
    private static let folders = [("/system/common/lib", "common/lib"), ("/system/priv/lib", "priv/lib")]

    private struct Library {
        let entry: FtpEntry
        let folder: StorageFolder
        let name: String
    }

    static func download(_ ftp: ConsoleFtp, _ target: StorageFolder, _ operation: Operation) throws -> DumpResult {
        let writer = FolderWriter(target)
        var libraries: [Library] = []
        /// The files that are there already, for each folder with their names in small letters.
        var existing: [String: [String: StorageFile]] = [:]
        for (remote, local) in folders {
            try operation.begin(t("Reading {0}", remote))
            let entries = try ftp.list(remote, operation).filter { !$0.isFolder && [".sbin", ".sprx", ".self"].contains(FileNames.ending($0.name)) }
            if entries.isEmpty { continue }
            let folder = try writer.folder(local)
            existing[folder.identity] = Dictionary(try folder.list().compactMap { $0 as? StorageFile }.map { ($0.name.lowercased(), $0) }) { $1 }
            libraries += entries.map { Library(entry: $0, folder: folder, name: FileNames.clean($0.name)) }
        }
        if libraries.isEmpty { throw UserException(t("No libraries were found. The FTP server has no access to /system.")) }

        let total = Double(max(1, libraries.reduce(0) { $0 + $1.entry.size }))
        var before = 0
        var result = DumpResult()
        var encrypted = 0
        for library in libraries {
            try operation.throwIfCancelled()
            let entry = library.entry
            let part = operation.part(Double(before) / total, Double(before + entry.size) / total)
            before += entry.size
            if isComplete(existing[library.folder.identity]?[library.name.lowercased()], entry.size) {
                result.skipped += 1
                operation.log(t("{0}: already complete", entry.name))
                continue
            }
            do {
                let saved = try ftp.downloadFile(entry.path, library.folder, library.name, part)
                result.files += 1
                result.bytes += saved.size
                let isEncrypted = ConsoleFtp.isSelf(try head(saved))
                if isEncrypted { encrypted += 1 }
                operation.log("\(entry.name): \(ByteSize.format(saved.size))" + (isEncrypted ? " (\(t("still encrypted")))" : ""))
            } catch let error as UserException {
                if try !ftp.isAlive(operation) { throw UserException(t("{0} Start again when the console is ready. Complete files are kept.", error.message), cause: error) }
                result.failures.append(FtpFailure(path: entry.path, reason: error.message))
                operation.log(Texts.titled(entry.name, error.message))
            }
        }
        try operation.report(1, 1)
        if encrypted == 0 { return result }
        return result.withNote(t(
            encrypted, "{0} file is still encrypted. Use the FTP payload ftpsrv, which decrypts it.",
            "{0} files are still encrypted. Use the FTP payload ftpsrv, which decrypts them.", encrypted))
    }

    /// A file only gets its name when it is complete. A decrypted file can have another size than the list says, so its start counts as well.
    private static func isComplete(_ file: StorageFile?, _ size: Int) -> Bool {
        guard let file, file.size > 0 else { return false }
        return file.size == size || (try? head(file)).map { $0.count == 4 && $0.u32be(0) == elf } == true
    }

    private static func head(_ file: StorageFile) throws -> [UInt8] { try use(file.open()) { try $0.readUpTo(0, 4) } }
}
