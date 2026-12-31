import XCTest
@testable import Core

/// Reads backups like ``BackupFormats``, but a test can change what it says.
private struct ChangedReader: BackupReader {
    var kind: ((StorageEntry, NearbyFiles?) -> FileKind)?
    var disc: ((StorageFile, NearbyFiles?) throws -> DiscReader)?

    func kindOf(_ entry: StorageEntry, _ near: NearbyFiles?) -> FileKind { kind?(entry, near) ?? BackupFormats.shared.kindOf(entry, near) }

    func readPackage(_ entry: StorageEntry, _ kind: FileKind, _ near: NearbyFiles?) throws -> BackupInfo { try BackupFormats.shared.readPackage(entry, kind, near) }

    func readIcon(_ entry: StorageEntry, _ kind: FileKind, _ near: NearbyFiles?) throws -> [UInt8]? { try BackupFormats.shared.readIcon(entry, kind, near) }

    func openDisc(_ file: StorageFile, _ near: NearbyFiles?) throws -> DiscReader { try disc?(file, near) ?? BackupFormats.shared.openDisc(file, near) }

    func readSheet(_ sheet: StorageFile, _ near: NearbyFiles) throws -> SheetFiles { try BackupFormats.shared.readSheet(sheet, near) }

    func findDiscId(_ file: StorageFile, _ near: NearbyFiles?, _ wholeFile: Bool, _ operation: Operation?) throws -> String? {
        try BackupFormats.shared.findDiscId(file, near, wholeFile, operation)
    }
}

/// A disc whose files are in a folder.
private final class FolderDisc: DiscReader {
    private let folder: DiskFolder

    init(_ folder: DiskFolder) { self.folder = folder }

    var titleId: String? { nil }
    var isPs2: Bool { false }

    func hasFile(_ path: String) -> Bool { true }

    func readFile(_ path: String, _ maxSize: Int) throws -> [UInt8]? { try folder.fileAt(path)?.readAll() }

    func close() {}
}

/// A folder of the app that is full.
private final class FullFolder: StorageFolder {
    private let folder: DiskFolder

    init(_ folder: DiskFolder) { self.folder = folder }

    var name: String { folder.name }
    var modified: Int { folder.modified }
    var location: String { folder.location }
    var identity: String { folder.identity }
    var free: Int? { 0 }

    func rename(_ name: String) throws -> StorageEntry { try folder.rename(name) }
    func delete() throws { try folder.delete() }
    func list() throws -> [StorageEntry] { try folder.list() }
    func folder(_ name: String) throws -> StorageFolder { try folder.folder(name) }
    func create(_ name: String) throws -> PendingFile { throw DiskFullException() }
}

/// Finds and renames the same files as the desktop program.
final class RenameTests: XCTestCase {
    private var expected: Json = .null
    private var names: Json = .null
    private var table: RedumpTitles!
    private var root: DiskFolder!
    private var app: DiskFolder!
    private var history: RenameHistory!

    override func setUpWithError() throws {
        expected = try Expected.read("files/backups.json")
        names = try Expected.read("files/names.json")
        table = RedumpTitles(table: try names.at("table").string)
        root = try temporaryFolder()
        try SampleTree.extract("files/tree.zip", root)
        for name in ["ps3", "ps4", "ps5", "psp", "vita", "debug"] { try SampleTree.put(root, "Packages/" + name + ".pkg", SampleTree.packageOf(name)) }
        app = try temporaryFolder()
        history = RenameHistory(folder: app)
        try SampleTree.useTitles(names)
    }

    override func tearDown() { SampleTree.forgetTitles() }

    private func find(_ options: FindOptions = FindOptions(), below: String = "") throws -> [FoundBackup] {
        try BackupFinder().find(root.folderAt(below), options, Operation())
    }

    private func treeNow() throws -> [String] {
        try root.walk().compactMap { path, entry in
            guard let file = entry as? StorageFile else { return nil }
            let data = file.size < 4096 && FileNames.ending(file.name) != ".pkg" ? Data(try file.readAll()).base64EncodedString() : "-"
            return "\(path) \(file.size) \(data)"
        }.sorted()
    }

