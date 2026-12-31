import XCTest
@testable import Core

/// What the comparison with the desktop version in ``PackagePartsTests`` does not show.
final class SplitFilesTests: XCTestCase {
    private static let noMatch = "The last part (_sc.pkg) does not match the others, or a part is missing or incomplete."

    private func files(_ names: String...) throws -> [MemoryFile] { SplitSamples.inMemory(try SplitSamples.packages().filter { names.contains($0.name) }) }

    private func changed(_ commands: String) throws -> [MemoryFile] {
        var files = try SplitSamples.packages()
        try SplitSamples.change(&files, commands)
        return SplitSamples.inMemory(files)
    }

    func testPutsThePartsOfAListIntoTheRightOrder() throws {
        let data = try TestData.read("ps5.pkg").part(0, 0xF0000)
        let sorted = try files("x_0.pkg", "x_1.pkg", "x_sc.pkg", "y_0.pkg")
        let mixed = [sorted[2], sorted[3], MemoryFile("notes.txt", []), sorted[1], sorted[0]]
        let found = try PackageMerger.find(mixed)
        XCTAssertEqual(["x", "y"], found.sets.map(\.name))
        XCTAssertEqual(["x_0.pkg", "x_1.pkg", "x_sc.pkg"], found.sets[0].parts.map(\.name))
        XCTAssertEqual("Only one part was found, so there is nothing to merge.", found.sets[1].problem)
        XCTAssertEqual([], found.skipped)

        let set = try XCTUnwrap(PackageMerger.findWith(mixed[3], mixed))
        XCTAssertNil(set.problem)
        XCTAssertEqual("x-merged.pkg", set.outputName)
        XCTAssertEqual(0xF0000, set.size)
        try use(set.open()) { source in
            XCTAssertEqual(0xF0000, source.size)
            XCTAssertEqual(data, try source.readAll())
            // Reads across the borders of the parts.
            for border in [0x50000, 0xD0000] { XCTAssertEqual(data.part(border - 100, 200), try source.readAt(border - 100, 200)) }
        }
        XCTAssertNil(try PackageMerger.findWith(MemoryFile("game.pkg", []), mixed))
        XCTAssertNil(try PackageMerger.findWith(mixed[1], mixed))
        XCTAssertEqual(["y"], try PackageMerger.find(mixed, onlyName: "Y").sets.map(\.name))
    }

    func testSaysWhatIsMissing() throws {
        func problemOf(_ files: [MemoryFile]) throws -> String? { try PackageMerger.find(files).sets[0].problem }
        XCTAssertEqual("The first part x_0.pkg is missing.", try problemOf(files("x_1.pkg", "x_sc.pkg")))
        XCTAssertEqual(Self.noMatch, try problemOf(files("x_0.pkg", "x_sc.pkg")))
        XCTAssertEqual(Self.noMatch, try problemOf(files("x_0.pkg", "x_1.pkg")))
        let set = try PackageMerger.find(files("x_0.pkg", "x_1.pkg")).sets[0]
        XCTAssertEqual("x: " + Self.noMatch, userMessage { try set.open() })
        XCTAssertEqual("x: " + Self.noMatch, userMessage { try PackageMerger.merge(set, CountedFolder(), Operation()) })
    }

    func testADamagedFirstPartDoesNotHideTheOtherPackages() throws {
        let sets = try PackageMerger.find(changed("change x_0.pkg 58=0000000000000080")).sets
        XCTAssertEqual(["x", "y"], sets.map(\.name))
        XCTAssertEqual(Self.noMatch, sets[0].problem)
        XCTAssertEqual("The parts are smaller than the package: 8.00 KB of 6.31 MB. A part is missing or incomplete.", sets[1].problem)
    }

