import XCTest
@testable import Core

/// Game folders and other data for the tests of the PS3 tools. The lists with expected results come from the desktop program, which made its input in the same way.
enum Ps3Samples {
    // MARK: - Files with expected results

    /// A file of the test resources. Files that end with ".gz" are expanded.
    static func resource(_ name: String) throws -> [UInt8] {
        let data = try Expected.bytes("discs/" + name)
        return name.hasSuffix(".gz") ? try Zlib.gunzip(data) : data
    }

    /// The lines of a text file. Git may have changed how they end.
    static func lines(_ name: String) throws -> [String] { try resource(name).text().replacingOccurrences(of: "\r\n", with: "\n").trimEnd("\n").components(separatedBy: "\n") }

    /// Lines "key=value" with the results of the desktop program.
    static func expected(_ name: String) throws -> [String: String] {
        Dictionary(try lines(name).map { line in (line.substringBefore("="), expand(line.substringAfter("="))) }, uniquingKeysWith: { first, _ in first })
    }

    private static func expand(_ text: String) -> String {
        var result = String.UnicodeScalarView()
        var signs = text.unicodeScalars.makeIterator()
        while let sign = signs.next() {
            if sign != "\\" {
                result.append(sign)
                continue
            }
            let mark = signs.next()!
            result.append(mark == "n" ? "\n" : mark == "r" ? "\r" : mark)
        }
        return String(result)
    }

    // MARK: - Short forms

    /// The noise that the desktop program uses for its samples.
    static func noise(_ seed: Int, _ count: Int) -> [UInt8] {
        var state = UInt64(bitPattern: Int64(seed)) &* 0x9E37_79B9_7F4A_7C15 &+ 1
        return (0..<count).map { _ in
            state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
            return UInt8(state >> 56)
        }
    }

    static func sha(_ data: [UInt8]) -> String { sha1(data).toHex() }

    /// Name, size and SHA-1 of files.
    static func describe(_ files: [StorageFile]) throws -> String { try files.map { "\($0.name) \($0.size) \(sha(try $0.readAll()))" }.joined(separator: "\n") }

    /// The result of an action, or the message of its error.
    static func attempt(_ action: () throws -> String) rethrows -> String {
        do {
            return try action()
        } catch let error as UserException {
            return "! " + error.message
        } catch is EOFException {
            return "! end"
        }
    }

    /// The desktop program writes these words.
    static func word(_ value: Bool?) -> String { value.map { $0 ? "True" : "False" } ?? "null" }

    // MARK: - Games

    private struct Entry {
        let path: String
        let time: Int
        /// Empty for a folder.
        let source: String
    }

    private static func game(_ name: String) throws -> [Entry] {
        try lines("ps3/games.txt.gz").map { $0.components(separatedBy: "|") }.filter { $0[0] == name }.map { Entry(path: $0[1], time: Int($0[2])! * 1000, source: $0[3]) }
    }

    /// Creates the files of a game with their dates.
    static func writeGame(_ name: String, _ root: DiskFolder) throws {
        let entries = try game(name)
        for entry in entries { if entry.source.isEmpty { try root.testFolder(entry.path) } else { try root.testFile(entry.path, make(entry.source)) } }
        // The dates of folders change with their content, so they are set at the end.
        for entry in entries { DiskFile(entry.path == "." ? root.path : root.path + "/" + entry.path).setModified(entry.time) }
    }

    /// The same files, but only in memory. Files with "size" consist of zeros.
    static func fakeGame(_ name: String) throws -> FakeGameFolder {
        let entries = try game(name)
        let root = FakeGameFolder(name, modified: entries.first { $0.path == "." }!.time)
        for entry in entries.filter({ $0.path != "." }).sortedBy({ $0.path.components(separatedBy: "/").count }) {
            var parts = entry.path.components(separatedBy: "/")
            let last = parts.removeLast()
            let parent = parts.reduce(root) { $0.child($1) }
            if entry.source.isEmpty {
                parent.add(FakeGameFolder(last, modified: entry.time))
            } else if entry.source.hasPrefix("size ") {
                parent.add(FakeGameFile(last, size: Int(entry.source.dropFirst(5))!, modified: entry.time))
            } else {
                parent.add(FakeGameFile(last, try make(entry.source), modified: entry.time))
            }
        }
        return root
    }

    private static func make(_ source: String) throws -> [UInt8] {
        let parts = source.components(separatedBy: " ")
        if parts[0] == "file" { return try resource("ps3/" + parts[1]) }
        return (parts.at(3).map { parseHex($0)! } ?? []) + noise(Int(parts[1])!, Int(parts[2])!)
    }

    /// Size and checksum of an image without the random bytes and the date of its creation.
    static func masked(_ image: [UInt8]) -> String {
        let copy = withoutDates(image)
        return "\(copy.count) \(sha(copy))"
    }