    private func treeOf(_ files: Json) -> [String] { files.items.map { "\($0.items[0].string) \($0.items[1].string) \($0.items[2].asText ?? "-")" }.sorted() }

    /// The damaged param.json has another message here, with line and column.
    private func noteOf(_ path: String, _ note: String) -> String { path == "PS5/broken" ? "damaged" : note }

    private func wanted(_ rows: Json) throws -> [[String]] {
        try rows.items.map { row -> [String] in
            var values = try ["path", "name", "headline", "oldName", "console", "state", "note", "isIncluded", "canChoose", "kind", "isFolder"].map { try row.at($0).string }
            values[6] = noteOf(values[0], values[6])
            return values
        }.sortedBy { $0[0] }
    }

    private func shown(_ list: RenameList) -> [[String]] {
        list.rows.map { row -> [String] in
            let state = "\(row.state)".capitalizedFirst
            let kind = "\(row.kind)".capitalizedFirst
            return [
                row.path, row.name, row.headline, row.oldName, row.console, state, noteOf(row.path, row.note),
                "\(row.isIncluded)", "\(row.canChoose)", kind, "\(row.isFolder)",
            ]
        }.sortedBy { $0[0] }
    }

    private func assertRows(_ message: String, _ wanted: [[String]], _ shown: [[String]], line: UInt = #line) {
        XCTAssertEqual(wanted.count, shown.count, message, line: line)
        for (a, b) in zip(wanted, shown) { XCTAssertEqual(a, b, message, line: line) }
    }

    func testFindsTheSameBackupsWithAllOptions() throws {
        for search in try expected.at("found").items {
            func option(_ name: String) throws -> Bool { try search.at(name).string == "true" }
            let options = FindOptions(
                folders: try option("folders"), packages: try option("packages"), discImages: try option("discImages"), subFolders: try option("subFolders")
            )
            XCTAssertEqual(try search.at("paths").strings.sorted(), try find(options).map(\.path).sorted(), "\(options)")
        }
        let direct = try expected.at("direct").strings.map { $0.substringAfter("/") }
        XCTAssertEqual(direct.sorted(), try find(FindOptions(subFolders: false), below: "PS2").map(\.path).sorted())
    }

    func testReadsTheSameDetails() throws {
        let found = Dictionary(uniqueKeysWithValues: try find().map { ($0.path, $0) })
        for line in try expected.at("infos").items {
            let path = try line.at("path").string
            let backup = try XCTUnwrap(found[path], path)
            if try line.at("info").isNull {
                XCTAssertNil(backup.info)
            } else {
                var wanted = try SampleTree.infoOf(line.at("info"))
                wanted.titleProblem = try line.at("titleProblem").asText
                // The desktop program does not look at the program inside of a PSP package here, only in its library.
                if path == "Packages/psp.pkg" {
                    wanted.version = "1.00"
                    wanted.firmware = "6.20"
                }
                // Category and group belong to the library.
                var info = try XCTUnwrap(backup.info, path)
                info.category = ""
                info.group = BackupGroups.games
                XCTAssertEqual(wanted, info)
            }
            if path == "PS5/broken" { XCTAssertNotNil(backup.problem) } else { XCTAssertEqual(try line.at("problem").asText, backup.problem, path) }
            XCTAssertEqual(try line.at("stem").string, backup.stem)
            let prefix = path.contains("/") ? path.substringBeforeLast("/") + "/" : ""
            XCTAssertEqual(try line.at("parts").strings.sorted(), backup.files.map { prefix + $0.name }.filter { $0 != path }.sorted())
            XCTAssertEqual(try line.at("companions").strings.sorted(), backup.companions.map { prefix + $0 }.sorted())
        }
        XCTAssertEqual(63504 + 9408 + 176, found["PS1/old.cue"]?.size)
    }