    /// The size of the content and the place of the last part are damaged in many ways. As a negative number each of them would look like a small one, and a sum
    /// that is too large for a number, too.
    func testDamagedNumbersDoNotLookLikeACompletePackage() throws {
        let none = "FFFFFFFFFFFFFFFF"
        let most = "7FFFFFFFFFFFFFFF"
        let least = "8000000000000000"
        let one = "0000000000000001"
        let sizes = [
            "20=\(none)", "28=\(none)", "20=\(most)", "28=\(most)", "20=\(most)\(most)", "20=\(none)\(none)", "20=\(least)\(least)", "20=\(none)\(one)",
            "28=FFFFFFFFFFFF0000",
        ]
        for size in sizes {
            for cut in ["", "cut:4000,"] {
                let problem = try PackageMerger.find(changed("change x_sc.pkg \(cut)\(size)"), onlyName: "x").sets[0].problem
                XCTAssertEqual("The last part is incomplete: \(cut.isEmpty ? "128 KB" : "16.0 KB") of 8388608 TB.", problem, size)
            }
        }
        XCTAssertEqual("The last part is incomplete: 16.0 KB of 128 KB.", try PackageMerger.find(changed("change x_sc.pkg cut:4000"), onlyName: "x").sets[0].problem)
        for place in [none, "FFFFFFFFFFFFFF7F", "0000000000000080"] {
            XCTAssertEqual(Self.noMatch, try PackageMerger.find(changed("change x_0.pkg 58=\(place)")).sets[0].problem, place)
        }
        // The size in the header of a PS4 package.
        let problem = "The parts are smaller than the package: 8.00 KB of 8388608 TB. A part is missing or incomplete."
        for size in [none, most, least] { XCTAssertEqual(problem, try PackageMerger.find(changed("change y_0.pkg 430=\(size)"), onlyName: "y").sets[0].problem, size) }
    }

    /// A drive that was removed, or a file that another app keeps for itself.
    func testAFileWithoutAccessDoesNotHideTheOtherPackages() throws {
        let errors: [(Error, String)] = [
            (IOException("The drive is gone."), "The drive is gone."), (FileNotFoundException("x"), "A file does not exist."),
            (AccessException("x"), "Access denied. Check the write protection and your permissions for this file or folder."),
            (EOFException(), "The file ends too early. It is damaged or incomplete."),
        ]
        for (error, problem) in errors {
            let lost = MemoryFile("a_0.pkg", bytes(5000)) { _ in throw error }
            let sets = try PackageMerger.find([lost, MemoryFile("a_1.pkg", bytes(10))] + files("x_0.pkg", "x_1.pkg", "x_sc.pkg")).sets
            XCTAssertEqual(["a", "x"], sets.map(\.name))
            XCTAssertEqual(problem, sets[0].problem)
            XCTAssertEqual("a: " + problem, userMessage { try sets[0].open() })
            XCTAssertNil(sets[1].problem)
        }
    }

    /// Some updates, for example of YouTube, have only two files. The first one has no number in its name.
    func testTwoFilesAreAPackage() throws {
        let data = try TestData.read("ps5.pkg").part(0, 0xF0000)
        let start = data.part(0, 0xD0000)
        let end = data.part(0xD0000, 0x20000)
        let first = MemoryFile("Tube.PKG", start)
        let last = MemoryFile("tube_sc.pkg", end)
        let all = [last, MemoryFile("other.pkg", bytes(9)), first]
        let found = try PackageMerger.find(all)
        XCTAssertEqual(["other.pkg"], found.skipped)
        XCTAssertEqual(1, found.sets.count)
        let set = found.sets[0]
        XCTAssertEqual(["Tube.PKG", "tube_sc.pkg"], set.parts.map(\.name))
        XCTAssertNil(set.problem)
        for part in set.parts { XCTAssertEqual(["Tube.PKG", "tube_sc.pkg"], try PackageMerger.findWith(part, all)?.parts.map(\.name)) }
        XCTAssertEqual(data, try use(set.open()) { try $0.readAll() })
        let folder = try TestData.save(temporaryFolder(), [(first.name, start), (last.name, end)])
        let merged = try PackageMerger.merge(PackageMerger.find(folder).sets[0], folder, Operation())
        XCTAssertEqual("Tube-merged.pkg", merged.name)
        XCTAssertEqual(data, try merged.readAll())

        // An incomplete last file, and none at all.
        let incomplete = try PackageMerger.find([first, MemoryFile("Tube_sc.pkg", end.part(0, 0x1000))])
        XCTAssertEqual(["The last part is incomplete: 4.00 KB of 128 KB."], incomplete.sets.map(\.problem))
        XCTAssertEqual(0, try PackageMerger.find([first]).sets.count)
        XCTAssertEqual(["Tube.PKG"], try PackageMerger.find([first]).skipped)
        XCTAssertNil(try PackageMerger.findWith(first, [first]))
        // A complete package next to a last part, and one with the usual parts, is no part.
        let complete = try PackageMerger.find([MemoryFile("tube.pkg", data), last])
        XCTAssertEqual(["tube.pkg"], complete.skipped)
        XCTAssertEqual(["The first part tube_0.pkg is missing."], complete.sets.map(\.problem))
        let usual = try PackageMerger.find([first, MemoryFile("Tube_0.pkg", start), last])
        XCTAssertEqual(["Tube.PKG"], usual.skipped)
        XCTAssertEqual([nil], usual.sets.map(\.problem))
    }

