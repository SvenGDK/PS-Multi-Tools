import Foundation

/// A file on the release page of a project. The SHA-256 value is nil when the page does not tell it.
struct ReleaseFile: Hashable {
    let name: String
    let url: String
    let version: String
    var sha256: String?
}

/// Finds and loads files of release pages. The app uses GitHub, the tests have their own pages.
protocol ReleaseSource: AnyObject {
    /// The newest release that contains a matching file, nil when there is none.
    /// - Parameters:
    ///   - repo: "owner/name" on GitHub.
    ///   - asset: Name of the file. * stands for any text.
    func find(_ repo: String, _ asset: String, _ operation: Operation) throws -> ReleaseFile?

    /// Loads a file into a folder and checks it. An interrupted download is continued the next time.
    func load(_ file: ReleaseFile, _ folder: StorageFolder, _ name: String, _ operation: Operation) throws -> StorageFile
}

/// Loads payloads from the release page of their project and keeps the newest version, so it also works without internet later.
final class PayloadStore: @unchecked Sendable {
    /// End of the name of a folder whose files are not complete yet.
    private static let unfinished = ".new"
    private let root: StorageFolder
    private let source: ReleaseSource

    /// - Parameter root: Folder for the files. They can be loaded again, so it can be a cache.
    init(root: StorageFolder, source: ReleaseSource) {
        self.root = root
        self.source = source
    }

    /// The newest version of a file. Without internet, or when the project has moved, the version that was loaded last is used.
    /// - Parameter asset: Name of the file in the release. * stands for any text. From an archive the payload inside is taken.
    func get(_ repo: String, _ asset: String, _ operation: Operation) throws -> StorageFile {
        try operation.begin(t("Looking for the newest version of {0}", repo))
        let release = try newest(repo, asset, operation)
        // A release can have several payloads, so each of them has a folder of its own.
        let name = repo.replacingOccurrences(of: "/", with: " ") + " " + FileNames.stem(asset).replacingOccurrences(of: "*", with: "")
        let folder = try root.folder(FileNames.clean(name))
        guard let release else { return try earlier(folder, repo, asset, operation) }

        let version = FileNames.clean(release.version, fallback: "newest")
        if let known = try folder.find(version) as? StorageFolder, let file = try findPayload(known, asset, operation) { return file }
        operation.log(t("Downloading {0} {1} from {2}", release.name, release.version, repo))
        // An interrupted download stays in this folder and is continued the next time.
        let work = try folder.folder(version + Self.unfinished)
        let file = try source.load(release, work, FileNames.clean(release.name), operation)
        if try use(file.open(), { try $0.readUpTo(0, 4) }) == [0x50, 0x4B, 3, 4] {
            try extract(file, work, operation)
            try file.delete()
        }
        if try findPayload(work, asset, operation) == nil { throw UserException(t("{0} contains no payload.", release.name)) }
        try folder.find(version)?.delete()
        let complete = try work.rename(version)
        // Older versions are not needed any more. Some have more than 300 MB.
        for old in try folder.list() where old is StorageFolder && old.name != complete.name { quietly { try old.delete() } }
        guard let complete = complete as? StorageFolder, let payload = try findPayload(complete, asset, operation) else { throw FileNotFoundException(complete.name) }
        return payload
    }

    /// Nil when the project has no such file or cannot be reached.
    private func newest(_ repo: String, _ asset: String, _ operation: Operation) throws -> ReleaseFile? {
        do {
            return try source.find(repo, asset, operation)
        } catch where error is IOException || error is UserException {
            try operation.throwIfCancelled()
            operation.log(t("The newest version of {0} could not be looked up. {1}", repo, describe(error)))
            return nil
        }
    }

    private func earlier(_ folder: StorageFolder, _ repo: String, _ asset: String, _ operation: Operation) throws -> StorageFile {
        let versions = try folder.list().compactMap { $0 as? StorageFolder }.filter { !$0.name.hasSuffix(Self.unfinished) }.sortedBy { -$0.modified }
        for known in versions {
            guard let file = try findPayload(known, asset, operation) else { continue }
            operation.log(t("Version {0} from an earlier download is used.", known.name))
            return file
        }
        throw UserException(t("{0} could not be downloaded from {1} on GitHub. Check the internet connection.", asset, repo))
    }

    /// The file whose name fits best to the wanted one. Nil when the folder has none.
    private func findPayload(_ folder: StorageFolder, _ asset: String, _ operation: Operation) throws -> StorageFile? {
        let words = FileNames.stem(asset).split { " -_.*".contains($0) }.map(String.init)
        var found: [(path: String, file: StorageFile)] = []
        for (path, entry) in try folder.walk(operation) { if let file = entry as? StorageFile, isWanted(file.name) { found.append((path, file)) } }
        func fitting(_ file: StorageFile) -> Int { words.filter { file.name.containsIgnoreCase($0) }.count }
        // Files with the same value keep their order, so the most important rule comes last.
        return found.sortedBy { $0.path.lowercased() }.sortedBy(\.path.count).sortedBy { -fitting($0.file) }.first?.file
    }

    private func isWanted(_ name: String) -> Bool { PayloadFiles.isPayload(name) || FileNames.ending(name) == ".dat" }

    /// Takes the payloads and data files out of a ZIP archive.
    private func extract(_ file: StorageFile, _ target: StorageFolder, _ operation: Operation) throws {
        try operation.begin(t("Unpacking {0}", file.name))
        let writer = FolderWriter(target)
        do {
            try use(file.open()) { source in
                let archive = try ZipReader(source: source)
                let items = archive.items.filter { !$0.isFolder && isWanted($0.name) }
                let total = items.reduce(0) { $0 + $1.size }
                var done = 0
                var buffer = bytes(1 << 18)
                for item in items {
                    try writer.write(item.name) { output in
                        let content = try archive.open(item)
                        let checksum = Crc32()
                        while true {
                            let read = try content.read(&buffer)
                            if read < 0 { break }
                            checksum.update(buffer, count: read)
                            try output.write(buffer, 0, read)
                            done += read
                            try operation.report(done, total)
                        }
                        if checksum.value != item.crc { throw EOFException() }
                    }
                }
            }
        } catch where error is FormatException || error is EOFException {
            throw UserException(t("{0} is not a readable archive.", file.name), cause: error)
        }
    }
}
