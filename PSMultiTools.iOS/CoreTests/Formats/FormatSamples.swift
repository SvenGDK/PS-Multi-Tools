import XCTest
@testable import Core

/// Files and folders in memory, and the files that the desktop program has made for the tests of the formats.
enum FormatSamples {
    /// A file in memory.
    final class File: StorageFile {
        let name: String
        var data: [UInt8]

        init(_ name: String, _ data: [UInt8]) {
            self.name = name
            self.data = data
        }

        var size: Int { data.count }

        var modified: Int { 0 }

        var location: String { name }

        var identity: String { name }

        func open() throws -> RandomSource { MemorySource(data) }

        func edit() throws -> RandomTarget { throw IOException("Not needed") }

        func replace(_ data: [UInt8]) throws { self.data = data }

        func rename(_ name: String) throws -> StorageEntry { throw IOException("Not needed") }

        func delete() throws { throw IOException("Not needed") }
    }

    /// A folder in memory. It tells upper and lower case apart and shows unfinished files, too.
    class Folder: StorageFolder {
        let name: String
        var free: Int?
        private(set) var names: [String] = []
        private var entries: [String: StorageEntry] = [:]

        init(_ name: String = "folder") { self.name = name }

        var modified: Int { 0 }

        var location: String { name }

        var identity: String { name }

        func list() throws -> [StorageEntry] { names.map { entries[$0]! } }

        func put(_ entry: StorageEntry) {
            if entries.updateValue(entry, forKey: entry.name) == nil { names.append(entry.name) }
        }

        fileprivate func take(_ name: String) {
            entries[name] = nil
            names.removeAll { $0 == name }
        }

        func folder(_ name: String) throws -> StorageFolder {
            if let folder = entries[name] as? StorageFolder { return folder }
            let folder = Folder(name)
            put(folder)
            return folder
        }

        func create(_ name: String) throws -> PendingFile { Pending(name, self) }

        func rename(_ name: String) throws -> StorageEntry { throw IOException("Not needed") }

        func delete() throws { throw IOException("Not needed") }

        /// The content of the file at a path.
        func bytes(_ path: String) throws -> [UInt8] { try XCTUnwrap(try fileAt(path) as? File, "\(path) does not exist.").data }

        /// The number of files in the folder and everything below it.
        func count() throws -> Int { try walk().filter { $0.entry is StorageFile }.count }
    }

    private final class Pending: PendingFile {
        private let name: String
        private let folder: Folder
        private let content = Content()
        private var isDone = false

        init(_ name: String, _ folder: Folder) {
            self.name = name
            self.folder = folder
            folder.put(File(name + ".part", []))
        }

        var target: RandomTarget { content }

        func commit() throws -> StorageFile {
            close()
            let file = File(name, content.data)
            folder.put(file)
            return file
        }

        func close() {
            if !isDone { folder.take(name + ".part") }
            isDone = true
        }
    }

    private final class Content: RandomTarget {
        private(set) var data: [UInt8] = []

        var size: Int { data.count }

        func read(_ position: Int, _ buffer: UnsafeMutableRawPointer, _ count: Int) -> Int { MemorySource(data).read(position, buffer, count) }

        func write(_ position: Int, _ buffer: UnsafeRawPointer, _ count: Int) {
            if position == data.count { return data.append(contentsOf: UnsafeRawBufferPointer(start: buffer, count: count)) }
            if position + count > data.count { truncate(position + count) }
            data.withUnsafeMutableBytes { ($0.baseAddress! + position).copyMemory(from: buffer, byteCount: count) }
        }

        func truncate(_ size: Int) { data = size < data.count ? Array(data[0..<size]) : data + bytes(size - data.count) }
    }

    /// Passes the data on in small pieces, as drives and connections do at times.
    final class SlowSource: RandomSource {
        private let data: MemorySource
        private let most: Int

        init(_ data: [UInt8], _ most: Int) {
            self.data = MemorySource(data)
            self.most = most
        }

        var size: Int { data.size }

        func read(_ position: Int, _ buffer: UnsafeMutableRawPointer, _ count: Int) -> Int { data.read(position, buffer, min(count, most)) }
    }

    static func resource(_ name: String) throws -> [UInt8] { try Expected.bytes("media/" + name) }

    /// A text file. Git gives text files the line ends of Windows there, so they are taken out again.
    static func text(_ name: String) throws -> String { try resource(name).text().replacingOccurrences(of: "\r\n", with: "\n") }

    /// The lines of a text file, each split at "|".
    static func table(_ name: String) throws -> [[String]] { try text(name).components(separatedBy: "\n").filter { !$0.isEmpty }.map { $0.components(separatedBy: "|") } }

    /// The first half of the SHA-256, long enough to compare files.
    static func shortHash(_ data: [UInt8]) -> String { sha256(data).toHex(0, 16) }

    /// Runs a reader on changed and cut copies of a file. Only errors for the user may come out.
    static func checkDamaged(_ data: [UInt8], _ rounds: Int = 300, file: StaticString = #filePath, line: UInt = #line, _ read: ([UInt8]) throws -> Void) {
        var random = JavaRandom(1)
        for round in 0..<rounds {
            var copy = data
            if round % 3 == 0 {
                copy = Array(data[0..<random.nextInt(data.count + 1)])
            } else {
                // Damage near the start hits the tables, damage elsewhere the content.
                let limit = round % 3 == 1 ? min(data.count, 512) : data.count
                for _ in 0..<1 + random.nextInt(8) {
                    let place = random.nextInt(limit)
                    copy[place] = random.nextInt(3) == 0 ? 0xFF : UInt8(truncatingIfNeeded: random.nextInt())
                }
            }
            do {
                try read(copy)
            } catch {
                XCTAssertTrue(error is UserException || error is EOFException, "Round \(round) ends with \(error)", file: file, line: line)
            }
        }
    }
}
