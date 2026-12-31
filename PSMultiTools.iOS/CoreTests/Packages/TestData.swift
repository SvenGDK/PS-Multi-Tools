import XCTest
@testable import Core

/// The files for the tests of packages. The desktop version has written them. They are packed, because packages are mostly empty.
enum TestData {
    private static let files = Atomic<[String: [UInt8]]>([:])

    static func read(_ name: String) throws -> [UInt8] {
        try files.run { files in
            if let known = files[name] { return known }
            let data = try Zlib.gunzip(Expected.bytes("packages/\(name).gz"))
            files[name] = data
            return data
        }
    }

    static func text(_ name: String) throws -> String { try read(name).text() }

    /// The parts of a text whose titles have the form "== title".
    static func sections(_ name: String) throws -> [String: String] {
        var sections: [String: String] = [:]
        for part in ("\n" + (try text(name))).components(separatedBy: "\n== ").dropFirst() { sections[part.substringBefore("\n")] = part.substringAfter("\n", "") }
        return sections
    }

    /// The same bytes as the class Noise of the desktop program gives.
    static func noise(_ seed: Int, _ count: Int) -> [UInt8] {
        var state = UInt32(truncatingIfNeeded: seed)
        return (0..<count).map { _ in
            state = state &* 1_664_525 &+ 1_013_904_223
            return UInt8(state >> 24)
        }
    }

    /// Seconds that all threads of the tests have worked so far. A clock would also show how busy the Mac is.
    static var workTime: Double { Double(clock_gettime_nsec_np(CLOCK_PROCESS_CPUTIME_ID)) / 1e9 }

    /// Megabytes for every second of work. Prints them together with the ones for every second of the clock.
    static func speed(_ name: String, _ size: Int, _ block: () throws -> Void) rethrows -> Double {
        let (clock, work) = (uptime, workTime)
        try block()
        let megabytes = Double(size) / 1_048_576
        let speed = megabytes / max(0.001, workTime - work)
        print("\(name): \(Int(megabytes * 1000 / Double(max(1, uptime - clock)))) MB/s, \(Int(speed)) MB for every second of one core")
        return speed
    }

    /// A changed copy of a file: "part:FROM+COUNT" keeps a part, "cut:SIZE" sets its size, "OFFSET=BYTES" overwrites bytes.
    /// All numbers are hexadecimal, a comma is between the changes.
    static func change(_ data: [UInt8], _ changes: String) throws -> [UInt8] {
        var result = data
        for change in changes.split(separator: ",").map(String.init) {
            if change.hasPrefix("cut:") {
                let size = try number(change.substringAfter(":"))
                result = Array(result.prefix(size)) + bytes(max(0, size - result.count))
            } else if change.hasPrefix("part:") {
                let start = try number(change.substringAfter(":").substringBefore("+"))
                result = result.part(start, min(result.count - start, try number(change.substringAfter("+"))))
            } else {
                result.put(try number(change.substringBefore("=")), try XCTUnwrap(parseHex(change.substringAfter("="))))
            }
        }
        return result
    }

    private static func number(_ text: String) throws -> Int { try XCTUnwrap(text.toInt(radix: 16), text) }

    /// The bytes of a file on a drive.
    static func content(_ folder: DiskFolder, _ path: String) throws -> [UInt8] { try DiskFile(folder.path + "/" + path).readAll() }

    /// Writes files with their folders.
    @discardableResult
    static func save(_ folder: DiskFolder, _ files: [(name: String, data: [UInt8])]) throws -> DiskFolder {
        for (name, data) in files {
            let path = folder.path + "/" + name
            try FileManager.default.createDirectory(atPath: path.substringBeforeLast("/"), withIntermediateDirectories: true)
            try Data(data).write(to: URL(fileURLWithPath: path))
        }
        return folder
    }
}

/// Writes what a class reads as text, like the class Dump of the desktop program.
enum PackageDump {
    static func hash(_ data: [UInt8]?) -> String { data.map { "\($0.count) \(sha256($0).toHex().prefix(16))" } ?? "none" }

    /// The name of a case with a capital letter.
    static func name<T>(_ value: T) -> String { String(describing: value).capitalizedFirst }

    static func of(_ info: PackageInfo) throws -> String {
        var text = ""
        func line(_ name: String, _ value: String?) { text += "\(name) = \(value ?? "null")\n" }
        line("console", info.consoleName)
        line("title", info.title)
        line("titleId", info.titleId)
        line("contentId", info.contentId)
        line("kind", info.kind)
        line("format", info.format)
        line("region", info.region)
        line("size", String(info.size))
        line("json", hash(info.json?.utf8Bytes))
        line("problem", info.filesProblem)
        line("warning", info.warning)
        line("canSave", info.canSaveFiles ? "yes" : "no")
        for row in info.details { line("  " + row.label, row.value) }
        for file in info.files {
            let marks = (file.isFolder ? " folder" : "") + (file.isEncrypted ? " encrypted" : "")
            line("file " + file.name, "\(file.size)\(marks) \(hash(try info.readFile(file.name)))")
        }
        line("icon", hash(try info.readIcon()))
        line("background", hash(try info.readBackground()))
        line("cover", info.coverUrl)
        line("pictures", info.pictures().map(\.name).joined(separator: ", "))
        line("sound", info.sound()?.name)
        line("checksum", info.canVerify ? try info.verify(Operation()).map { $0 ? "True" : "False" } ?? "none" : "no")
        for set in try info.readTrophies() { text += of(set) }
        for note in try info.readChanges() { line("version " + note.version, note.text.replacingOccurrences(of: "\r", with: "").replacingOccurrences(of: "\n", with: "|")) }
        return text
    }

