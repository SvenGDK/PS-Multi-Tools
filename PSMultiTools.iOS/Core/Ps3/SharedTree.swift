import Foundation

/// A file or folder that the server shows.
struct SharedEntry {
    let name: String
    /// Nil for a folder.
    let file: StorageFile?
    /// The real folders behind a folder. Lists can join several.
    let folders: [StorageFolder]
    let size: Int
    let modified: Int

    var isFolder: Bool { file == nil }

    func named(_ name: String) -> SharedEntry { SharedEntry(name: name, file: file, folders: folders, size: size, modified: modified) }
}

/// A file that a console reads.
struct OpenFile {
    let source: RandomSource
    let modified: Int
}

/// The shared folders as the console sees them. Only names that a listing contains lead further, so a path can never leave the shared folders.
/// Listings are kept for a short time, because reading a folder is slow on a phone and webMAN MOD looks for several files next to each backup. For any number of threads.
final class SharedTree: @unchecked Sendable {
    private static let mostListings = 64
    private static let keepTime = 60_000
    private static let lookAgain = 3000

    private let lists: [(name: String, folders: [StorageFolder])]
    private let root: SharedEntry
    private let lock = Lock()
    private var listings = LastUsed<String, Listing>(most: mostListings)

    private final class Listing {
        let entries: [SharedEntry]
        private let names: [String: SharedEntry]
        private let created: Int
        private let duration: Int

        init(_ entries: [SharedEntry], _ created: Int, _ duration: Int) {
            self.entries = entries
            self.created = created
            self.duration = duration
            names = Dictionary(entries.map { ($0.name.lowercased(), $0) }, uniquingKeysWith: { first, _ in first })
        }

        private var age: Int { uptime - created }

        var isUsable: Bool { age < SharedTree.keepTime }

        /// A file that is not in the listing may be new. Looking again must not take more than a small part of the time.
        var isWorthReading: Bool { age > max(SharedTree.lookAgain, duration * 20) }

        func find(_ name: String) -> SharedEntry? {
            guard let first = names[name.lowercased()] else { return nil }
            return first.name == name ? first : entries.first { $0.name == name } ?? first
        }
    }

    init(share: NetServerShare) {
        lists = share.sortedLists
        root = SharedEntry(name: "", file: nil, folders: share.folder.map { [$0] } ?? [], size: 0, modified: share.folder?.modified ?? 0)
    }

    /// The names of a path, nil when it tries to leave the shared folders.
    func namesOf(_ path: String) -> [String]? {
        let names = path.replacingOccurrences(of: "\\", with: "/").components(separatedBy: "/").filter { !$0.isEmpty && $0 != "." }
        return names.contains("..") ? nil : names
    }

    /// The entry at a path, nil when there is none.
    func find(_ names: [String]) throws -> SharedEntry? {
        var entry = root
        var key = ""
        for name in names {
            guard entry.isFolder, let next = try childOf(key, entry, name) else { return nil }
            entry = next
            key += "/" + name.lowercased()
        }
        return entry
    }

    /// The current content of a folder, sorted by name. Nil when it does not exist.
    func list(_ names: [String]) throws -> [SharedEntry]? {
        guard let entry = try find(names), entry.isFolder else { return nil }
        return try read(names.map { "/" + $0.lowercased() }.joined(), entry).entries
    }

    /// Opens a file. The parts of a split file are joined, no matter whether its first part or the complete file is wanted. Every other part is a file of its own.
    /// A disc image tells the console how large it is. For other files nobody would notice a missing part, so they are not opened without it.
    /// Nil when the file does not exist.
    func open(_ names: [String]) throws -> OpenFile? {
        guard let last = names.last else { return nil }
        let folder = names.dropLast()
        var first = try find(names)
        // "game.iso.0" stands for "game.iso", but "data.0" has nothing to do with "data".
        for name in [last + ".0", last + ".66600"] where first == nil && SplitFiles.isPart(name) { first = try find(folder + [name]) }
        guard let first, let file = first.file else { return nil }
        let partNames = Self.partNames(first.name)
        var parts: [StorageFile] = []
        while parts.count < partNames.count, let part = try find(folder + [partNames[parts.count]])?.file { parts.append(part) }
        let isImage = SplitFiles.joinedName(first.name).hasSuffixIgnoreCase(".iso")
        if !isImage, try partNames.dropFirst(parts.count + 1).contains(where: { try find(folder + [$0])?.file != nil }) {
            throw SplitFiles.missingPart(partNames[parts.count])
        }
        return OpenFile(source: try (parts.isEmpty ? [file] : parts).openJoined(), modified: first.modified)
    }

