import XCTest
@testable import Core

/// Reads and checks right and damaged packages. The desktop version has made the same list with its own classes.
final class PackageScenariosTests: XCTestCase {
    /// What the class that opens images says about these packages.
    private static let imageProblems = [
        "check-store": "The game files of store packages are encrypted with a key that only a console has. They cannot be extracted.",
        "check-place": "The file system of the package is damaged.",
        "check-no-image": "The passcode or the key is wrong.",
    ]

    /// The programs of the test package.
    private final class SampleImage: Ps5ImageContent {
        let paths = ["data/level.bin", "eboot.bin", "sce_module/libc.prx", "sce_sys/about/right.sprx", "sce_sys/keystone"]

        func readStart(_ path: String, _ count: Int) throws -> [UInt8] {
            switch path {
            case "eboot.bin": return try TestData.read("eboot.bin")
            case "sce_module/libc.prx": return try TestData.read("libc.prx")
            default: return bytes(100)
            }
        }

        func close() {}
    }

    func testGivesTheSameResultAsTheDesktopVersion() throws {
        let expected = try TestData.sections("expected.txt")
        let lines = try TestData.text("scenarios.txt").components(separatedBy: "\n").filter { !$0.isEmpty }
        XCTAssertEqual(expected.count, lines.count)
        for line in lines {
            let parts = line.components(separatedBy: "|")
            let (name, test, fileName, neighbor) = (parts[0], parts[1], parts[3], parts[5])
            let data = try TestData.read(parts[2])
            let source = MemorySource(try TestData.change(data, parts[4]))
            let neighbors: (String) throws -> RandomSource? = { $0.equalsIgnoreCase(neighbor) ? MemorySource(try TestData.change(data, parts[6])) : nil }
            let actual = try PackageDump.attempt {
                switch test {
                case "info": return try use(PackageInfo.open(source, fileName, neighbor: neighbors)) { try PackageDump.of($0) }
                case "tables": return try use(Ps5Package.open(source, fileName, neighbor: neighbors)) { try tables($0) }
                default: return try use(Ps5Package.open(source, fileName, neighbor: neighbors)) { try check($0, name, test) }
                }
            }
            assertSameText(expected[name], actual, name)
        }
    }

    private func tables(_ package: Ps5Package) throws -> String {
        try Ps5PackageTables.read(package, Ps5PackageTables.readConfiguration(package)).map { table in
            "[\(table.title)] \(table.columns.joined(separator: " | "))\n" + table.rows.map { "  \($0.joined(separator: " | "))\n" }.joined()
        }.joined()
    }

    private func check(_ package: Ps5Package, _ name: String, _ test: String) throws -> String {
        var log = ""
        let contentId = test == "other" ? "UP0002-PPSA54321_00-SAMPLEGAME000006" : "UP0002-PPSA54321_00-SAMPLEGAME000005"
        let report = try Ps5PackageCheck.run(package, contentId, test != "quick", Operation { log += "  log: \($0)\n" }) {
            if let problem = Self.imageProblems[name] { throw UserException(problem) }
            return SampleImage()
        }
        return PackageDump.of(report) + log
    }
}
