import Foundation

/// Keeps the shortcuts in the folder of the app, with copies of their pictures and their music. A photo has no file that the app could open again, and the user can
/// delete the original.
@MainActor
final class ShortcutStore {
    private nonisolated static let writer = DispatchQueue(label: "shortcuts")
    private nonisolated static let folder = AppFolders.support.appendingPathComponent("shortcuts")
    private nonisolated static let copies = folder.appendingPathComponent("files")
    private nonisolated static let list = folder.appendingPathComponent("shortcuts.json")

    private var last = ShortcutList()

    /// Reads the list and deletes the copies that no shortcut needs any more.
    func read() -> ShortcutList {
        guard let data = try? Data(contentsOf: Self.list) else { return last }
        do {
            last = try JSONDecoder().decode(ShortcutList.self, from: data)
        } catch {
            AppLog.error("Shortcuts", "The list of shortcuts is damaged", error)
            return last
        }
        let needed = Set((last.projects + [last.form].compactMap { $0 }).flatMap(\.files).map(\.copy))
        Self.writer.async {
            let names = (try? FileManager.default.contentsOfDirectory(atPath: Self.copies.path)) ?? []
            for name in names where !needed.contains(name) { try? FileManager.default.removeItem(at: Self.copies.appendingPathComponent(name)) }
        }
        return last
    }

    func write(_ list: ShortcutList) {
        if list == last { return }
        last = list
        Self.writer.async {
            do {
                try FileManager.default.createDirectory(at: Self.folder, withIntermediateDirectories: true)
                try JSONEncoder().encode(list).write(to: Self.list, options: .atomic)
            } catch {
                AppLog.error("Shortcuts", "The shortcuts could not be saved", error)
            }
        }
    }

    /// Makes a copy with the content of a chosen file. Runs on a worker thread.
    nonisolated static func keep(_ name: String, _ data: [UInt8]) throws -> ShortcutFile {
        let copy = UUID().uuidString
        try DiskFolder(copies.path).write(copy, data)
        return ShortcutFile(copy: copy, name: name)
    }

    nonisolated static func find(_ file: ShortcutFile) -> StorageFile { ShortcutCopy(DiskFile(copies.appendingPathComponent(file.copy).path), file.name) }
}

/// Has the name of the original. Its real place says nothing to the user.
private final class ShortcutCopy: StorageFile {
    private let file: DiskFile
    let name: String

    init(_ file: DiskFile, _ name: String) {
        self.file = file
        self.name = name
    }

    var location: String { name }

    var identity: String { file.identity }

    var modified: Int { file.modified }

    var size: Int { file.size }

    var isLocked: Bool { true }

    func open() throws -> RandomSource { try file.open() }

    func edit() throws -> RandomTarget { throw AccessException(name) }

    func replace(_ data: [UInt8]) throws { throw AccessException(name) }

    func rename(_ name: String) throws -> StorageEntry { throw AccessException(name) }

    func delete() throws { throw AccessException(name) }
}
