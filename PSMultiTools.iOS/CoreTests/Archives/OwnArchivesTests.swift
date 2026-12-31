import XCTest
@testable import Core

/// Extracts archives of any size without writing their files. Only runs when PSMT_ARCHIVES has the paths of archives, separated by line breaks.
/// For each one it prints the time, and it writes a list with the SHA-256 of all files into the folder PSMT_LISTS.
final class OwnArchivesTests: XCTestCase {
    func testExtractsOwnArchives() throws {
        let paths = (ProcessInfo.processInfo.environment["PSMT_ARCHIVES"] ?? "").lines().filter { !$0.isEmpty }
        try XCTSkipIf(paths.isEmpty, "PSMT_ARCHIVES has no archives.")
        for path in paths {
            let archive = DiskFile(path)
            let list = HashList()
            let begin = clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID)
            do {
                try ArchiveExtractor.extract(archive, HashFolder("", list), Operation { print("## " + $0) })
            } catch {
                XCTFail("\(archive.name): \(error) \((error as? UserException)?.cause.map { "\($0)" } ?? "")")
            }
            // The time of the processor for this thread without the hashes, so other programs do not count.
            let seconds = Double(clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID) - begin - list.hashTime) / 1e9
            var usage = rusage()
            getrusage(RUSAGE_SELF, &usage)
            let speed = Double(list.size) / 1e6 / seconds
            print(String(format: "## %@: %d files, %.1f MB of %.1f MB, %.2f s, %.0f MB/s, most memory %d MB, %.2f s for the hashes",
                         archive.name, list.lines.count, Double(archive.size) / 1e6, Double(list.size) / 1e6, seconds, speed, usage.ru_maxrss >> 20, Double(list.hashTime) / 1e9))
            if let folder = ProcessInfo.processInfo.environment["PSMT_LISTS"] {
                try DiskFolder(folder).write(archive.name + ".txt", list.lines.sorted().joined(separator: "\n").utf8Bytes)
            }
        }
    }
}

/// The files that an archive has.
private final class HashList {
    var lines: [String] = []
    var size = 0
    /// Time in nanoseconds that the checksums took.
    var hashTime: UInt64 = 0
}

/// Takes files and only keeps their checksums.
private final class HashFolder: StorageFolder {
    let name: String
    private let path: String
    private let result: HashList

    init(_ path: String, _ result: HashList) {
        self.path = path
        self.result = result
        name = path.substringAfterLast("/")
    }

    var modified: Int { 0 }
    var location: String { path }
    var identity: String { path }
    var free: Int? { nil }

    func list() -> [StorageEntry] { [] }

    func folder(_ name: String) -> StorageFolder { HashFolder(path + name + "/", result) }

    func create(_ name: String) -> PendingFile { Pending(path + name, result) }

    func rename(_ name: String) -> StorageEntry { self }

    func delete() {}

    private final class Pending: PendingFile {
        private final class Target: RandomTarget {
            private(set) var size = 0
            let hash = Digests.sha256()
            private let result: HashList

            init(_ result: HashList) { self.result = result }

            func read(_ position: Int, _ buffer: UnsafeMutableRawPointer, _ count: Int) -> Int { -1 }

            func write(_ position: Int, _ buffer: UnsafeRawPointer, _ count: Int) {
                XCTAssertEqual(position, size)
                let begin = clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID)
                hash.update(UnsafeRawBufferPointer(start: buffer, count: count))
                result.hashTime += clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID) - begin
                size += count
            }

            func truncate(_ size: Int) {}
        }

        private let path: String
        private let result: HashList
        private let hash: Target

        init(_ path: String, _ result: HashList) {
            self.path = path
            self.result = result
            hash = Target(result)
        }

        var target: RandomTarget { hash }

        func commit() -> StorageFile {
            result.lines.append("\(path)\t\(hash.size)\t\(hash.hash.digest().toHex())")
            result.size += hash.size
            return MemoryTestFile(path, [])
        }

        func close() {}
    }
}
