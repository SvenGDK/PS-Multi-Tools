import XCTest
@testable import Core

final class Ps5ProgramReaderTests: XCTestCase {
    private let operation = Operation()

    func testReadsTheStartOfEveryFile() throws {
        for (name, data) in [("ps5-app", TestPackages.ps5App), ("ps5-plain", TestPackages.ps5Plain), ("ps5-zlib", TestPackages.ps5Zlib)] {
            let file = TestPackageFile(name + ".pkg", data)
            try use(Ps5Image.open(file, name == "ps5-app" ? TestPackages.zeros : TestPackages.passcode, operation)) { image in
                XCTAssertTrue(image.files.contains { $0.size > 0x10000 })
                for packed in image.files {
                    let content = try image.readFile(packed.path, operation)
                    for count in [0, 1, 100, 0x10000] {
                        XCTAssertEqual(try image.readStart(packed.path, count), Array(content.prefix(count)), "\(name) \(packed.path) \(count)")
                    }
                }
                userMessage { try image.readStart("missing.bin", 10) }
            }
            XCTAssertFalse(file.isOpen)
        }
    }

    func testNamesUnreadableFiles() throws {
        try use(Ps5Image.open(TestPackageFile("old.pkg", TestPackages.ps5Old), TestPackages.passcode, operation)) { image in
            let problems = try image.files.compactMap { file -> String? in
                do {
                    _ = try image.readStart(file.path, 0x10000)
                    return nil
                } catch let error as UserException {
                    return error.message
                }
            }
            XCTAssertEqual(problems.count, 2)
            XCTAssertTrue(problems[0].contains("cannot be read"), problems[0])
        }
    }

    func testGivesThePackageCheckItsPrograms() throws {
        let file = TestPackageFile("app.pkg", TestPackages.ps5App)
        let operation = operation
        let report = try use(Ps5Package.open(file.open(), "app.pkg", neighbor: { _ in nil })) { pack in
            XCTAssertTrue(pack.isFakeSigned)
            return try Ps5PackageCheck.run(pack, "", true, operation) { try Ps5ProgramReader.open(file, operation) }
        }
        // eboot.bin of this package is noise.
        XCTAssertTrue(report.lines.contains(CheckLine(state: .wrong, name: "eboot.bin", text: "This is not a program.")), "\(report.lines)")
        XCTAssertEqual(report.state, .warning)
        XCTAssertEqual(report.summary, "kstuff accepts this package, but the app in it cannot start.")
        XCTAssertFalse(file.isOpen)
    }
}
