import Foundation

/// Keeps the permission for a file or folder that the user has chosen, as long as this object exists.
final class SecurityScope: @unchecked Sendable {
    let url: URL
    private let isOpen: Bool

    init(_ url: URL) {
        self.url = url
        isOpen = url.startAccessingSecurityScopedResource()
    }

    deinit { if isOpen { url.stopAccessingSecurityScopedResource() } }
}

/// The address of a chosen folder or file that stays valid after a restart of the app.
enum Bookmarks {
    static func save(_ url: URL) throws -> String {
        let scope = SecurityScope(url)
        return try withExtendedLifetime(scope) { try url.bookmarkData().base64EncodedString() }
    }

    /// Fails with a message when the folder is gone, for example with its USB drive.
    static func folder(_ text: String) throws -> DiskFolder {
        let url = try resolve(text)
        return DiskFolder(url.path, access: SecurityScope(url))
    }

    private static func resolve(_ text: String) throws -> URL {
        var isOld = false
        guard let data = Data(base64Encoded: text), let url = try? URL(resolvingBookmarkData: data, bookmarkDataIsStale: &isOld) else {
            throw UserException(t("The folder is not available. Connect its drive or choose it again."))
        }
        return url
    }
}

/// Opens a saved folder for a page. A network drive whose server is off answers after a long time, and a page must not stand still meanwhile.
@MainActor
enum RememberedFolder {
    /// Drives that are there answer within a few milliseconds.
    private static let patience = DispatchTimeInterval.milliseconds(500)
    /// Another way to open the folder, for tests with a slow drive.
    static var find: @Sendable (String) throws -> DiskFolder = { try Bookmarks.folder($0) }

    /// - Parameter late: Gets the answer when the drive needs longer.
    /// - Returns: Nil when the answer comes later.
    static func open(_ address: String, late: @escaping @MainActor (Result<DiskFolder, Error>) -> Void) -> Result<DiskFolder, Error>? {
        let answer = Atomic<Result<DiskFolder, Error>?>(nil), find = find
        let work = DispatchWorkItem(qos: .userInteractive) { answer.value = Result { try find(address) } }
        DispatchQueue.global(qos: .userInteractive).async(execute: work)
        if work.wait(timeout: .now() + patience) == .success { return answer.value }
        AppLog.info("Folders", "The drive of a saved folder is slow")
        work.notify(queue: .main) { MainActor.assumeIsolated { if let found = answer.value { late(found) } } }
        return nil
    }
}

/// Makes entries of what the pickers and other apps hand over.
enum PickedFiles {
    /// - Parameter isOwn: The file is in a folder of the app, so the app may do everything with it.
    static func entry(_ url: URL) throws -> StorageEntry {
        let scope = SecurityScope(url)
        let url = url.standardizedFileURL
        let values = try url.resourceValues(forKeys: [.isDirectoryKey])
        if values.isDirectory == true { return DiskFolder(url.path, access: scope) }
        if AppFolders.isOwn(url) { return DiskFile(url.path) }
        return PickedFile(url, scope)
    }

    static func file(_ url: URL) throws -> StorageFile {
        guard let file = try entry(url) as? StorageFile else { throw UserException(t("Choose a file.")) }
        return file
    }
}

/// A single file that the user has chosen in the Files app. iOS lets the app read and change it, but the app has no access to its folder.
final class PickedFile: StorageFile {
    let url: URL
    private let scope: SecurityScope

    init(_ url: URL, _ scope: SecurityScope) {
        self.url = url
        self.scope = scope
    }

    private var disk: DiskFile { DiskFile(url.path, access: scope) }

    var name: String { url.lastPathComponent }

    var size: Int { disk.size }

    var modified: Int { disk.modified }

    var location: String { disk.location }

    var identity: String { url.path }

    var isLocked: Bool { disk.isLocked }

    func open() throws -> RandomSource {
        try load()
        return try disk.open()
    }

    func edit() throws -> RandomTarget {
        try load()
        return try disk.edit()
    }

