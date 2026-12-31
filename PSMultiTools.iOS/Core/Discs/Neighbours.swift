import Foundation

/// The files next to a chosen one. A file from the system picker does not know its folder, so everything that belongs to it, for example the BIN files
/// of a CUE sheet or the parts of a split image, is looked for in a folder, in a list of files that were chosen together, or in both.
/// The folder is only listed once. That is slow on USB drives, so use the same object for all files of a folder.
final class Neighbours: @unchecked Sendable {
    /// The files in a folder, read when somebody asks for them.
    private final class Listing {
        private let folder: StorageFolder?
        private let lock = Lock()
        private var known: NamedEntries?

        init(_ folder: StorageFolder?) { self.folder = folder }

        func files() throws -> NamedEntries {
            try lock.run {
                if let known { return known }
                let files = try NamedEntries(folder?.list().filter { $0 is StorageFile } ?? [])
                known = files
                return files
            }
        }
    }

    /// For files that stand alone.
    static let none = Neighbours()

    let folder: StorageFolder?
    private let chosen: NamedEntries
    private let listing: Listing
    /// The content of folders below the folder, by their path.
    private let below = Atomic<[String: Listing]>([:])

    convenience init(folder: StorageFolder? = nil, files: [StorageFile] = []) { self.init(folder, files, Listing(folder)) }

    private init(_ folder: StorageFolder?, _ chosen: [StorageFile], _ listing: Listing) {
        self.folder = folder
        self.chosen = NamedEntries(chosen)
        self.listing = listing
    }

    /// True when nothing is known about the place of the file, so other files cannot be found.
    var isUnknown: Bool { folder == nil && chosen.entries.isEmpty }

    /// All files next to the chosen one, sorted by name.
    func files() throws -> [StorageFile] {
        try (chosen.entries + listing.files().entries).compactMap { $0 as? StorageFile }.distinctBy { $0.name.lowercased() }.sortedBy { $0.name.lowercased() }
    }

    /// A file by its name. The exact name counts first, then the same name in other upper and lower case letters.
    func find(_ name: String) throws -> StorageFile? { name.isEmpty ? nil : try (chosen.find(name) ?? listing.files().find(name)) as? StorageFile }

    /// A file at a path that starts in the folder, for example "cd/track 01.bin". Nil for paths that lead out of the folder.
    func findAt(_ path: String) throws -> StorageFile? {
        let parts = path.split { $0 == "/" || $0 == "\\" }.map(String.init).filter { $0 != "." }
        guard let name = parts.last, !parts.contains(where: { $0 == ".." || $0.contains(":") || $0.contains("\0") }) else { return nil }
        if parts.count == 1 { return try find(name) }
        let parent = parts.dropLast().joined(separator: "/")
        let content = try below.run {
            if let known = $0[parent] { return known }
            let found = Listing(try folder?.at(parent) as? StorageFolder)
            $0[parent] = found
            return found
        }
        return try content.files().find(name) as? StorageFile
    }

    /// The same files and one more.
    func with(_ file: StorageFile) -> Neighbours { Neighbours(folder, [file] + chosen.entries.compactMap { $0 as? StorageFile }, listing) }
}

/// True for two objects that stand for the same file. The system gives a chosen file and the same file in a chosen folder different addresses,
/// so name, size and time count, too.
func isSameFile(_ a: StorageFile, _ b: StorageFile) -> Bool {
    a.identity == b.identity || (a.name.equalsIgnoreCase(b.name) && a.size == b.size && a.modified == b.modified && a.modified > 0)
}

extension StorageFolder {
    /// True when writing a file with this name into the folder would replace one of the given files.
    func wouldReplace(_ name: String, _ files: [StorageFile]) throws -> Bool {
        if !files.contains(where: { $0.name.equalsIgnoreCase(name) }) { return false }
        guard let existing = try find(name) as? StorageFile else { return false }
        return files.contains { isSameFile($0, existing) }
    }
}

/// The message for a file from the system picker that needs other files.
func unseenText(_ name: String) -> String { t("The app cannot see the files next to {0}. Choose its folder, or choose all files that belong together.", name) }
