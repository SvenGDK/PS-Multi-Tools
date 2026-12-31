import XCTest
@testable import Core

/// The time that the processor has worked for the tests, in milliseconds. Other programs do not change it.
var processorTime: Int { Int(clock_gettime_nsec_np(CLOCK_PROCESS_CPUTIME_ID) / 1_000_000) }

/// What a scan of the library has found, by path.
struct LibraryScan {
    let found: [String: LibraryEntry]
    let skipped: [String: String]

    func entry(_ path: String, line: UInt = #line) throws -> LibraryEntry { try XCTUnwrap(found[path], path, line: line) }
}

/// Small backups of all consoles in a folder of the test.
final class SampleLibrary {
    let root: DiskFolder
    let expected: Json

    init(_ root: DiskFolder) throws {
        self.root = root
        expected = try Expected.read("library/scans.json")
        try SampleTree.extract("library/tree.zip", root)
        for part in try expected.at("packages").items.map(\.items) {
            try SampleTree.put(root, part[0].string, SampleTree.packageOf(part[1].string).part(part[2].int, part[3].int))
        }
        try SampleTree.useTitles(Expected.read("files/names.json"))
    }

    func scan(_ consoles: Set<ConsoleId>, scanner: LibraryScanner = LibraryScanner(), operation: Operation = Operation(), below: String = "") throws -> LibraryScan {
        let found = Atomic<[LibraryEntry]>([])
        let skipped = Atomic<[SkippedBackup]>([])
        try scanner.scan(root.folderAt(below), consoles, operation, { entry in found.run { $0.append(entry) } }, { backup in skipped.run { $0.append(backup) } })
        XCTAssertEqual(found.value.count, Set(found.value.map(\.path)).count, "An entry was reported twice.")
        XCTAssertEqual(skipped.value.count, Set(skipped.value.map(\.path)).count, "A problem was reported twice.")
        return LibraryScan(found: Dictionary(found.value.map { ($0.path, $0) }) { $1 }, skipped: Dictionary(skipped.value.map { ($0.path, $0.reason) }) { $1 })
    }

    static let all = Set(ConsoleId.allCases)
}
