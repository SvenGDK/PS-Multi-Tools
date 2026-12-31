import XCTest
@testable import Core

/// Zeros that need no memory.
final class ZeroSource: RandomSource {
    let size: Int

    init(_ size: Int) { self.size = size }

    func read(_ position: Int, _ buffer: UnsafeMutableRawPointer, _ count: Int) -> Int {
        if position >= size { return -1 }
        let length = min(count, size - position)
        memset(buffer, 0, length)
        return length
    }
}

/// A file without a drive. Large ones consist of zeros.
final class FakeFile: StorageFile {
    let name: String
    let modified: Int
    let size: Int
    private let content: () -> RandomSource

    init(_ name: String, modified: Int = 0, _ content: @escaping () -> RandomSource) {
        self.name = name
        self.modified = modified
        self.content = content
        size = content().size
    }

    convenience init(_ name: String, _ data: [UInt8]) { self.init(name) { MemorySource(data) } }

    var location: String { name }

    var identity: String { "\(ObjectIdentifier(self))" }

    func open() -> RandomSource { content() }

    func edit() throws -> RandomTarget { throw IOException("This file cannot be changed.") }

    func replace(_ data: [UInt8]) throws { throw IOException("This file cannot be changed.") }

    func rename(_ name: String) throws -> StorageEntry { throw IOException("This file cannot be changed.") }

    func delete() throws { throw IOException("This file cannot be changed.") }
}

/// A folder without a drive. New files are only counted, their bytes are lost.
final class FakeFolder: StorageFolder {
    let name: String
    let modified: Int
    private(set) var entries: [StorageEntry] = []

    init(_ name: String, modified: Int = 0) {
        self.name = name
        self.modified = modified
    }

    var location: String { name }

    var identity: String { "\(ObjectIdentifier(self))" }

    var free: Int? { nil }

    func list() -> [StorageEntry] { entries }

    func find(_ name: String) -> StorageEntry? { entries.first { $0.name == name } }

    func folder(_ name: String) throws -> StorageFolder {
        if let known = find(name) as? FakeFolder { return known }
        let folder = FakeFolder(name)
        add(folder)
        return folder
    }

    /// Puts an entry into the folder. An older one with the same name goes away.
    func add(_ entry: StorageEntry) {
        entries.removeAll { $0.name == entry.name }
        entries.append(entry)
    }

    func create(_ name: String) -> PendingFile { Pending(self, name) }

    func rename(_ name: String) throws -> StorageEntry { throw IOException("This folder cannot be changed.") }

    func delete() throws { throw IOException("This folder cannot be changed.") }

    private final class Pending: PendingFile {
        private let folder: FakeFolder
        private let name: String
        private let counter = Counter()

        init(_ folder: FakeFolder, _ name: String) {
            self.folder = folder
            self.name = name
        }

        var target: RandomTarget { counter }

        func commit() -> StorageFile {
            let size = counter.size
            let file = FakeFile(name) { ZeroSource(size) }
            folder.add(file)
            return file
        }

        func close() {}
    }

    private final class Counter: RandomTarget {
        private(set) var size = 0

        func read(_ position: Int, _ buffer: UnsafeMutableRawPointer, _ count: Int) throws -> Int { throw IOException("The bytes are lost.") }

        func write(_ position: Int, _ buffer: UnsafeRawPointer, _ count: Int) throws {
            if position != size { throw IOException("The file is not written from the start to the end.") }
            size += count
        }

        func truncate(_ size: Int) { self.size = size }
    }
}
