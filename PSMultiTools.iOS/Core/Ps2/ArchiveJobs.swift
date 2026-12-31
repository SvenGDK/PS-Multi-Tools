import Foundation

/// A file in the list of an archive.
struct ArchiveRow {
    /// Path in the archive.
    let path: String
    /// Letters that name the kind of the file, "" when the archive has none.
    let kind: String
    let size: Int
    /// Checksum as text.
    let checksum: String
}

/// The jobs of the page for PAK archives, with suggested names and the results in words.
enum PakJobs {
    fileprivate static let extracted = "_extracted"

    static func read(_ archive: StorageFile) throws -> [ArchiveRow] {
        try use(PakArchive.open(archive)) { $0.entries.map { ArchiveRow(path: $0.path, kind: $0.ident, size: $0.size, checksum: $0.crc32Text) } }
    }

    /// Suggested name of the folder for the files of an archive.
    static func folderName(_ archive: String) -> String { FileNames.stem(archive) + extracted }

    /// Suggested name for the manifest of an archive.
    static func manifestName(_ archive: String) -> String { FileNames.stem(archive) + ".txt" }

    /// Suggested name for the archive of a manifest.
    static func archiveName(_ manifest: String) -> String { FileNames.stem(manifest) + ".pak" }

    /// Files in the folder that ``extract`` would replace, nil when there are none.
    /// - Parameter selection: Positions of the files to extract. Nil means all.
    static func existing(_ archive: StorageFile, _ folder: StorageFolder, _ selection: Set<Int>?, _ operation: Operation) throws -> ExistingFiles? {
        try existing(use(PakArchive.open(archive)) { try $0.targets() }, folder, selection, operation)
    }

    static func extract(_ archive: StorageFile, _ folder: StorageFolder, _ selection: Set<Int>?, _ operation: Operation) throws -> JobOutcome {
        try use(PakArchive.open(archive)) { pak in
            let errors = try pak.extract(folder, operation, selection: selection)
            let count = selection?.count ?? pak.entries.count
            // Names with ".." move the folder that the manifest refers to.
            let base = try pak.baseFolder()
            if !base.isEmpty { operation.log(t("The names in the manifest start in {0}", folder.location + "/" + base)) }
            let problem = errors == 0 ? nil : t(
                errors, "{0} of them has a wrong checksum. The archive is damaged. The log shows which one.",
                "{0} of them have a wrong checksum. The archive is damaged. The log shows which ones.", errors
            )
            let message = Texts.sentences(t(count, "{0} file was extracted.", "{0} files were extracted.", count), problem)
            return JobOutcome(message: message, files: [folder], isWarning: errors > 0)
        }
    }

    /// Saves the list that is needed to create the archive again.
    static func saveManifest(_ archive: StorageFile, _ folder: StorageFolder, _ name: String) throws -> JobOutcome {
        let text = try use(PakArchive.open(archive)) { $0.createManifest() }
        let file = try folder.write(name, PakArchive.encodeManifest(text))
        return JobOutcome(message: t("{0} was saved.", file.name), files: [file])
    }

    /// Creates an archive from a manifest.
    /// - Parameter source: Folder with the files. The paths in the manifest start here.
    static func create(_ manifest: StorageFile, _ source: StorageFolder, _ folder: StorageFolder, _ name: String, _ operation: Operation) throws -> JobOutcome {
        let sources = try PakArchive.readManifest(manifest)
        let archive = try PakArchive.create(sources, source, folder, name, operation)
        return JobOutcome(message: t(sources.count, "{0} with {1} file was created.", "{0} with {1} files was created.", archive.name, sources.count), files: [archive])
    }

    static func existing(_ targets: [String], _ folder: StorageFolder, _ selection: Set<Int>?, _ operation: Operation) throws -> ExistingFiles? {
        try operation.begin(t("Reading the file list"))
        let chosen = targets.enumerated().filter { selection?.contains($0.offset) ?? true }.map(\.element)
        let found = try FolderIndex(root: folder, operation: operation).existing(chosen)
        if found.isEmpty { return nil }
        let question: String
        if found.count == 1 {
            question = t("{0} is already in the output folder.", found[0].substringAfterLast("/"))
        } else {
            question = t(found.count, "{0} of these files is already in {1}.", "{0} of these files are already in {1}.", found.count, folder.location)
        }
        return ExistingFiles(paths: found, question: question)
    }
}

/// The jobs of the page for STAR packages, with suggested names and the results in words.
enum StarJobs {
    static func read(_ archive: StorageFile) throws -> [ArchiveRow] {
        try StarArchive.read(archive).map { ArchiveRow(path: $0.path, kind: "", size: $0.size, checksum: $0.sha1) }
    }

    /// Suggested name of the folder for the files of a package.
    static func folderName(_ archive: String) -> String { PakJobs.folderName(archive) }

    /// Suggested name for the package of a folder: "Update_extracted" becomes "Update.star".
    static func archiveName(_ folder: String) -> String {
        let stem = folder.hasSuffixIgnoreCase(PakJobs.extracted) ? String(folder.dropLast(PakJobs.extracted.count)) : folder
        return (stem.isEmpty ? folder : stem) + ".star"
    }

    /// Files in the folder that ``extract`` would replace, nil when there are none.
    static func existing(_ archive: StorageFile, _ folder: StorageFolder, _ selection: Set<Int>?, _ operation: Operation) throws -> ExistingFiles? {
        try PakJobs.existing(StarArchive.targets(StarArchive.read(archive)), folder, selection, operation)
    }

    static func extract(_ archive: StorageFile, _ folder: StorageFolder, _ selection: Set<Int>?, _ operation: Operation) throws -> JobOutcome {
        let count = try StarArchive.extract(archive, folder, operation, selection: selection)
        return JobOutcome(message: t(count, "{0} file was extracted and checked.", "{0} files were extracted and checked.", count), files: [folder])
    }

    /// Writes a folder into a package. metadata.xml and install.txt belong directly in this folder.
    static func create(_ source: StorageFolder, _ folder: StorageFolder, _ name: String, _ operation: Operation) throws -> JobOutcome {
        let (archive, count) = try StarArchive.create(source, folder, name, operation)
        return JobOutcome(message: t(count, "{0} with {1} file was created.", "{0} with {1} files was created.", archive.name, count), files: [archive])
    }
}
