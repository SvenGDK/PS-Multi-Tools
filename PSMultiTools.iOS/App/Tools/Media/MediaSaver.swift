import Foundation

/// Names that are free below a folder. This reads each folder once, because that can take long on network drives.
final class FreePlaces {
    private let writer: FolderWriter
    private var names: [String: FreeNames] = [:]

    init(_ root: StorageFolder) { writer = FolderWriter(root) }

    /// The folder for a relative path, and a name in it that no file has.
    func of(_ path: String) throws -> (folder: StorageFolder, name: String) {
        let parent = path.substringBeforeLast("/", "")
        let folder = try writer.folder(parent)
        let free = names[parent] ?? FreeNames(folder)
        names[parent] = free
        return (folder, try free.next(FileNames.clean(path.substringAfterLast("/"))))
    }
}

/// Writes files of a ``MediaBrowser`` into folders of the user. Existing files stay as they are.
enum MediaSaver {
    /// Enough for the largest texture that the app decodes. Smaller versions of it follow behind.
    private static let maxTexture = (128 << 20) + 256

    /// Saves a file.
    /// - Parameters:
    ///   - path: Place below the folder.
    ///   - toPng: Textures become PNG pictures.
    ///   - toWave: AT9 sounds become WAV sounds.
    static func save(_ item: MediaItem, _ path: String, _ places: FreePlaces, toPng: Bool, toWave: Bool, _ operation: Operation) throws -> StorageFile {
        let stem = String(path.dropLast(item.ending.count))
        if item.isTexture && toPng {
            let place = try places.of(stem + ".png")
            let picture = try use(item.open()) { try DdsImage.decode($0.readUpTo(0, maxTexture)) }
            try operation.throwIfCancelled()
            return try place.folder.write(place.name, picture.toPng())
        }
        if item.isAtrac9 && toWave {
            let place = try places.of(stem + ".wav")
            return try SoundConverter.toWave(item.file ?? ItemFile(item), place.folder, operation, name: place.name)
        }
        let place = try places.of(path)
        return try use(item.open()) { source in try place.folder.write(place.name) { try source.copyTo($0, operation) } }
    }

    /// Copies for other apps, in formats that they know. The app deletes them at its next start.
    static func copyForShare(_ items: [MediaItem], _ operation: Operation) throws -> [StorageFile] {
        let places = FreePlaces(try TemporaryFiles.folder.folder("shared").folder(String(uptime, radix: 36)))
        return try items.enumerated().map { index, item in
            if let file = item.file, !item.isTexture, !item.isAtrac9, addressOf(file) != nil { return file }
            let part = operation.part(Double(index) / Double(items.count), Double(index + 1) / Double(items.count))
            return try save(item, item.name, places, toPng: true, toWave: true, part)
        }
    }
}

/// A part of another file for functions that expect a file.
private final class ItemFile: StorageFile {
    private let item: MediaItem

    init(_ item: MediaItem) { self.item = item }

    var name: String { item.name }
    var size: Int { item.size }
    var modified: Int { 0 }
    var location: String { item.path }
    var identity: String { item.key }
    var isLocked: Bool { true }

    func open() throws -> RandomSource { try item.open() }

    func edit() throws -> RandomTarget { throw readOnly() }

    func replace(_ data: [UInt8]) throws { throw readOnly() }

    func rename(_ name: String) throws -> StorageEntry { throw readOnly() }

    func delete() throws { throw readOnly() }

    private func readOnly() -> Error { IOException("\(item.path) is a part of another file.") }
}