    /// True for a folder in the root that comes from the lists of the user.
    func isList(_ name: String) -> Bool { lists.contains { $0.name.equalsIgnoreCase(name) } }

    /// Forgets all listings after a change.
    func forget() { lock.run { _ = listings.removeAll() } }

    private func childOf(_ key: String, _ folder: SharedEntry, _ name: String) throws -> SharedEntry? {
        guard let listing = lock.run({ listings.get(key) }), listing.isUsable else { return try read(key, folder).find(name) }
        return try listing.find(name) ?? (listing.isWorthReading ? read(key, folder).find(name) : nil)
    }

    private func read(_ key: String, _ folder: SharedEntry) throws -> Listing {
        let start = uptime
        var found = Joined(isExact: lists.isEmpty)
        var problem: Error?
        for source in folder.folders {
            do {
                for entry in try source.list() { found.add(Self.entryOf(entry)) }
            } catch {
                // One of several joined folders can be on a drive that is not connected any more.
                problem = error
            }
        }
        if key.isEmpty {
            for (name, folders) in lists { found.add(SharedEntry(name: name, file: nil, folders: folders, size: 0, modified: folders.map(\.modified).max() ?? 0)) }
        }
        if found.entries.isEmpty, let problem { throw problem }
        let listing = Listing(found.entries.sorted { compareCapitals($0.name, $1.name) < 0 }, start, uptime - start)
        lock.run { _ = listings.put(key, listing) }
        return listing
    }

    private static func entryOf(_ entry: StorageEntry) -> SharedEntry {
        let file = entry as? StorageFile
        return SharedEntry(name: entry.name, file: file, folders: (entry as? StorageFolder).map { [$0] } ?? [], size: file?.size ?? 0, modified: entry.modified)
    }

    /// The entries of several folders as one. Folders with the same name become one. Of files with the same name the console sees the first one.
    private struct Joined {
        /// Without lists all entries come from one folder, which knows best which names are different.
        let isExact: Bool
        private(set) var entries: [SharedEntry] = []
        private var places: [String: Int] = [:]

        init(isExact: Bool) { self.isExact = isExact }

        mutating func add(_ entry: SharedEntry) {
            let key = isExact ? entry.name : entry.name.lowercased()
            guard let place = places[key] else {
                places[key] = entries.count
                entries.append(entry)
                return
            }
            let known = entries[place]
            if !known.isFolder || !entry.isFolder { return }
            entries[place] = SharedEntry(name: known.name, file: nil, folders: known.folders + entry.folders, size: 0, modified: max(known.modified, entry.modified))
        }
    }

    /// The names of all possible parts of a split file in their order. Empty when the name does not belong to a first part.
    static func partNames(_ first: String) -> [String] {
        if !SplitFiles.isPart(first) { return [] }
        let whole = SplitFiles.joinedName(first)
        // "game.iso.0", "game.iso.1" ... for images and "file.66600", "file.66601" ... for files of a game.
        let isImage = first.count <= whole.count + 3
        let names = (0..<SplitFiles.maxParts).map { isImage ? "\(whole).\($0)" : "\(whole).666\(two($0))" }
        // Later parts have another name, and so has "game.iso.00".
        return names[0] == first ? names : []
    }
}

/// Finds the key of an encrypted disc image: a key file with the same name next to it or in the folder REDKEY, as ps3netsrv expects it.
enum SharedKeys {
    static func find(_ tree: SharedTree, _ image: [String]) throws -> [UInt8]? {
        guard let last = image.last else { return nil }
        let folder = Array(image.dropLast())
        let name = FileNames.stem(SplitFiles.joinedName(last))
        // "PS3ISO/Sport/Game.iso" has its key in "REDKEY/Sport" or in "REDKEY".
        for place in [folder, [DiscKeys.keyFolder] + folder.dropFirst(), [DiscKeys.keyFolder], folder + [DiscKeys.keyFolder]].distinct() {
            for ending in DiscKeys.endings {
                if let file = try tree.find(place + [name + ending])?.file, let key = try read(file) { return key }
            }
        }
        return nil
    }

    /// Nil for a file without a key.
    private static func read(_ file: StorageFile) throws -> [UInt8]? {
        do {
            return parseHex(try DiscKeys.readFile(file))
        } catch let error where error is UserException || error is IOException {
            return nil
        }
    }
}
