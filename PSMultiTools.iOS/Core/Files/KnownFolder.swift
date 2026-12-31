import Foundation

/// A folder with its entries as they were when it was listed. Looking for a name does not ask the drive again, because that takes long with USB and in networks.
final class KnownFolder {
    let folder: StorageFolder
    /// Its place below the folder that the user has chosen, "" for this folder itself.
    let path: String
    let near: NearbyFiles
    /// The drives of the consoles do not tell upper and lower case apart, others do. So a name in lower case can stand for several entries.
    private var entries: [String: [StorageEntry]]

    init(folder: StorageFolder, path: String, entries: [StorageEntry]) {
        self.folder = folder
        self.path = path
        near = NearbyFiles(folder: folder, files: entries.compactMap { $0 as? StorageFile })
        self.entries = Dictionary(grouping: entries) { $0.name.lowercased() }
    }

    /// The entry with a name in upper or lower case. The exact name counts first.
    func find(_ name: String) -> StorageEntry? {
        guard let found = entries[name.lowercased()] else { return nil }
        return found.first { $0.name == name } ?? found.first
    }

    func pathOf(_ name: String) -> String { path.isEmpty ? name : path + "/" + name }

    /// Gives an entry another name. An existing entry is never replaced.
    func rename(_ from: String, _ to: String) throws {
        guard let entry = find(from) else { throw UserException(t("{0} does not exist.", from)) }
        // The drive counts for a name that was known. A file that another program has written since then is refused by the entry itself.
        if !from.equalsIgnoreCase(to), find(to) != nil, try folder.find(to) != nil { throw UserException(t("{0} already exists.", to)) }
        let renamed = try entry.rename(to)
        entries[entry.name.lowercased()]?.removeAll { $0 === entry }
        entries[to.lowercased(), default: []].append(renamed)
    }
}
