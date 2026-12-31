import Foundation

/// The content of a folder with a quick way to find an entry by its name.
struct NamedEntries {
    let entries: [StorageEntry]
    private var exact: [String: Int] = [:]
    private var small: [String: Int] = [:]

    init(_ entries: [StorageEntry] = []) {
        self.entries = entries
        for (i, entry) in entries.enumerated() {
            if exact[entry.name] == nil { exact[entry.name] = i }
            let name = entry.name.lowercased()
            if small[name] == nil { small[name] = i }
        }
    }

    /// The exact name counts first, then the same name in other upper and lower case letters.
    func find(_ name: String) -> StorageEntry? { (exact[name] ?? small[name.lowercased()]).map { entries[$0] } }
}

/// Finds many entries below a folder by their paths. Every folder is only listed once, because that is slow on USB drives.
final class FolderIndex {
    private let root: StorageFolder
    private let operation: Operation?
    private var folders: [[String]: NamedEntries] = [:]

    init(root: StorageFolder, operation: Operation? = nil) {
        self.root = root
        self.operation = operation
    }

    /// The entry at a path, in upper or lower case letters. Nil when it does not exist.
    func find(_ path: [String]) throws -> StorageEntry? {
        guard let name = path.last else { return root }
        return try content(Array(path.dropLast())).find(name)
    }

    /// Content of a folder, empty when it does not exist.
    func list(_ path: [String]) throws -> [StorageEntry] { try content(path).entries }

    /// Those of the paths, written with "/", at which there is a file already.
    func existing(_ paths: [String]) throws -> [String] { try paths.filter { try find($0.components(separatedBy: "/")) is StorageFile } }

    private func content(_ path: [String]) throws -> NamedEntries {
        if let known = folders[path] { return known }
        try operation?.throwIfCancelled()
        let content = NamedEntries(try (find(path) as? StorageFolder)?.list() ?? [])
        folders[path] = content
        return content
    }
}
