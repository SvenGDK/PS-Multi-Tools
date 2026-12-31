// From LibProsperoPkg, a library for building and inspecting PS5 packages.
// Copyright (C) 2026 SvenGDK. License: GNU General Public License, version 3
import Foundation

/// A file for a package. The build reads the content when it needs it, so a large file is never in memory.
struct SourceFile {
    /// Its path in the package, with "/".
    let path: String
    let size: Int
    /// An executable module, which is never packed.
    let isModule: Bool
    /// Opens the content. The threads that pack the files call it.
    let open: () throws -> RandomSource

    init(path: String, size: Int, isModule: Bool = false, open: @escaping () throws -> RandomSource) {
        self.path = path
        self.size = size
        self.isModule = isModule
        self.open = open
    }

    init(path: String, data: [UInt8], isModule: Bool = false) { self.init(path: path, size: data.count, isModule: isModule) { MemorySource(data) } }

    init(path: String, file: StorageFile) { self.init(path: path, size: file.size, open: file.open) }

    func read() throws -> [UInt8] { try use(open()) { try $0.readAll() } }

    /// Reads the first bytes, fewer when the file is shorter.
    func readStart(_ count: Int) throws -> [UInt8] { size == 0 ? [] : try use(open()) { try $0.readUpTo(0, count) } }

    /// The same file as a module or as another file.
    func asModule(_ isModule: Bool) -> SourceFile { SourceFile(path: path, size: size, isModule: isModule, open: open) }
}

/// The files a package is made of. Files can get another content or be left out. The folder itself is never changed.
struct SourceTree {
    /// The folder with the files for the console.
    static let systemFolder = "sce_sys"

    /// All folders, also the ones without files.
    let folders: [String]
    let files: [SourceFile]

    /// The file with a path in upper or lower case, nil when there is none.
    func find(_ path: String) -> SourceFile? {
        let path = path.lowercased()
        return files.first { $0.path.lowercased() == path }
    }

    /// The same files without a folder.
    func without(_ folder: String) -> SourceTree {
        SourceTree(folders: folders.filter { !Self.isIn($0, folder) }, files: files.filter { !Self.isIn($0.path, folder) })
    }

    /// Changes files. The function gets every file and returns the one that takes its place, or nil to leave it out.
    func change(_ change: (SourceFile) throws -> SourceFile?) rethrows -> SourceTree { SourceTree(folders: folders, files: try files.compactMap(change)) }

    /// The same files with one more. A file with the same path is replaced.
    func with(_ file: SourceFile) -> SourceTree {
        let path = file.path.lowercased()
        return SourceTree(folders: folders, files: files.filter { $0.path.lowercased() != path } + [file])
    }

    /// The folder and the name of a path. The folder is empty for a file at the top.
    static func split(_ path: String) -> (folder: String, name: String) {
        guard let slash = path.lastIndex(of: "/") else { return ("", path) }
        return (String(path[..<slash]), String(path[path.index(after: slash)...]))
    }

    /// True for the folder itself and everything in it.
    static func isIn(_ path: String, _ folder: String) -> Bool {
        let path = path.lowercased()
        let folder = folder.lowercased()
        return path == folder || path.hasPrefix(folder + "/")
    }
}
