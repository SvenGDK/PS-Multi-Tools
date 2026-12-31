import Foundation

/// Small files that the user chooses once and that the app needs again after a restart. iOS only lends a chosen file to the app, and a drive or network folder can
/// be gone the next time, so the app keeps a copy. The copy follows changes of the original, see ``renew(_:)``.
/// The functions work with files, so they belong on a worker thread.
struct KeptFiles: Sendable {
    /// Where the original is and what it was like when the app copied it.
    private struct Origin: Codable {
        /// The path below the folder that the app has in the Files app. An update of the app moves this folder, so the beginning of the path is left out.
        var inside: String?
        /// The permission of iOS for a file in any other place, see ``Bookmarks``.
        var bookmark: String?
        var size = 0
        var modified = 0
    }

    private static let origin = "origin.json"
    private let name: String

    /// - Parameter name: Folder for the copies in the storage of the app.
    init(_ name: String) { self.name = name }

    private var root: DiskFolder { DiskFolder(AppFolders.support.appendingPathComponent(name).path) }

    /// Copies a file and returns the address for ``find(_:)``. The same file always gets the same address.
    func keep(_ file: StorageFile) throws -> (address: String, file: StorageFile) {
        let id = sha256(AppFolders.clean(file.identity).utf8Bytes).toHex(0, 8).lowercased()
        let folder = try root.folder(id)
        let name = FileNames.clean(file.name)
        let copy = try store(file, folder, name)
        if let origin = originOf(file) { try note(origin, folder) } else { quietly { try folder.find(Self.origin)?.delete() } }
        return ("\(id)/\(name)", copy)
    }

    /// The folder and the name of a copy. Nil for a damaged address, which must never lead to other files.
    private func placeOf(_ address: String) -> (folder: StorageFolder, name: String)? {
        let parts = address.components(separatedBy: "/")
        guard parts.count == 2, parts.allSatisfy({ !$0.isEmpty && $0 != "." && $0 != ".." }), let folder = try? root.find(parts[0]) as? StorageFolder else { return nil }
        return (folder, parts[1])
    }

    /// The copy, or nil when it is gone.
    func find(_ address: String) -> StorageFile? { placeOf(address).flatMap { try? $0.folder.find($0.name) } as? StorageFile }

    /// Copies the original again when it has changed, for example because it is a new build of a payload. Nothing happens when it is gone or its drive is not connected.
    func renew(_ address: String) {
        quietly {
            guard let (folder, name) = placeOf(address), let data = try folder.fileAt(Self.origin)?.readAll() else { return }
            var origin = try JSONDecoder().decode(Origin.self, from: Data(data))
            guard let file = open(origin), file.size > 0, file.size != origin.size || file.modified != origin.modified else { return }
            origin.size = file.size
            origin.modified = file.modified
            _ = try store(file, folder, name)
            try note(origin, folder)
        }
    }

    /// Deletes a copy. The original stays.
    func forget(_ address: String) { quietly { try placeOf(address)?.folder.delete() } }

    private func store(_ file: StorageFile, _ folder: StorageFolder, _ name: String) throws -> StorageFile {
        try folder.requireSpace(file.size)
        return try folder.write(name) { output in try use(file.open()) { try $0.copyTo(output, Operation()) } }
    }

    private func note(_ origin: Origin, _ folder: StorageFolder) throws { try folder.write(Self.origin, [UInt8](JSONEncoder().encode(origin))) }

    /// Nil for a file that is gone soon. What other apps hand over is only there for a moment.
    private func originOf(_ file: StorageFile) -> Origin? {
        let url: URL
        switch file {
        case let file as PickedFile: url = file.url
        case let file as DiskFile: url = URL(fileURLWithPath: file.path)
        default: return nil
        }
        var origin = Origin(size: file.size, modified: file.modified)
        if AppFolders.isOwn(url) {
            let path = AppFolders.clean(url.path), documents = AppFolders.clean(AppFolders.documents.path) + "/"
            if !path.hasPrefix(documents) || path.hasPrefix(documents + "Inbox/") { return nil }
            origin.inside = path.removePrefix(documents)
        } else {
            guard let bookmark = try? Bookmarks.save(url) else { return nil }
            origin.bookmark = bookmark
        }
        return origin
    }

    private func open(_ origin: Origin) -> StorageFile? {
        if let inside = origin.inside { return (try? DiskFolder(AppFolders.documents.path).at(inside)) as? StorageFile }
        var isOld = false
        // A drive that is not connected must not keep the user waiting.
        guard let data = origin.bookmark.flatMap({ Data(base64Encoded: $0) }),
              let url = try? URL(resolvingBookmarkData: data, options: [.withoutUI, .withoutMounting], relativeTo: nil, bookmarkDataIsStale: &isOld) else { return nil }
        return (try? PickedFiles.entry(url)) as? StorageFile
    }
}