    /// Files on the internet, for example in iCloud Drive, come to the device first. This can take a while.
    private func load() throws {
        var failure: NSError?
        NSFileCoordinator().coordinate(readingItemAt: url, options: .withoutChanges, error: &failure) { _ in }
        if let failure { throw IOException(failure.localizedDescription, cause: failure) }
    }

    func replace(_ data: [UInt8]) throws {
        var failure: NSError?
        var result: Result<Void, Error> = .success(())
        NSFileCoordinator().coordinate(writingItemAt: url, options: .forReplacing, error: &failure) { url in
            result = Result { try Data(data).write(to: url) }
        }
        if let failure { throw IOException(failure.localizedDescription, cause: failure) }
        try result.get()
    }

    func setModified(_ time: Int) { disk.setModified(time) }

    func rename(_ name: String) throws -> StorageEntry {
        let target = url.deletingLastPathComponent().appendingPathComponent(name)
        do {
            try FileManager.default.moveItem(at: url, to: target)
        } catch {
            throw UserException(t("iOS does not allow the app to rename a single file. Open its folder instead."), cause: error)
        }
        return PickedFile(target, scope)
    }

    func delete() throws {
        do {
            try FileManager.default.removeItem(at: url)
        } catch {
            throw UserException(t("iOS does not allow the app to delete a single file. Open its folder instead."), cause: error)
        }
    }
}

/// The folders of the app.
enum AppFolders {
    /// Visible in the Files app.
    static let documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].standardizedFileURL
    /// Settings, lists and logs.
    static let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].standardizedFileURL
    static let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].standardizedFileURL

    static func isOwn(_ url: URL) -> Bool {
        let path = clean(url.path)
        return [documents, support, caches, FileManager.default.temporaryDirectory].contains { path.hasPrefix(clean($0.path) + "/") || path == clean($0.path) }
    }

    /// iOS has two names for the same place.
    static func clean(_ path: String) -> String { path.hasPrefix("/private/var/") ? String(path.dropFirst("/private".count)) : path }

    /// The path in the words of the Files app: without the long beginning that all paths of iOS have.
    static func shown(_ path: String) -> String {
        let path = clean(path)
        let own = clean(documents.path)
        if path == own || path.hasPrefix(own + "/") { return "PS Multi Tools" + path.dropFirst(own.count) }
        let places = [
            ("/Library/Mobile Documents/com~apple~CloudDocs", "iCloud Drive"),
            ("/com.apple.filesystems.userfsd", ""),
            ("/com.apple.filesystems.smbclientd", ""),
            ("/File Provider Storage", ""),
        ]
        for (place, name) in places {
            guard let range = path.range(of: place) else { continue }
            let rest = path[range.upperBound...].drop { $0 == "/" }
            // The folder of a network share begins with a random number.
            let shown = place.contains("smbclientd") ? rest.split(separator: "/", maxSplits: 1).last.map(String.init) ?? "" : String(rest)
            return name.isEmpty ? shown : shown.isEmpty ? name : name + "/" + shown
        }
        return path.components(separatedBy: "/").suffix(3).joined(separator: "/")
    }
}

/// Files that the app needs for a short time. They are deleted at the next start.
enum TemporaryFiles {
    private static let work = AppFolders.caches.appendingPathComponent("work")
    private static let session = String(Int(Date().timeIntervalSince1970), radix: 36)

    static var folder: DiskFolder {
        let folder = work.appendingPathComponent(session)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return DiskFolder(folder.path)
    }

    /// Deletes what earlier starts have left.
    static func clear() {
        for name in (try? FileManager.default.contentsOfDirectory(atPath: work.path)) ?? [] where name != session { try? FileManager.default.removeItem(at: work.appendingPathComponent(name)) }
    }

    /// Size of covers and temporary files.
    static var size: Int {
        var sum = 0
        for case let file as URL in FileManager.default.enumerator(at: AppFolders.caches, includingPropertiesForKeys: [.fileSizeKey]) ?? .init() { sum += (try? file.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0 }
        return sum
    }

    static func deleteAll() {
        for name in (try? FileManager.default.contentsOfDirectory(atPath: AppFolders.caches.path)) ?? [] { try? FileManager.default.removeItem(at: AppFolders.caches.appendingPathComponent(name)) }
    }
}
