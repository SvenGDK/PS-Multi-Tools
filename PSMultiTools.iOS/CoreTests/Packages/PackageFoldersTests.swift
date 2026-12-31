import XCTest
@testable import Core

/// Reads folders with games and checks folders with apps. The desktop version has made the same list with its own classes.
final class PackageFoldersTests: XCTestCase {
    func testGivesTheSameResultAsTheDesktopVersion() throws {
        let expected = try TestData.sections("trees.txt")
        let archive = try ZipReader(source: MemorySource(Expected.bytes("packages/trees.zip")))
        XCTAssertGreaterThan(expected.count, 20)
        for (name, text) in expected.sorted(by: { $0.key < $1.key }) {
            // The name of the folder is the title when there is no better one.
            let folder = DiskFolder(try temporaryFolder().path + "/" + name.substringAfter("/"))
            try FileManager.default.createDirectory(atPath: folder.path, withIntermediateDirectories: true)
            let items = archive.items.filter { $0.name.hasPrefix(name + "/") && !$0.isFolder }
            try TestData.save(folder, items.map { (String($0.name.dropFirst(name.count + 1)), try archive.read($0)) })

            // The first line tells the kind, which the app finds out before it opens something.
            let first = text.substringBefore("\n")
            let head = first.hasPrefix("kind = ") ? first + "\n" : ""
            let actual = head + (try PackageDump.attempt { try run(name, folder, first.removePrefix("kind = ")) })
            assertSameText(text, actual.replacingOccurrences(of: folder.path, with: "<folder>"), name)
        }
    }

    private func run(_ name: String, _ folder: DiskFolder, _ kind: String) throws -> String {
        switch name.substringBefore("/") {
        case "launch":
            var log = ""
            let result = try Ps5LaunchCheck.run(folder, Operation { log += "  log: \($0)\n" })
            return PackageDump.of(result.report) + "  packed: \(result.canBePacked ? "yes" : "no"), unsigned: \(result.hasUnsigned ? "yes" : "no")\n" + log
        case "executables":
            return try Ps5Executables.find(folder, withoutFolders: ["skipped"]).map { path, file in
                "\(path) \(PackageDump.name(try Ps5Executables.identify(file))) \(try Ps5Executables.canStart(file) ? "starts" : "does not start")\n"
            }.joined()
        default:
            let found = FileKind.allCases.first { PackageDump.name($0) == kind } ?? .otherFolder
            let entry: StorageEntry = name.contains("/file-") ? try XCTUnwrap(folder.list().first { $0 is StorageFile && $0.name.hasPrefixIgnoreCase("param.") }) : folder
            return try use(PackageInfo.open(entry, found, folder: folder)) { try PackageDump.of($0) }
        }
    }
}