    func testShowsTheSameNewNamesAndConflicts() throws {
        let run = RenameRun(found: try find(), titles: table)
        for list in try expected.at("lists").items {
            let pattern = try list.at("pattern").string
            run.prepare(pattern, withCompanions: try list.at("companions").string == "true")
            for path in list["excluded"]?.strings ?? [] { run.choose(try XCTUnwrap(run.state.value.rows.first { $0.path == path }), false) }
            // The version of a PSP package is known here.
            let other = ["{Title} [{Id}] [{Type}] [v{Version}]": "PSP Sample [NPEZ00123] [Game] [v1.00].pkg", "{Firmware}": "6.20.pkg"][pattern]
            func rows(_ all: [[String]]) -> [[String]] { other == nil ? all : all.filter { $0[0] != "Packages/psp.pkg" } }
            assertRows(pattern, rows(try wanted(list.at("rows"))), rows(shown(run.state.value)))
            if let other { XCTAssertEqual(other, run.state.value.rows.first { $0.path == "Packages/psp.pkg" }?.headline) }
        }
        XCTAssertEqual(2, run.state.value.rows.filter { !$0.isIncluded }.count)
    }

    func testRenamesAndUndoesTheSameFiles() throws {
        for step in try expected.at("runs").items {
            let before = try treeNow()
            let pattern = try step.at("pattern").string
            let withCompanions = try step.at("companions").string == "true"
            let run = RenameRun(found: try find(), titles: table)
            run.prepare(pattern, withCompanions: withCompanions)
            XCTAssertEqual(try step.at("renamed").int, run.state.value.readyCount)
            var log: [String] = []
            let result = run.run(history, "bookmark \"1\"", Operation { log.append($0) })
            XCTAssertEqual(try step.at("renamed").int, result.renamed)
            XCTAssertEqual(try step.at("failed").int, result.failed)
            XCTAssertEqual(try step.at("log").strings.sorted(), log.filter { !$0.hasPrefix("Not renamed") }.sorted())
            assertRows("after", try wanted(step.at("rows")), shown(run.state.value))
            XCTAssertEqual(treeOf(try step.at("after")), try treeNow())
            XCTAssertEqual(try step.at("count").int, history.count)
            XCTAssertEqual("bookmark \"1\"", history.address)

            run.prepare(pattern, withCompanions: withCompanions)
            assertRows("again", try wanted(step.at("again")), shown(run.state.value))

            let undone = try history.undo(root, Operation())
            XCTAssertEqual(try step.at("undone").int, undone.undone)
            XCTAssertTrue(undone.problems.isEmpty && !undone.isWarning)
            XCTAssertEqual(before, try treeNow())
            XCTAssertEqual(0, history.count)
            XCTAssertEqual("", history.address)
        }
    }

    func testGivesAllFilesOfAnEntryTheirOldNamesWhenOneStepFails() throws {
        let run = RenameRun(found: try find(below: "PS1"), titles: table)
        run.prepare("{Title} [{Id}]")
        let before = try treeNow()
        // Another program writes a file with the new name of the sheet after the list was shown.
        let other = try SampleTree.put(root, "PS1/Metal Example (Disc 1) [SLUS-00594].cue", "mine".utf8Bytes)
        let result = run.run(history, "", Operation())
        XCTAssertEqual(1, result.failed)
        XCTAssertEqual(2, result.renamed)
        XCTAssertTrue(result.isWarning)
        XCTAssertEqual("2 entries were renamed. 1 entry could not be renamed. See the list.", result.text)
        let failed = run.state.value.rows.filter { $0.state == .failed }
        XCTAssertEqual(["old.cue"], failed.map(\.name))
        XCTAssertEqual("Metal Example (Disc 1) [SLUS-00594].cue already exists.", failed.first?.note)
        XCTAssertEqual(failed, run.state.value.rowsOf(.conflicts))
        XCTAssertEqual("mine", try other.readAll().text())
        XCTAssertNotNil(try root.fileAt("PS1/old (Track 1).bin"))
        XCTAssertNotNil(try root.fileAt("PS1/old.sbi"))
        try other.delete()
        XCTAssertEqual(2, try history.undo(root.folderAt("PS1"), Operation()).undone)
        XCTAssertEqual(before, try treeNow())
    }