    /// The search for backups and the one for updates ask for single files.
    func testKnowsTheFirstOneOfTwoFiles() throws {
        let data = try TestData.read("ps5.pkg").part(0, 0xF0000)
        let start = data.part(0, 0xD0000)
        let first = MemoryFile("Tube.pkg", start)
        let last = MemoryFile("Tube_sc.pkg", data.part(0xD0000, 0x20000))
        XCTAssertTrue(PackageMerger.isFirstOfTwo(first))
        for file in [last, MemoryFile("Tube_0.pkg", start), MemoryFile("Tube.pkg", data), MemoryFile("Tube.pkg", data.part(0, 0x5F)), MemoryFile("Tube.pkg", [])] {
            XCTAssertFalse(PackageMerger.isFirstOfTwo(file), "\(file.name) \(file.size)")
        }
        XCTAssertFalse(PackageMerger.isFirstOfTwo(MemoryFile("Tube.pkg", start) { _ in throw IOException("The drive is gone.") }))
        // A place that no file has counts as one behind the end.
        XCTAssertTrue(PackageMerger.isFirstOfTwo(MemoryFile("Tube.pkg", try TestData.change(data, "58=FFFFFFFFFFFFFFFF"))))

        let all = [MemoryFile("Tubes_sc.pkg", []), last, first, MemoryFile("Tub.pkg", [])]
        for file in [first, last] { XCTAssertEqual(["Tube.pkg", "Tube_sc.pkg"], PackageMerger.pairOf(file, all).map(\.name)) }
        for file in [all[0], all[3]] { XCTAssertEqual([], PackageMerger.pairOf(file, all).map(\.name)) }
        XCTAssertEqual([], PackageMerger.pairOf(MemoryFile("Tube_0.pkg", []), all).map(\.name))
        XCTAssertEqual([], PackageMerger.pairOf(first, all + [MemoryFile("tube_1.pkg", [])]).map(\.name))
    }

    func testMergesIntoAnotherFolderAndStopsWhenTheUserCancels() throws {
        let folder = try TestData.save(temporaryFolder(), SplitSamples.packages().filter { $0.name.hasPrefix("x") })
        let target = try temporaryFolder()
        let set = try PackageMerger.find(folder).sets[0]
        let operation = Operation()
        operation.cancel()
        assertThrows(CancellationException.self) { try PackageMerger.merge(set, target, operation) }
        XCTAssertEqual(0, try target.list().count)
        let merged = try PackageMerger.merge(set, target, Operation())
        XCTAssertEqual(try TestData.read("ps5.pkg").part(0, 0xF0000), try merged.readAll())
        // A merged package is neither a part nor another package of the folder.
        _ = try PackageMerger.merge(set, folder, Operation())
        XCTAssertEqual(1, try PackageMerger.find(folder).sets.count)
        XCTAssertEqual(0, try PackageMerger.find(folder).skipped.count)
    }

    func testFindsTheListsOfDiscBackupsInFolders() throws {
        let list = try TestData.read("app.json")
        let folder = try TestData.save(temporaryFolder(), [
            ("app/PPSA54321/APP.JSON", list), ("app.json", list), ("a/b/c/app.json", list), ("a/b/c/d/app.json", list),
            ("other/app.json", "{\"name\": 1}".utf8Bytes), ("text/app.json", bytes(9)),
        ])
        let found = try Ps5DiscBackup.find(folder, operation: Operation())
        XCTAssertEqual(["a/b/c/app.json", "app.json", "app/PPSA54321/APP.JSON"], found.map(\.path))
        XCTAssertEqual("PPSA54321", found[2].folder.name)
        XCTAssertEqual("app_0.pkg is missing.", userMessage { try Ps5DiscBackup.open(found[0]) })
        let operation = Operation()
        operation.cancel()
        assertThrows(CancellationException.self) { try Ps5DiscBackup.find(folder, operation: operation) }
    }

