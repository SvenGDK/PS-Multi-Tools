import Foundation

/// Copies files and complete folders between the device and a memory card.
enum CardTransfer {
    private static let maxDepth = 16
    private static let cluster = CardImage.clusterSize
    private static let entry = CardImage.pageSize

    /// Copies entries of the card into a folder. Folders are copied with everything inside.
    /// - Returns: Number of files.
    @discardableResult
    static func extract(_ card: MemoryCard, _ entries: [CardEntry], _ target: StorageFolder, _ operation: Operation) throws -> Int {
        try operation.begin(t("Reading the folders"))
        var folders: [String] = []
        var files: [(entry: CardEntry, path: String)] = []
        // Each entry needs a page of the card. More of them can only come from damaged folders that lead back to each other.
        let most = try card.info(operation: operation).size / entry

        func collect(_ list: [CardEntry], _ folder: String, _ depth: Int) throws {
            for entry in list {
                try operation.throwIfCancelled()
                if folders.count + files.count >= most { throw UserException(t("The memory card image is damaged.")) }
                let path = CardPath.join(folder, FileNames.clean(entry.name))
                if !entry.isFolder {
                    files.append((entry, path))
                } else if depth < maxDepth {
                    folders.append(path)
                    try collect(card.list(entry.path, operation: operation), path, depth + 1)
                }
            }
        }

        try collect(entries, "", 0)
        let writer = FolderWriter(target)
        for path in folders { try writer.folder(path) }
        // Names on a card can end with a space, but not on the device. So two files can get the same path.
        let paths = FileNames.distinct(files.map(\.path))
        for (i, (file, path)) in zip(files, paths).enumerated() {
            try operation.report(i, files.count, text: t("Extracting {0}", file.entry.name))
            try card.extract(file.entry, writer.folder(path.substringBeforeLast("/", "")), path.substringAfterLast("/"), operation)
        }
        try operation.report(1, 1)
        return files.count
    }

    /// Copies files and folders of the device into a folder of the card. Files with the same name are replaced.
    /// - Returns: Number of files.
    @discardableResult
    static func add(_ card: MemoryCard, _ sources: [StorageEntry], _ folder: String, _ operation: Operation) throws -> Int {
        var folders: [String] = []
        var groups: [(target: String, files: [StorageFile])] = []

        func collect(_ entries: [StorageEntry], _ target: String, _ depth: Int) throws {
            if depth > maxDepth { return }
            for entry in entries { try CardPath.checkName(entry.name) }
            for entry in entries.compactMap({ $0 as? StorageFolder }) {
                let inside = CardPath.join(target, entry.name)
                folders.append(inside)
                try collect(entry.list().sortedBy { $0.name.uppercased() }, inside, depth + 1)
            }
            let files = entries.compactMap { $0 as? StorageFile }
            if !files.isEmpty { groups.append((target, files)) }
        }

        try operation.throwIfCancelled()
        try collect(sources, CardPath.clean(folder), 0)
        // Names on a card are the same in upper and lower case.
        var known: [String: Set<String>] = [:]
        for path in folders {
            let (parent, name) = CardPath.split(path)
            let key = parent.uppercased()
            if known[key] == nil { known[key] = Set(try card.list(parent, operation: operation).filter(\.isFolder).map { $0.name.uppercased() }) }
            if !known[key]!.insert(name.uppercased()).inserted { continue }
            try card.createFolder(path, operation)
            known[path.uppercased()] = []
        }
        let total = groups.reduce(0) { $0 + $1.files.count }
        var done = 0
        for (target, files) in groups {
            try card.add(files, target, operation.part(Double(done) / Double(total), Double(done + files.count) / Double(total)))
            done += files.count
        }
        try operation.report(1, 1)
        return total
    }

    /// Space that files and folders need on a card: complete clusters, plus one entry each in the list of the folder.
    static func spaceFor(_ sources: [StorageEntry]) throws -> Int {
        try sources.reduce(0) { sum, source in
            if let folder = source as? StorageFolder { return try sum + cluster + entry + spaceFor(folder.list()) }
            if let file = source as? StorageFile { return sum + (file.size + cluster - 1) / cluster * cluster + entry }
            return sum
        }
    }
}