    static func of(_ set: TrophySet) -> String {
        "trophies = \(set.id)|\(set.title)|\(set.version)|\(set.problem ?? "")|\(hash(set.icon))\n" + set.trophies.map {
            "  \($0.id)|\($0.name)|\($0.detail)|\(name($0.grade))|\($0.isHidden ? "hidden" : "")|\(hash($0.picture))\n"
        }.joined()
    }

    static func of(_ report: CheckReport) -> String {
        "\(name(report.state)): \(report.summary)\n" + report.lines.map { "  \(name($0.state)) | \($0.name) | \($0.text)\n" }.joined()
    }

    /// The result of a block, or the text that the user would see. All other errors are bugs.
    static func attempt(_ block: () throws -> String) throws -> String {
        do {
            return try block()
        } catch let error where error is UserException || error is IOException {
            return "error = \(describe(error))\n"
        }
    }
}

extension XCTestCase {
    /// Compares long texts and only shows the first line that is different.
    func assertSameText(_ expected: String?, _ actual: String, _ name: String, file: StaticString = #filePath, line: UInt = #line) {
        guard let text = expected else { return XCTFail("\(name): there is no expected text.", file: file, line: line) }
        let expected = text.trimEnd().components(separatedBy: "\n")
        let actual = actual.trimEnd().components(separatedBy: "\n")
        for i in 0..<max(expected.count, actual.count) where expected.at(i) != actual.at(i) {
            return XCTFail("\(name), line \(i + 1): \"\(expected.at(i) ?? "nothing")\" was expected, not \"\(actual.at(i) ?? "nothing")\".", file: file, line: line)
        }
    }
}

/// Counts what is read, because every read of a package on a web server is a request.
final class CountedSource: RandomSource, @unchecked Sendable {
    private let source: RandomSource
    private let state = Atomic((reads: 0, bytes: 0, isClosed: false))
    let size: Int

    init(_ source: RandomSource) {
        self.source = source
        size = source.size
    }

    convenience init(_ data: [UInt8]) { self.init(MemorySource(data)) }

    var reads: Int { state.value.reads }

    var bytes: Int { state.value.bytes }

    var isClosed: Bool { state.value.isClosed }

    func read(_ position: Int, _ buffer: UnsafeMutableRawPointer, _ count: Int) throws -> Int {
        let read = try source.read(position, buffer, count)
        state.run {
            $0.reads += 1
            $0.bytes += max(0, read)
        }
        return read
    }

    func close() {
        state.run { $0.isClosed = true }
        source.close()
    }
}

/// A folder that only counts what is written into it. It can have files.
final class CountedFolder: StorageFolder, @unchecked Sendable {
    private final class Target: RandomTarget {
        private let folder: CountedFolder

        init(_ folder: CountedFolder) { self.folder = folder }

        var size: Int { 0 }

        func read(_ position: Int, _ buffer: UnsafeMutableRawPointer, _ count: Int) -> Int { -1 }

        func write(_ position: Int, _ buffer: UnsafeRawPointer, _ count: Int) { folder.written.add(count) }

        func truncate(_ size: Int) {}
    }

    private final class Pending: PendingFile {
        private let name: String
        let target: RandomTarget

        init(_ name: String, _ folder: CountedFolder) {
            self.name = name
            target = Target(folder)
        }

        func commit() -> StorageFile { MemoryFile(name, []) }

        func close() {}
    }

    private let entries: [StorageEntry]
    private let written = Atomic(0)

    init(_ entries: [StorageEntry] = []) { self.entries = entries }

    var bytes: Int { written.value }

    var name: String { "" }

    var modified: Int { 0 }

    var location: String { "" }

    var identity: String { "\(ObjectIdentifier(self))" }

    var free: Int? { nil }

    func list() -> [StorageEntry] { entries }

    func folder(_ name: String) -> StorageFolder { self }

    func create(_ name: String) -> PendingFile { Pending(name, self) }

    func rename(_ name: String) -> StorageEntry { self }

    func delete() {}
}

/// A file that is only in memory.
final class MemoryFile: StorageFile {
    let name: String
    private var data: [UInt8]
    /// The size that the file claims to have.
    private let shownSize: Int?
    private let onOpen: ((RandomSource) throws -> RandomSource)?

    /// - Parameter onOpen: Gets the content each time that somebody opens the file, and gives the source for it.
    init(_ name: String, _ data: [UInt8], size: Int? = nil, onOpen: ((RandomSource) throws -> RandomSource)? = nil) {
        self.name = name
        self.data = data
        shownSize = size
        self.onOpen = onOpen
    }

    var size: Int { shownSize ?? data.count }

    var modified: Int { 0 }

    var location: String { name }

    var identity: String { "\(ObjectIdentifier(self))" }

    func open() throws -> RandomSource { try onOpen?(MemorySource(data)) ?? MemorySource(data) }

    func edit() throws -> RandomTarget { throw IOException("Files in memory cannot be changed.") }

    func replace(_ data: [UInt8]) { self.data = data }

    func rename(_ name: String) -> StorageEntry { MemoryFile(name, data) }

    func delete() {}
}