    static func withoutDates(_ image: [UInt8]) -> [UInt8] {
        var copy = image
        copy.put(0x840, bytes(0x1C0))
        for sector in 16...17 { copy.put(sector * 2048 + 813, bytes(16)) }
        return copy
    }
}

/// Lines that several threads write.
final class TestLog: @unchecked Sendable {
    private let all = Atomic<[String]>([])

    var lines: [String] { all.value }

    func add(_ line: String) { all.run { $0.append(line) } }

    func clear() { all.value = [] }
}

extension DiskFolder {
    /// Writes a file at a path below the folder.
    @discardableResult
    func testFile(_ path: String, _ data: [UInt8]) throws -> DiskFile {
        if path.contains("/") { try testFolder(path.substringBeforeLast("/")) }
        let file = DiskFile(self.path + "/" + path)
        try Data(data).write(to: URL(fileURLWithPath: file.path))
        return file
    }

    @discardableResult
    func testFolder(_ path: String) throws -> DiskFolder {
        let folder = DiskFolder(self.path + "/" + path)
        try FileManager.default.createDirectory(atPath: folder.path, withIntermediateDirectories: true)
        return folder
    }

    /// The names in the folder, sorted.
    var testNames: [String] { (try? FileManager.default.contentsOfDirectory(atPath: path).sorted()) ?? [] }

    /// Everything below the folder with the path from there, sorted by it: files with their size and folders.
    func testTree() throws -> [(path: String, file: DiskFile?)] { try walk().map { ($0.path, $0.entry as? DiskFile) }.sortedBy(\.0) }
}

/// Zeros that need no memory.
struct Zeros {
    static func source(_ size: Int) -> RandomSource { ZeroSource(size) }

    private final class ZeroSource: RandomSource {
        let size: Int

        init(_ size: Int) { self.size = size }

        func read(_ position: Int, _ buffer: UnsafeMutableRawPointer, _ count: Int) -> Int {
            if position >= size { return -1 }
            let length = min(count, size - position)
            memset(buffer, 0, length)
            return length
        }
    }
}

/// A file without a drive. Large ones consist of zeros.
final class FakeGameFile: StorageFile {
    let name: String
    let modified: Int
    let size: Int
    private let data: [UInt8]?
    fileprivate weak var folder: FakeGameFolder?

    init(_ name: String, _ data: [UInt8], modified: Int = 0) {
        self.name = name
        self.data = data
        self.modified = modified
        size = data.count
    }

    init(_ name: String, size: Int, modified: Int = 0) {
        self.name = name
        self.size = size
        self.modified = modified
        data = nil
    }

    var location: String { name }

    var identity: String { name }

    func open() -> RandomSource { data.map { MemorySource($0) } ?? Zeros.source(size) }

    func edit() throws -> RandomTarget { throw IOException("The file cannot be changed.") }

    func replace(_ data: [UInt8]) throws { throw IOException("The file cannot be changed.") }

    func rename(_ name: String) throws -> StorageEntry { throw IOException("The file cannot be changed.") }

    func delete() { folder?.remove(name) }
}

/// A folder without a drive. New files are only counted, their bytes are lost.
final class FakeGameFolder: StorageFolder {
    let name: String
    let modified: Int
    private var entries: [StorageEntry] = []
    private var places: [String: Int] = [:]

    init(_ name: String, modified: Int = 0) {
        self.name = name
        self.modified = modified
    }

    var location: String { name }

    var identity: String { name }

    var free: Int? { nil }

    func add(_ entry: StorageEntry) {
        (entry as? FakeGameFile)?.folder = self
        if let place = places[entry.name] { entries[place] = entry } else {
            places[entry.name] = entries.count
            entries.append(entry)
        }
    }

    func remove(_ name: String) {
        entries.removeAll { $0.name == name }
        places = Dictionary(uniqueKeysWithValues: entries.enumerated().map { ($1.name, $0) })
    }

    func child(_ name: String) -> FakeGameFolder {
        if let known = places[name].map({ entries[$0] }) as? FakeGameFolder { return known }
        let folder = FakeGameFolder(name)
        add(folder)
        return folder
    }

    func list() -> [StorageEntry] { entries }

    func find(_ name: String) -> StorageEntry? { places[name].map { entries[$0] } }

    func folder(_ name: String) -> StorageFolder { child(name) }

    func create(_ name: String) -> PendingFile { Pending(self, name) }

    func rename(_ name: String) throws -> StorageEntry { throw IOException("The folder cannot be changed.") }

    func delete() throws { throw IOException("The folder cannot be changed.") }

    private final class Pending: PendingFile {
        private let folder: FakeGameFolder
        private let name: String
        private let counter = Counter()

        init(_ folder: FakeGameFolder, _ name: String) {
            self.folder = folder
            self.name = name
        }

        var target: RandomTarget { counter }

        func commit() -> StorageFile {
            let file = FakeGameFile(name, size: counter.size)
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