    /// Nobody could undo a rename that is not noted. So it does not happen, and the history of the run before stays.
    func testRenamesNothingWhenTheHistoryCannotBeWritten() throws {
        let first = RenameRun(found: try find(below: "PS2"), titles: table)
        first.prepare("{Name} x")
        let renamed = first.run(history, "a", Operation()).renamed
        XCTAssertGreaterThan(renamed, 0)
        let before = try treeNow()
        let run = RenameRun(found: try find(below: "PS1"), titles: table)
        run.prepare("{Name} y")
        let ready = run.state.value.readyCount
        let result = run.run(RenameHistory(folder: FullFolder(app)), "b", Operation())
        XCTAssertEqual([0, ready], [result.renamed, result.failed])
        XCTAssertEqual(["The drive is full."], run.state.value.rows.filter { $0.state == .failed }.map(\.note).distinct())
        XCTAssertEqual(before, try treeNow())
        XCTAssertEqual(renamed, history.count)
        XCTAssertEqual("a", history.address)
        run.prepare("{Name} y")
        XCTAssertEqual(ready, run.run(history, "b", Operation()).renamed)
    }

    func testKeepsEntriesInTheHistoryThatCannotBeUndone() throws {
        let run = RenameRun(found: try find(below: "PS2"), titles: table)
        run.prepare("{Name} {Id}")
        XCTAssertEqual(4, run.run(history, "a", Operation()).renamed)
        let blocker = try SampleTree.put(root, "PS2/b second.iso", "other".utf8Bytes)
        var log: [String] = []
        let first = try history.undo(root.folderAt("PS2"), Operation { log.append($0) })
        XCTAssertEqual(3, first.undone)
        XCTAssertEqual(["b second SLUS-20062.iso: b second.iso already exists."], first.problems)
        XCTAssertEqual("3 entries have their old names again. 1 entry could not be changed. See the log.", first.text)
        XCTAssertTrue(log.contains(first.problems[0]))
        XCTAssertEqual(1, history.count)
        XCTAssertEqual("a", history.address)
        try blocker.delete()
        XCTAssertEqual(1, try history.undo(root.folderAt("PS2"), Operation()).undone)
        XCTAssertEqual(0, history.count)
    }

    func testStopsBetweenTwoEntriesAndCanUndoWhatWasDone() throws {
        let before = try treeNow()
        let run = RenameRun(found: try find(), titles: table)
        run.prepare("{Console} {Name}")
        var lines = 0
        var operation: Operation!
        operation = Operation {
            if $0.contains(" -> ") { lines += 1 }
            if lines == 3 { operation.cancel() }
        }
        let result = run.run(history, "", operation)
        XCTAssertEqual(3, result.renamed)
        XCTAssertTrue(result.isCancelled)
        XCTAssertEqual("Canceled. 3 entries were renamed.", result.text)
        XCTAssertEqual(3, history.count)
        var second: Operation!
        second = Operation { _ in second.cancel() }
        let part = try history.undo(root, second)
        XCTAssertTrue(part.isCancelled)
        XCTAssertEqual(1, part.undone)
        XCTAssertEqual(2, history.count)
        XCTAssertEqual(2, try history.undo(root, Operation()).undone)
        XCTAssertEqual(before, try treeNow())
    }

    func testReadsAHistoryWhoseLastLineIsIncomplete() throws {
        let run = RenameRun(found: try find(below: "PS1"), titles: table)
        run.prepare("{Name} x")
        let renamed = run.run(history, "", Operation()).renamed
        let file = try XCTUnwrap(app.fileAt("rename-history.jsonl"))
        try file.replace(Array(file.readAll().dropLast(20)))
        XCTAssertEqual(renamed - 1, history.count)
        XCTAssertEqual(0, RenameHistory(folder: try temporaryFolder()).count)
        XCTAssertEqual("Undo last run", RenameHistory.buttonText(0))
        XCTAssertEqual("Undo last run (4)", RenameHistory.buttonText(4))
    }

