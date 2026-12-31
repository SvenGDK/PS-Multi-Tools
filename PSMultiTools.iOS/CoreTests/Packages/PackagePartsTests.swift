import XCTest
@testable import Core

/// Checks and joins disc backups and split packages. The desktop version has made the same list with its own classes.
final class PackagePartsTests: XCTestCase {
    func testGivesTheSameResultAsTheDesktopVersion() throws {
        let expected = try TestData.sections("parts-expected.txt")
        let lines = try TestData.text("parts.txt").components(separatedBy: "\n").filter { !$0.isEmpty }
        XCTAssertEqual(expected.count, lines.count)
        for line in lines {
            let name = line.substringBefore("|")
            let isDisc = name.hasPrefix("disc/")
            var files = isDisc ? try SplitSamples.disc() : try SplitSamples.packages()
            try SplitSamples.change(&files, line.substringAfter("|"))
            let folder = try TestData.save(temporaryFolder(), files)
            assertSameText(expected[name], try PackageDump.attempt { isDisc ? try runDisc(folder) : try runSplit(folder) }, name)
        }
    }

    private func runDisc(_ folder: DiskFolder) throws -> String {
        let list = DiskFile(folder.path + "/app.json")
        var log = ""
        let operation = Operation { log += "  log: \($0)\n" }
        return "list = \(Ps5DiscBackup.isList(list) ? "yes" : "no")\n" + (try PackageDump.attempt {
            let backup = try Ps5DiscBackup.open(list, folder)
            var text = "parts = \(backup.parts.map(\.name).joined(separator: ", "))\nsize = \(backup.size)\n"
            text += "checksums = \(backup.hasChecksums ? "yes" : "no")\ncontent = \(try backup.readContentId())\n"
            text += try PackageDump.attempt { PackageDump.of(try backup.check(operation)) }
            text += try PackageDump.attempt { "joined = \(PackageDump.hash(try backup.join(folder, "joined.pkg", operation).readAll()))\n" }
            return text + log
        })
    }

    private func runSplit(_ folder: DiskFolder) throws -> String {
        let found = try PackageMerger.find(folder)
        var text = ""
        for set in found.sets {
            text += "set \(set.name) = \(set.parts.map(\.name).joined(separator: ", "))\n  size = \(set.size)\n  problem = \(set.problem ?? "none")\n"
            var log = ""
            let operation = Operation { log += "  log: \($0)\n" }
            text += try PackageDump.attempt { "  merged = \(PackageDump.hash(try PackageMerger.merge(set, folder.folder("target"), operation).readAll()))\n" }
            let again = try PackageMerger.findWith(set.parts[set.parts.count - 1], folder.list().compactMap { $0 as? StorageFile })
            text += log + "  found again = \(again.map { String($0.parts.count) } ?? "no")\n"
        }
        return text + "skipped = \(found.skipped.joined(separator: ", "))\n"
    }
}
