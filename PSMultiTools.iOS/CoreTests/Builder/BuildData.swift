import XCTest
@testable import Core

/// Lists of samples and what the C# library made of them.
enum BuildData {
    static func lines(_ name: String) throws -> [String] {
        try Expected.text("builder/" + name).components(separatedBy: "\n").filter { !$0.isEmpty && !$0.hasPrefix("#") }
    }

    /// The lines below each "[name]".
    static func groups(_ name: String) throws -> [(name: String, lines: [String])] {
        var groups: [(name: String, lines: [String])] = []
        for line in try lines(name) {
            if line.hasPrefix("[") { groups.append((String(line.dropFirst().dropLast()), [])) } else { groups[groups.count - 1].lines.append(line) }
        }
        return groups
    }

    /// Real packages have random bytes in their encrypted keys. The C# program that made the expected values uses this function, too.
    static func encrypt(_ modulus: [UInt8], _ data: [UInt8]) -> [UInt8] {
        var result: [UInt8] = []
        var i: UInt8 = 0
        while result.count < modulus.count {
            result += sha256([i], modulus, data)
            i += 1
        }
        return result.part(0, modulus.count)
    }

    /// The files of a sample in a folder.
    static func folderOf(_ sample: Samples.Case) throws -> MemoryFolder {
        let root = MemoryFolder("SOURCE")
        for file in sample.files {
            var parts = file.path.components(separatedBy: "/")
            let name = parts.removeLast()
            let folder = parts.reduce(root) { $0.sub($1) }
            if file.kind == "folder" { _ = folder.sub(name) } else { folder.put(name, file.data) }
        }
        return root
    }

    static func sample(_ name: String) throws -> Samples.Case { try XCTUnwrap(Samples.read(lines("packages.txt")).first { $0.name == name }) }

    /// Every difference between two lists, for the message of a test.
    static func compare(_ name: String, _ expected: [String]?, _ actual: [String]) -> [String] {
        if expected == actual { return [] }
        let wanted = expected ?? []
        let differences = wanted.filter { !actual.contains($0) }.map { "- " + $0 } + actual.filter { !wanted.contains($0) }.map { "+ " + $0 }
        return ["[" + name + "]"] + (differences.isEmpty ? ["The lines have another order."] : differences)
    }

    static func hash(_ data: [UInt8]) -> String { sha256(data).toHex().lowercased() }

    /// The files of the app that packages need. The tests can also run in a copy of this folder, which has them next to the other test files.
    static func useAppFiles() {
        let repository = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .appendingPathComponent("../../../PSMultiTools.Android/core/src/main/resources/com/psmultitools/core/builder").standardized.path
        let folder = FileManager.default.fileExists(atPath: repository) ? repository : Expected.folder + "/../agents/builder/files"
        BuilderFiles.load.value = { name in try DiskFile(folder + "/" + name).readAll() }
    }

    /// A file in memory.
    final class MemoryFile: StorageFile {
        let name: String
        var data: [UInt8]
        private weak var folder: MemoryFolder?

        init(_ name: String, _ data: [UInt8], _ folder: MemoryFolder? = nil) {
            self.name = name
            self.data = data
            self.folder = folder
        }

        var size: Int { data.count }
        var modified: Int { 0 }
        var location: String { name }
        var identity: String { name }

        func open() -> RandomSource { MemorySource(data) }

        func edit() throws -> RandomTarget { throw IOException("The files of the source are never changed.") }

        func replace(_ data: [UInt8]) throws { throw IOException("The files of the source are never changed.") }

        func rename(_ name: String) throws -> StorageEntry { throw IOException("The files of the source are never changed.") }

        func delete() { folder?.entries[name] = nil }
    }

    /// The content of a new file in memory.
    final class MemoryTarget: RandomTarget {
        private(set) var data: [UInt8] = []

        var size: Int { data.count }

        func read(_ position: Int, _ buffer: UnsafeMutableRawPointer, _ count: Int) -> Int { MemorySource(data).read(position, buffer, count) }

        func write(_ position: Int, _ buffer: UnsafeRawPointer, _ count: Int) {
            if position + count > data.count { truncate(position + count) }
            data.withUnsafeMutableBytes { ($0.baseAddress! + position).copyMemory(from: buffer, byteCount: count) }
        }

        func truncate(_ size: Int) { if size < data.count { data.removeLast(data.count - size) } else { data += bytes(size - data.count) } }
    }

    /// A folder in memory.
    final class MemoryFolder: StorageFolder {
        let name: String
        var entries: [String: StorageEntry] = [:]
        var free: Int?

        init(_ name: String = "folder") { self.name = name }

        var modified: Int { 0 }
        var location: String { name }
        var identity: String { name }

        func list() -> [StorageEntry] { Array(entries.values) }

        func folder(_ name: String) -> StorageFolder { sub(name) }

        func sub(_ name: String) -> MemoryFolder {
            if let folder = entries[name] as? MemoryFolder { return folder }
            let folder = MemoryFolder(name)
            entries[name] = folder
            return folder
        }

        @discardableResult
        func put(_ name: String, _ data: [UInt8]) -> MemoryFile {
            let file = MemoryFile(name, data, self)
            entries[name] = file
            return file
        }

        /// The file at a path.
        func file(_ path: String) throws -> MemoryFile {
            var parts = path.components(separatedBy: "/")
            let name = parts.removeLast()
            let folder = try parts.reduce(self) { try XCTUnwrap($0.entries[$1] as? MemoryFolder, path) }
            return try XCTUnwrap(folder.entries[name] as? MemoryFile, path)
        }

        func create(_ name: String) -> PendingFile { MemoryPendingFile(name, self) }

        func rename(_ name: String) throws -> StorageEntry { throw IOException("The folder cannot get another name.") }

        func delete() { entries = [:] }
    }

    /// A file in work. The folder shows it with another name until then.
    private final class MemoryPendingFile: PendingFile {
        private let name: String
        private let folder: MemoryFolder
        private let content = MemoryTarget()
        private var isDone = false

        init(_ name: String, _ folder: MemoryFolder) {
            self.name = name
            self.folder = folder
            folder.put(name + ".part", [])
        }

        var target: RandomTarget { content }

        func commit() -> StorageFile {
            close()
            return folder.put(name, content.data)
        }

        func close() {
            if !isDone { folder.entries[name + ".part"] = nil }
            isDone = true
        }
    }
}