    func testChoosesAllEntriesOrNone() throws {
        let run = RenameRun(found: try find(), titles: table)
        run.prepare("{Title} [{Id}]")
        let all = run.state.value.readyCount
        XCTAssertEqual("Rename \(all) entries", run.state.value.buttonText)
        run.choose(try XCTUnwrap(run.state.value.rows.first { $0.state == .ready }), false)
        run.chooseAllOrNone()
        XCTAssertEqual(all, run.state.value.readyCount)
        run.chooseAllOrNone()
        XCTAssertEqual(0, run.state.value.readyCount)
        XCTAssertEqual("Rename", run.state.value.buttonText)
        run.chooseAllOrNone()
        run.prepare("{Nothing}")
        XCTAssertEqual("There is no field {Nothing}.", run.state.value.patternError)
        XCTAssertEqual(0, run.state.value.readyCount)
        XCTAssertEqual(0, run.run(history, "", Operation()).renamed)
        let list = run.state.value
        XCTAssertEqual(list.rows.count, RenameFilter.allCases.dropFirst().reduce(0) { $0 + list.count($1) })
        XCTAssertEqual(["All", "To rename", "Conflicts", "No change"], RenameFilter.allCases.map(\.label))
    }

    func testChangesOnlyTheCaseOfLetters() throws {
        let folder = root.folderAt("PS3")
        _ = try folder.diskFile("disc.iso").rename("bles01017.iso")
        try SampleTree.put(folder, "bles01017.png", "cover".utf8Bytes)
        let reader = ChangedReader(kind: { _, _ in .ps3Iso }, disc: { _, _ in FolderDisc(folder.folderAt("Part 2")) })
        let options = FindOptions(folders: false, packages: false, subFolders: false)
        let run = RenameRun(found: try BackupFinder(reader: reader).find(folder, options, Operation()), titles: nil)
        run.prepare("{Id}")
        XCTAssertEqual([.ready], run.state.value.rows.map(\.state))
        XCTAssertEqual(["BLES01017.iso"], run.state.value.rows.map(\.headline))
        XCTAssertEqual(1, run.run(history, "PS3", Operation()).renamed)
        // Some drives would find the old name as well, so the list of the folder counts.
        XCTAssertEqual(["BLES01017.iso", "BLES01017.png"], try folder.list().map(\.name).filter { $0.contains("01017") }.sorted())
        let again = RenameRun(found: try BackupFinder(reader: reader).find(folder, options, Operation()), titles: nil)
        again.prepare("{Id}")
        XCTAssertEqual([.unchanged], again.state.value.rows.map(\.state))
    }

    func testDoesNotRenameTheChosenFolderItselfAndStopsWhenItIsToldTo() throws {
        let found = try find(below: "PS4/app")
        XCTAssertEqual(["App: Four"], found.map { $0.info?.title })
        let run = RenameRun(found: found, titles: nil)
        run.prepare("{Title}")
        XCTAssertEqual(["To rename app, choose the folder that contains it."], run.state.value.rows.map(\.note))
        XCTAssertEqual([false], run.state.value.rows.map(\.canChoose))

        let cancelled = Operation()
        cancelled.cancel()
        assertThrows(CancellationException.self) { try BackupFinder().find(root, FindOptions(), cancelled) }
        let late = Operation()
        let stopping = ChangedReader(kind: {
            late.cancel()
            return BackupFormats.shared.kindOf($0, $1)
        })
        assertThrows(CancellationException.self) { try BackupFinder(reader: stopping).find(root, FindOptions(), late) }
    }

    func testOneDamagedFileDoesNotStopTheOthers() throws {
        let failing = ChangedReader(disc: { file, near in
            if file.name == "a first.iso" { throw IOException("broken") }
            if file.name == "b second.iso" { throw UserException("worse") }
            return try BackupFormats.shared.openDisc(file, near)
        })
        let found = Dictionary(uniqueKeysWithValues: try BackupFinder(reader: failing).find(root.folderAt("PS2"), FindOptions(), Operation()).map { ($0.name, $0) })
        XCTAssertEqual("broken", found["a first.iso"]?.problem)
        XCTAssertEqual("worse", found["b second.iso"]?.problem)
        XCTAssertEqual("Ghost", found["c third.iso"]?.info?.title)
    }
}
