import XCTest
@testable import Core

/// A file in memory. It is quicker than a real one.
class MemoryTestFile: StorageFile {
    let name: String
    var data: [UInt8]
    private weak var folder: MemoryTestFolder?

    init(_ name: String, _ data: [UInt8], _ folder: MemoryTestFolder? = nil) {
        self.name = name
        self.data = data
        self.folder = folder
    }

    var size: Int { data.count }
    var modified: Int { 0 }
    var location: String { name }
    var identity: String { name }

    func open() throws -> RandomSource { MemorySource(data) }

    func edit() throws -> RandomTarget { MemoryTestTarget({ self.data }, { self.data = $0 }) }

    func replace(_ data: [UInt8]) { self.data = data }

    func rename(_ name: String) -> StorageEntry { MemoryTestFile(name, data) }

    func delete() { folder?.remove(name) }
}

/// Changes a list of bytes that belongs to somebody else.
final class MemoryTestTarget: RandomTarget {
    static let endMessage = "The app ends."
    private let load: () -> [UInt8]
    private let save: ([UInt8]) -> Void
    /// Gets the number of bytes to write and returns how many of them the drive takes before the app "ends".
    private let accepted: (Int) -> Int

    init(_ load: @escaping () -> [UInt8], _ save: @escaping ([UInt8]) -> Void, _ accepted: @escaping (Int) -> Int = { $0 }) {
        self.load = load
        self.save = save
        self.accepted = accepted
    }

    var size: Int { load().count }

    func read(_ position: Int, _ buffer: UnsafeMutableRawPointer, _ count: Int) -> Int { MemorySource(load()).read(position, buffer, count) }

    func write(_ position: Int, _ buffer: UnsafeRawPointer, _ count: Int) throws {
        let part = accepted(count)
        if part > 0 {
            var data = load()
            // Without a second owner the list is changed in place.
            save([])
            if position + part > data.count { data += bytes(position + part - data.count) }
            data.put(position, [UInt8](UnsafeRawBufferPointer(start: buffer, count: part)))
            save(data)
        }
        if part < count { throw IOException(Self.endMessage) }
    }

    func truncate(_ size: Int) {
        let data = load()
        save(size < data.count ? data.part(0, size) : data + bytes(size - data.count))
    }
}

/// An image that can only take some more bytes. Then the app ends.
final class CardLimitedFile: MemoryTestFile {
    var left: Int
    private let place: String

    init(_ data: [UInt8], _ left: Int, _ place: String = "card") {
        self.left = left
        self.place = place
        super.init("card.ps2", data)
    }

    override var location: String { place }

    override func edit() -> RandomTarget {
        MemoryTestTarget({ self.data }, { self.data = $0 }) { count in
            let part = min(count, self.left)
            self.left -= part
            return part
        }
    }
}

/// A folder in memory that keeps the order of its entries.
final class MemoryTestFolder: StorageFolder {
    let name: String
    private(set) var entries: [StorageEntry] = []
    /// Bytes that new files can take before the app "ends".
    private var left: Int

    init(_ name: String = "folder", limit: Int = Int.max) {
        self.name = name
        left = limit
    }

    var modified: Int { 0 }
    var location: String { name }
    var identity: String { name }
    var free: Int? { nil }

    func list() -> [StorageEntry] { entries }

    func remove(_ name: String) { entries.removeAll { $0.name == name } }

    @discardableResult
    func put(_ name: String, _ data: [UInt8]) -> MemoryTestFile {
        let file = MemoryTestFile(name, data, self)
        if let index = entries.firstIndex(where: { $0.name == name }) { entries[index] = file } else { entries.append(file) }
        return file
    }

    func folder(_ name: String) -> StorageFolder {
        if let folder = entries.first(where: { $0.name == name }) as? StorageFolder { return folder }
        let folder = MemoryTestFolder(name, limit: left)
        entries.append(folder)
        return folder
    }

    func create(_ name: String) -> PendingFile { Pending(name, self) }

    func rename(_ name: String) throws -> StorageEntry { throw IOException() }

    func delete() { entries = [] }

    func file(_ path: String) throws -> MemoryTestFile { try XCTUnwrap(at(path) as? MemoryTestFile, path) }

    private final class Pending: PendingFile {
        private let name: String
        private let folder: MemoryTestFolder
        private var data: [UInt8] = []
        private var isDone = false
        private(set) lazy var target: RandomTarget = MemoryTestTarget({ self.data }, { self.data = $0 }) { count in
            let part = min(count, self.folder.left)
            self.folder.left -= part
            return part
        }

        init(_ name: String, _ folder: MemoryTestFolder) {
            self.name = name
            self.folder = folder
            folder.put(name + ".part", [])
        }

        func commit() -> StorageFile {
            close()
            return folder.put(name, data)
        }

        func close() {
            if !isDone { folder.remove(name + ".part") }
            isDone = true
        }
    }
}

extension StorageFile {
    /// Everything in the file, for comparing.
    var content: [UInt8] { (try? readAll()) ?? [] }
}