    func testTellsTheLineOfAMistakeInTheList() throws {
        let damaged = MemoryFile("app.json", "\n{\n \"pieces\": }".utf8Bytes)
        XCTAssertEqual("app.json is damaged. Check line 3.", userMessage { try Ps5DiscBackup.open(damaged, CountedFolder()) })
        // The number of the disc is one larger for the user, also when it is the largest one.
        let text = "{\"pieces\": [{\"url\": \"a.pkg\", \"discNumber\": 9223372036854775807}, {\"url\": \"b.pkg\", \"discNumber\": 1}]}"
        XCTAssertEqual("a.pkg is missing. It is on disc 0.", userMessage { try Ps5DiscBackup.open(MemoryFile("app.json", text.utf8Bytes), CountedFolder()) })
    }

    func testNeverOverwritesAPartOfADiscBackup() throws {
        let folder = try TestData.save(temporaryFolder(), SplitSamples.disc())
        let backup = try Ps5DiscBackup.open(XCTUnwrap(folder.fileAt("app.json")), folder)
        XCTAssertEqual("The new package cannot have the name of a part. Choose another name.", userMessage { try backup.join(folder, "app_1.pkg", Operation()) })
        XCTAssertEqual(try SplitSamples.find(SplitSamples.disc(), "app_1.pkg"), try TestData.content(folder, "app_1.pkg"))
        let joined = try backup.join(folder.folder("target"), "app_1.pkg", Operation())
        XCTAssertEqual(try TestData.read("ps5.pkg").part(0, 0xF0000), try joined.readAll())
    }

    func testStopsTheWorkWithADiscBackup() throws {
        let folder = try TestData.save(temporaryFolder(), SplitSamples.disc())
        let list = try XCTUnwrap(folder.fileAt("app.json"))
        let backup = try Ps5DiscBackup.open(list, folder)
        let operation = Operation()
        operation.cancel()
        assertThrows(CancellationException.self) { try backup.check(operation) }
        assertThrows(CancellationException.self) { try backup.join(folder, "new.pkg", operation) }
        XCTAssertEqual(5, try folder.list().count)

        // A damaged part ends the copy, too.
        try TestData.save(folder, [("app_1.pkg", TestData.change(TestData.content(folder, "app_1.pkg"), "12345=07"))])
        let message = userMessage { try Ps5DiscBackup.open(list, folder).join(folder, "new.pkg", Operation()) }
        XCTAssertEqual("app_1.pkg is damaged at 0x10000. Copy it from the disc again.", message)
        XCTAssertEqual(5, try folder.list().count)
    }

    func testReadsADiscBackupAsAPackage() throws {
        let opened = Atomic<[CountedSource]>([])
        let files = try SplitSamples.disc().map { name, data in
            MemoryFile(name, data) { source in
                let counted = CountedSource(source)
                opened.run { $0.append(counted) }
                return counted
            }
        }
        let backup = try Ps5DiscBackup.open(files[0], CountedFolder(files))
        XCTAssertEqual("UP0002-PPSA54321_00-SAMPLEGAME000005", try backup.readContentId())
        try use(backup.openPackage()) { XCTAssertEqual("Beispiel Spiel", try PackageSummary.read($0, "app.pkg").title) }
        XCTAssertGreaterThan(opened.value.count, 6)
        XCTAssertTrue(opened.value.allSatisfy(\.isClosed))
    }

    func testClosesThePartsWhenOneCannotBeOpened() throws {
        let first = CountedSource(try SplitSamples.find(SplitSamples.packages(), "x_0.pkg"))
        let files = try SplitSamples.packages().prefix(3).map { name, data in
            MemoryFile(name, data) { source in
                if name == "x_1.pkg" { throw FileNotFoundException(name) }
                return name == "x_0.pkg" ? first : source
            }
        }
        // The search only reads the first and the last part.
        let set = try PackageMerger.find(files).sets[0]
        XCTAssertNil(set.problem)
        assertThrows(FileNotFoundException.self) { try set.open() }
        XCTAssertTrue(first.isClosed)
    }
}
