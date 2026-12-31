import XCTest
@testable import Core

final class CardTests: XCTestCase {
    private let changes = MemoryTestFolder("changes")

    private func newCard(megabytes: Int = 1, withEcc: Bool = true) throws -> [UInt8] {
        let output = ByteArrayOutput()
        try NewCard(megabytes: megabytes, hasEcc: withEcc, time: CardRuns.start).writeTo(output, Operation())
        return output.data
    }

    private func open(_ file: StorageFile) throws -> ImageCard {
        let card = try ImageCard.open(file, changes)
        card.now = { CardRuns.start }
        return card
    }

    private func open(_ data: [UInt8]) throws -> ImageCard { try open(MemoryTestFile("card.ps2", data)) }

    private func file(_ name: String, _ size: Int, _ seed: Int = 1) -> MemoryTestFile { MemoryTestFile(name, CardRuns.content(size, seed)) }

    private func add(_ card: ImageCard, _ folder: String, _ files: StorageFile...) throws { try card.add(files, folder, Operation()) }

    private func names(_ card: ImageCard, _ folder: String = "") throws -> [String] { try card.list(folder).map(\.name) }

    private func read(_ card: ImageCard, _ path: String) throws -> [UInt8] {
        try card.extract(CardEntry(path: path, isFolder: false, size: 0, modified: nil), MemoryTestFolder(), "file", Operation()).content
    }

    private func entry(_ card: ImageCard, _ name: String, in folder: String = "") throws -> CardEntry { try XCTUnwrap(card.list(folder).first { $0.name == name }) }

    /// A card with files and folders.
    private func filledCard(withEcc: Bool = true) throws -> [UInt8] {
        let image = MemoryTestFile("card.ps2", try newCard(withEcc: withEcc))
        let card = try open(image)
        try card.createFolder("BASLUS-20062", Operation())
        try add(card, "BASLUS-20062", file("icon.sys", 964), file("save.bin", 30_000))
        try add(card, "", file("list.icn", 100_000, 5), file("empty", 0))
        return image.data
    }

    func testRepeatsTheChangesOfTheDesktopVersion() throws {
        let runs = CardRuns()
        try runs.run(Expected.text("media/cards.txt").lines().filter { !$0.isEmpty })
        XCTAssertEqual(runs.differences.joined(separator: "\n"), "")
        XCTAssertGreaterThan(runs.steps, 600)
    }

    func testCreatesImagesForEachProgram() throws {
        let folder = MemoryTestFolder()
        for (kind, size) in [(CardKind.pcsx2, 8_650_752), (.ps3, 8_650_752), (.openPs2Loader, 8_388_608)] {
            let card = try ImageCard.create(folder, "Memory card" + kind.extension, 8, changes, Operation())
            XCTAssertEqual(card.file.size, size)
            XCTAssertEqual(try card.info().hasEcc, kind != .openPs2Loader)
            XCTAssertEqual(try card.info().size, 8_388_608)
            // The console shows 8000 KB for an empty card, and the root folder uses one of them.
            XCTAssertEqual(try card.info().free, 8000 * 1024)
            XCTAssertTrue(try card.list("").isEmpty)
        }
        XCTAssertEqual(CardKind.ps3.sizes, [8])
        XCTAssertEqual(CardKind.openPs2Loader.label + ": " + CardKind.sizeLabel(16), "Open PS2 Loader (.bin): 16 MB")
    }

    func testReadsWhatWasWritten() throws {
        let card = try open(filledCard())
        XCTAssertEqual(try names(card), ["BASLUS-20062", "list.icn", "empty"])
        XCTAssertEqual(try names(card, "baslus-20062"), ["icon.sys", "save.bin"])
        XCTAssertEqual(try read(card, "BASLUS-20062/SAVE.BIN"), CardRuns.content(30_000, 1))
        XCTAssertEqual(try read(card, "list.icn"), CardRuns.content(100_000, 5))
        XCTAssertEqual(try read(card, "empty").count, 0)
        let entry = try XCTUnwrap(card.list("BASLUS-20062").last)
        XCTAssertEqual(entry.path, "BASLUS-20062/save.bin")
        XCTAssertEqual(entry.size, 30_000)
        XCTAssertEqual(entry.modified, CardRuns.start)
        XCTAssertNil(try card.list("")[0].size)
    }

    func testUsesTheFreeSpaceAgain() throws {
        let card = try open(filledCard())
        let free = try card.info().free
        // Names are the same in upper and lower case, also inside of one call.
        for i in 0..<20 { try add(card, "", file("big", 200_000, i), file("BIG", 150_000, i + 1)) }
        XCTAssertEqual(try card.info().free, free - 147 * 1024)
        XCTAssertEqual(try read(card, "big"), CardRuns.content(150_000, 20))
        try card.delete(entry(card, "BIG"), Operation())
        XCTAssertEqual(try card.info().free, free)
        // The folder has two clusters for its list, and its files have one and thirty.
        try card.delete(entry(card, "BASLUS-20062"), Operation())
        XCTAssertEqual(try card.info().free, free + 33 * 1024)
        try card.format(Operation())
        XCTAssertTrue(try card.list("").isEmpty)
        XCTAssertEqual(card.file.content, try newCard())
    }

    func testKeepsTheCardAfterErrors() throws {
        let image = MemoryTestFile("card.ps2", try filledCard())
        let card = try open(image)
        let before = image.data
        let noSpace = userMessage { try add(card, "", file("first", 480_000), file("second", 900_000)) }
        XCTAssertEqual(Pattern("free: \\d+ KB").replace(noSpace, with: "free: 370 KB"), "The memory card does not have enough space for second. Needed: 879 KB, free: 370 KB.")
        XCTAssertEqual(userMessage { try add(card, "", file("huge", 1_100_000)) }, "huge is larger than the memory card.")
        XCTAssertEqual(userMessage { try add(card, "", file("BASLUS-20062", 10)) }, "BASLUS-20062 is already a folder on the memory card.")
        XCTAssertEqual(userMessage { try add(card, "missing", file("a", 10)) }, "The folder missing is not on the memory card.")
        XCTAssertEqual(userMessage { try card.delete(CardEntry(path: "", isFolder: true, size: nil, modified: nil), Operation()) }, "The root folder cannot be deleted.")
        XCTAssertEqual(userMessage { try card.createFolder("LIST.ICN", Operation()) }, "LIST.ICN is already on the memory card.")

        /// A file on a drive that is gone after it was opened.
        final class BrokenFile: MemoryTestFile {
            private final class Source: RandomSource {
                var size: Int { 50_000 }
                func read(_ position: Int, _ buffer: UnsafeMutableRawPointer, _ count: Int) throws -> Int { throw IOException("The drive is gone.") }
            }

            override func open() -> RandomSource { Source() }
        }

        assertThrows(IOException.self) { try add(card, "", file("first", 1000), BrokenFile("broken", [])) }
        let operation = Operation()
        operation.cancel()
        assertThrows(CancellationException.self) { try card.add([file("first", 1000)], "", operation) }
        assertThrows(CancellationException.self) { try card.format(operation) }
        XCTAssertEqual(image.data, before)
        XCTAssertTrue(changes.entries.isEmpty)
    }

    func testCompletesAChangeAfterTheAppEndedInTheMiddle() throws {
        let actions: [(name: String, run: (ImageCard) throws -> Void)] = [
            ("add", { try self.add($0, "BASLUS-20062", self.file("new", 20_000, 7), self.file("save.bin", 40_000, 9)) }),
            ("delete", { try $0.delete($0.list("")[0], Operation()) }),
            ("folder", { try $0.createFolder("BASLUS-20062/new", Operation()) }),
            ("format", { try $0.format(Operation()) }),
        ]
        for withEcc in [true, false] {
            let start = try filledCard(withEcc: withEcc)
            let startState = try CardRuns.state(start)
            for (name, action) in actions {
                let complete = CardLimitedFile(start, Int.max)
                try action(open(complete))
                let written = Int.max - complete.left
                let expected = try CardRuns.state(complete.data)
                XCTAssertNotEqual(expected, startState)
                // Places in the middle of a page, at the start and at the end.
                for left in Set([0, 1, 100, 527, 528, 529, 700, 5000, 20_123, 60_000, written / 2, written - 1]).sorted() where left < written {
                    let file = CardLimitedFile(start, left)
                    assertThrows(IOException.self) { try action(open(file)) }
                    file.left = Int.max
                    // Without a single other byte the card stays as it was.
                    let isSame = file.data == start
                    _ = try open(file)
                    XCTAssertEqual(try CardRuns.state(file.data), isSame ? startState : expected, "\(name) after \(left) bytes")
                    XCTAssertTrue(changes.entries.isEmpty, "\(name) after \(left) bytes")
                    if name != "format" && !isSame { XCTAssertEqual(file.data, complete.data) }
                }
            }
        }
    }

    func testDoesNotCompleteAChangeInAnotherVersionOfTheImage() throws {
        let start = try filledCard()
        let image = CardLimitedFile(start, 3000)
        assertThrows(IOException.self) { try add(open(image), "", file("new", 20_000)) }
        XCTAssertEqual(changes.entries.count, 1)
        let interrupted = image.data
        image.left = Int.max

        // Another image can have the same name, and a copy from before the change can be elsewhere.
        let changed = try open(start)
        try add(changed, "", file("other", 20_000, 2))
        let other = changed.file.content
        image.replace(other)
        XCTAssertEqual(try names(open(image)), ["BASLUS-20062", "list.icn", "empty", "other"])
        XCTAssertEqual(image.data, other)
        let copy = try open(start)
        XCTAssertEqual(try names(copy).count, 3)
        XCTAssertEqual(copy.file.content, start)
        XCTAssertEqual(changes.entries.count, 1)

        // The right image is found at another place, too.
        let moved = try open(interrupted)
        XCTAssertEqual(try names(moved), ["BASLUS-20062", "list.icn", "empty", "new"])
        XCTAssertEqual(try read(moved, "new"), CardRuns.content(20_000, 1))
        XCTAssertTrue(changes.entries.isEmpty)
    }

    func testRemovesSavedChangesThatNobodyNeeds() throws {
        let start = try filledCard()

        func interrupt(_ left: Int, _ place: String = "card") throws -> CardLimitedFile {
            let image = CardLimitedFile(start, left, place)
            assertThrows(IOException.self) { try add(open(image), "", file("new", 20_000)) }
            image.left = Int.max
            return image
        }

        // The image was not changed yet.
        let untouched = try interrupt(0)
        XCTAssertEqual(try names(open(untouched)).count, 3)
        XCTAssertTrue(changes.entries.isEmpty)

        // The saved change is damaged.
        for size in [0, 10, 24, 5000] {
            let image = try interrupt(3000)
            XCTAssertEqual(changes.entries.count, 1)
            let saved = try XCTUnwrap(changes.entries.first as? MemoryTestFile)
            saved.data = saved.data.part(0, size)
            XCTAssertEqual(try names(open(image)).count, 3)
            XCTAssertTrue(changes.entries.isEmpty)
        }

        // Their images do not come back.
        for i in 0..<14 { _ = try interrupt(3000, "card \(i)") }
        XCTAssertEqual(changes.entries.count, 11)
        let card = try ImageCard.create(MemoryTestFolder(), "new.ps2", 8, changes, Operation())
        XCTAssertTrue(try names(card).isEmpty)
        XCTAssertEqual(changes.entries.count, 10)

        // The app ended while a change was saved.
        let folder = MemoryTestFolder("own folder")
        folder.put(".change.card.part", bytes(100))
        _ = try ImageCard.open(MemoryTestFile("card.ps2", start), folder)
        XCTAssertTrue(folder.entries.isEmpty)
    }

    func testCopiesFoldersInBothDirections() throws {
        let card = try open(newCard())
        let source = MemoryTestFolder("BASLUS-20062")
        source.put("save.bin", CardRuns.content(5000, 3))
        (source.folder("data") as? MemoryTestFolder)?.put("a.txt", "text".utf8Bytes)
        _ = source.folder("empty")
        let single = file("list.icn", 2000)
        XCTAssertEqual(try CardTransfer.spaceFor([source, single]), (5 + 1 + 2) * 1024 + 3 * 512 + 3 * (1024 + 512))
        XCTAssertEqual(try CardJobs.add(card, [source, single], "", Operation()).message, "3 files were added to the memory card.")
        XCTAssertEqual(try names(card, "BASLUS-20062"), ["data", "empty", "save.bin"])
        // A second time the folders exist and the files are replaced.
        source.put("save.bin", CardRuns.content(6000, 4))
        XCTAssertEqual(try CardJobs.add(card, [source], "", Operation()).message, "2 files were added to the memory card.")
        XCTAssertEqual(try names(card), ["BASLUS-20062", "list.icn"])

        let target = try temporaryFolder()
        let entries = try CardJobs.read(card, "").entries
        XCTAssertTrue(try CardJobs.existing(entries, target).isEmpty)
        XCTAssertEqual(try CardJobs.extract(card, entries, target, Operation()).message, "3 files were extracted.")
        XCTAssertEqual(
            try target.walk().map(\.path),
            ["BASLUS-20062", "BASLUS-20062/data", "BASLUS-20062/data/a.txt", "BASLUS-20062/empty", "BASLUS-20062/save.bin", "list.icn"])
        XCTAssertEqual(try target.fileAt("BASLUS-20062/save.bin")?.content, CardRuns.content(6000, 4))
        XCTAssertEqual(try target.fileAt("list.icn")?.modified, Int(CardRuns.start.timeIntervalSince1970) * 1000)
        XCTAssertEqual(try CardJobs.existing(entries, target), ["BASLUS-20062", "list.icn"])
        let folder = try CardJobs.extract(card, [card.list("BASLUS-20062")[0]], MemoryTestFolder(), Operation())
        XCTAssertEqual(folder.message, "1 file was extracted.")
        XCTAssertEqual(folder.files.map(\.name), ["data"])
    }

    /// A name on a card can begin and end with a space. It must not lead to another file.
    func testKeepsNamesWithSpacesApart() throws {
        let card = try open(newCard())
        try card.createFolder("SAVE ", Operation())
        let names = ["a", "a ", " a"]
        try card.add(names.map { MemoryTestFile($0, "[\($0)]".utf8Bytes) }, "SAVE ", Operation())
        XCTAssertEqual(try self.names(card, "SAVE "), names)
        // On the device these three names are the same.
        let target = MemoryTestFolder()
        XCTAssertEqual(try CardTransfer.extract(card, card.list("SAVE "), target, Operation()), 3)
        XCTAssertEqual(try ["a", "a (2)", "a (3)"].map { try target.file($0).content.text() }, ["[a]", "[a ]", "[ a]"])
        try card.delete(card.list("SAVE ")[1], Operation())
        XCTAssertEqual(try card.list("SAVE ").map { try read(card, $0.path).text() }, ["[a]", "[ a]"])
        XCTAssertEqual(CardPath.clean("/A / b"), "A / b")
    }

    /// Upper and lower case make no difference, except for a card that has both names.
    func testTakesTheSameNameFirst() throws {
        let image = MemoryTestFile("card.bin", try newCard(withEcc: false))
        let card = try open(image)
        try add(card, "", file("save", 3000), file("other", 5000, 2))
        XCTAssertEqual(try read(card, "SAVE"), CardRuns.content(3000, 1))
        image.data.put(try placeOf(image.data, "other") + 64, "SAVE\0".latin1)
        XCTAssertEqual(try names(card), ["save", "SAVE"])
        XCTAssertEqual(try read(card, "SAVE"), CardRuns.content(5000, 2))
        XCTAssertEqual(try read(card, "save"), CardRuns.content(3000, 1))
        try card.delete(entry(card, "SAVE"), Operation())
        XCTAssertEqual(try read(card, "Save"), CardRuns.content(3000, 1))
        XCTAssertEqual(try names(card), ["save"])
    }

    func testChecksAllNamesBeforeTheFirstChange() throws {
        let card = try open(newCard())
        let source = MemoryTestFolder("save")
        source.put("good", bytes(10))
        (source.folder("inside") as? MemoryTestFolder)?.put("schön.txt", bytes(10))
        XCTAssertEqual(
            userMessage { try CardJobs.add(card, [source], "", Operation()) },
            "\"schön.txt\" cannot be stored on a memory card. Only digits, simple symbols and letters without accents are allowed.")
        XCTAssertTrue(try card.list("").isEmpty)
        let info = try card.info()
        XCTAssertEqual(
            userMessage { try CardJobs.check([file("a*b", 1)], info) }, "a*b cannot be stored on a memory card. Only digits, simple symbols and letters without accents are allowed.")
        XCTAssertEqual(userMessage { try CardJobs.check([file("a", 500_000), file("b", 590_000)], info) }, "The files need 1.04 MB, but the memory card only has 994 KB free.")
        XCTAssertEqual(CardPath.problem(String(repeating: "a", count: 32)), "Names on a memory card can have at most 31 characters.")
        XCTAssertEqual(CardPath.problem(".."), "This name is reserved.")
        XCTAssertEqual(CardPath.problem(""), "Enter a name.")
        XCTAssertNil(CardPath.problem(String(repeating: "a", count: 31)))
        XCTAssertEqual(CardPath.clean("/A//B/"), "A/B")
        XCTAssertEqual(CardPath.parent("A/B"), "A")
        XCTAssertEqual(CardPath.parent("A"), "")
    }

    func testDescribesACardForThePage() throws {
        let card = try open(filledCard())
        XCTAssertEqual(try CardJobs.createFolder(card, "/", "Aa", Operation()).message, "The folder Aa was created.")
        let page = try CardJobs.read(card, "")
        XCTAssertEqual(page.entries.map(\.name), ["Aa", "BASLUS-20062", "empty", "list.icn"])
        XCTAssertEqual(page.facts.joined(separator: "|"), "Size: 1.00 MB|Free: 860 KB|Page: 512 bytes|Block: 16 pages|ECC: yes")
        XCTAssertEqual(page.problem("aA"), "This name already exists.")
        XCTAssertNil(page.problem("other"))
        XCTAssertEqual(page.find(["EMPTY", "new"]), ["empty"])
        XCTAssertEqual(try CardJobs.read(card, "/baslus-20062/").entries[0].path.substringBefore("/"), "BASLUS-20062")
        XCTAssertEqual(try CardJobs.read(card, "gone").path, "")

        XCTAssertEqual(CardJobs.replaceQuestion(["empty"], nil), "empty is already in this folder. Files with the same name are replaced.")
        XCTAssertEqual(CardJobs.replaceQuestion(["empty"], "Download"), "empty is already in Download. Files with the same name are replaced.")
        XCTAssertEqual(CardJobs.replaceQuestion(["a", "b"], nil), "2 of these names are already in this folder. Files with the same name are replaced.")
        XCTAssertEqual(CardJobs.replaceQuestion(["a", "b"], "Download"), "2 of these names are already in Download. Files with the same name are replaced.")
        XCTAssertEqual(
            CardJobs.deleteQuestion([page.entries[0]]), "The folder Aa and all files inside will be deleted from the memory card. This cannot be undone.")
        XCTAssertEqual(CardJobs.deleteQuestion([page.entries[3]]), "list.icn will be deleted from the memory card. This cannot be undone.")
        XCTAssertEqual(
            CardJobs.deleteQuestion(page.entries), "4 entries will be deleted from the memory card. Folders are deleted with everything in them. This cannot be undone.")
        XCTAssertEqual(
            CardJobs.formatQuestion(card), "Everything on the memory card (card.ps2) will be deleted, including all saved games. This cannot be undone.")
        XCTAssertEqual(try CardJobs.delete(card, [page.entries[0]], Operation()).message, "Aa was deleted.")
        XCTAssertEqual(try CardJobs.delete(card, Array(page.entries.dropFirst()), Operation()).message, "3 entries were deleted.")
        XCTAssertTrue(try card.list("").isEmpty)
        XCTAssertEqual(try CardJobs.format(card, Operation()).message, "The memory card was formatted.")
        let folder = MemoryTestFolder()
        XCTAssertEqual(try CardJobs.saveImage(card, folder, "copy.bin", Operation()).message, "copy.bin was saved.")
        XCTAssertEqual(try folder.file("copy.bin").size, 1 << 20)
        try CardJobs.saveImage(card, folder, "copy.mcd", Operation())
        XCTAssertEqual(try folder.file("copy.mcd").data, card.file.content)
    }

    func testRefusesOtherFiles() throws {
        func message(_ data: [UInt8]) -> String { userMessage { try open(data) } }
        let good = try newCard()
        XCTAssertEqual(message("MC".latin1 + bytes(128 * 1024 - 2)), "card.ps2 is an image of a PS1 memory card. Only PS2 cards can be opened.")
        XCTAssertEqual(message("MC".latin1), "card.ps2 is not an image of a PS2 memory card.")
        XCTAssertEqual(message([]), "card.ps2 is not an image of a PS2 memory card.")
        XCTAssertEqual(message(bytes(1 << 20)), "card.ps2 is not an image of a PS2 memory card, or the card is not formatted.")
        var changed = good
        changed[40] = 1
        XCTAssertEqual(message(changed), "card.ps2: Memory cards with this page size are not supported.")
        for (place, value) in [(52, 0), (48, 0), (52, -1)] {
            changed = good
            changed.putI32le(place, value)
            XCTAssertEqual(message(changed), "card.ps2: The memory card image is damaged.")
        }
        XCTAssertEqual(message(good.part(0, 1 << 20 - 1)), "card.ps2 is not an image of a PS2 memory card.")
    }

    /// Position of an entry in an image without error correction data.
    private func placeOf(_ data: [UInt8], _ name: String) throws -> Int {
        try XCTUnwrap(stride(from: 0, to: data.count, by: 512).first { data[$0 + 1] == 0x84 && data.hasAt($0 + 64, name.latin1 + [0]) })
    }

    /// Lets an entry lead to the clusters of another one, as on a damaged card.
    private func link(_ image: MemoryTestFile, _ entry: String, to target: String) throws {
        let from = try placeOf(image.data, target)
        image.data.put(try placeOf(image.data, entry), image.data.part(from, 20))
    }

    private func delete(_ card: ImageCard, _ path: String) throws { try card.delete(CardEntry(path: path, isFolder: true, size: nil, modified: nil), Operation()) }

    /// On a damaged card two entries can lead to the same folder. Its files are there only once, so they are free after they were deleted.
    func testFreesTheFilesOfAFolderWithTwoEntries() throws {
        let image = MemoryTestFile("card.bin", try newCard(withEcc: false))
        let card = try open(image)
        try card.createFolder("FIRST", Operation())
        let empty = try card.info().free
        try card.createFolder("FIRST/SUB", Operation())
        try add(card, "FIRST", file("large", 300_000))
        try add(card, "FIRST/SUB", file("small", 5000, 2))
        try card.createFolder("SECOND", Operation())
        try link(image, "SECOND", to: "FIRST")
        XCTAssertEqual(try read(card, "SECOND/large"), CardRuns.content(300_000, 1))
        var free = try card.info().free

        // It only fits when the old file makes room.
        try add(card, "SECOND", file("large", 800_000, 3))
        XCTAssertEqual(try entry(card, "large", in: "FIRST").size, 800_000)
        try delete(card, "FIRST/large")
        XCTAssertEqual(try names(card, "SECOND"), ["SUB"])
        XCTAssertEqual(try card.info().free, free + 293 * 1024)

        // The content stays as long as one of the entries leads to it.
        free = try card.info().free
        try delete(card, "FIRST")
        XCTAssertEqual(try card.info().free, free)
        XCTAssertEqual(try names(card), ["SECOND"])
        try add(card, "", file("other", 300_000))
        XCTAssertEqual(try read(card, "SECOND/SUB/small"), CardRuns.content(5000, 2))
        XCTAssertEqual(try read(card, "other"), CardRuns.content(300_000, 1))
        try delete(card, "SECOND")
        try delete(card, "other")
        // The cluster of FIRST is free now. In its place counts the one that SECOND had before the damage, because nothing leads to it anymore.
        XCTAssertEqual(try card.info().free, empty)
        XCTAssertEqual(try names(card), [])
    }

    func testDeletesAFolderInsideOfItselfWithoutTheFolderAroundIt() throws {
        let image = MemoryTestFile("card.bin", try newCard(withEcc: false))
        let card = try open(image)
        try card.createFolder("OUTER", Operation())
        let empty = try card.info().free
        try add(card, "OUTER", file("file", 50_000))
        try card.createFolder("OUTER/LOOP", Operation())
        try card.createFolder("OUTER/TOP", Operation())
        try add(card, "", file("note", 3))
        try link(image, "LOOP", to: "OUTER")
        try link(image, "TOP", to: ".")
        XCTAssertEqual(try names(card, "OUTER/TOP"), ["OUTER", "note"])
        try delete(card, "OUTER/LOOP")
        try delete(card, "OUTER/file")
        XCTAssertEqual(try read(card, "OUTER/TOP/note").count, 3)
        try delete(card, "OUTER")
        XCTAssertEqual(try read(card, "note"), CardRuns.content(3, 1))
        try delete(card, "note")
        // The cluster of OUTER is free now, but nothing leads to those that LOOP and TOP had before the damage.
        XCTAssertEqual(try card.info().free, empty + 1024 - 2 * 1024)
        XCTAssertEqual(try names(card), [])
    }

    /// Free MC Boot stores one program under several names.
    func testKeepsDataWithSeveralNames() throws {
        let image = MemoryTestFile("card.bin", try newCard(withEcc: false))
        let card = try open(image)
        let empty = try card.info().free
        try add(card, "", file("a.elf", 20_000), file("b.elf", 0))
        try link(image, "b.elf", to: "a.elf")
        let free = try card.info().free
        try card.delete(entry(card, "a.elf"), Operation())
        XCTAssertEqual(try card.info().free, free)
        XCTAssertEqual(try read(card, "b.elf"), CardRuns.content(20_000, 1))
        try card.delete(entry(card, "b.elf"), Operation())
        XCTAssertEqual(try card.info().free, empty - 1024)
    }

    /// In a damaged allocation table the clusters of one file can lead into the middle of another one.
    func testKeepsClustersThatAnotherFileNeeds() throws {
        let image = MemoryTestFile("card.bin", try newCard(withEcc: false))
        let card = try open(image)
        try add(card, "", file("first", 10 * 1024), file("second", 10 * 1024, 2))
        let first = image.data.u32le(try placeOf(image.data, "first") + 16)
        let second = image.data.u32le(try placeOf(image.data, "second") + 16)
        // The table begins in the cluster behind the list of its parts. After three clusters of the second file the ones of the first file follow.
        image.data.putI32le(9 * 1024 + 4 * (second + 2), (first + 3) | 0x8000_0000)
        let free = try card.info().free
        try delete(card, "second")
        XCTAssertEqual(try card.info().free, free + 3 * 1024)
        try add(card, "", file("new", 200_000, 3))
        XCTAssertEqual(try read(card, "first"), CardRuns.content(10 * 1024, 1))
        XCTAssertEqual(try read(card, "new"), CardRuns.content(200_000, 3))
    }

    func testEndsWithFoldersThatLeadBackToEachOther() throws {
        let image = MemoryTestFile("card.bin", try newCard(withEcc: false))
        let card = try open(image)
        try card.createFolder("a", Operation())
        try add(card, "a", file("file", 3000))
        for i in 0..<12 { try card.createFolder("a/f\(i)", Operation()) }
        // Each of these folders shows the list that it is in.
        for i in 0..<12 { try link(image, "f\(i)", to: "a") }
        XCTAssertEqual(try card.list("a/f3/f5").count, 13)
        let copy = image.data
        XCTAssertEqual(userMessage { try CardTransfer.extract(card, card.list(""), MemoryTestFolder(), Operation()) }, "The memory card image is damaged.")
        try add(card, "a", file("file", 2000))
        XCTAssertEqual(try read(card, "a/file"), CardRuns.content(2000, 1))
        // The folder with the list is still needed.
        try card.delete(entry(card, "f3", in: "a"), Operation())
        XCTAssertEqual(try card.list("a").count, 12)
        let free = try card.info().free
        try card.delete(entry(card, "a"), Operation())
        XCTAssertTrue(try card.list("").isEmpty)
        // The list of the folder has eight clusters and the file two. The own lists of the twelve folders were lost with the damage.
        XCTAssertEqual(try card.info().free, free + 10 * 1024)
        image.data = copy
        try card.format(Operation())
        XCTAssertEqual(try card.info().free, 994 * 1024)
    }

    func testSurvivesDamagedImages() throws {
        let good = try filledCard(withEcc: false)
        let icon = try placeOf(good, "icon.sys")
        let folder = try placeOf(good, "BASLUS-20062")
        let tables = Array(0..<384) + Array(8 * 1024..<10 * 1024) + Array(icon..<icon + 32) + Array(folder..<folder + 32) + Array(13 * 1024..<13 * 1024 + 32)
        var random = JavaRandom(4)
        var opened = 0
        for round in 0..<400 {
            var data = good
            for _ in 0..<1 + random.nextInt(4) {
                let place = tables[random.nextInt(tables.count)]
                data[place] = random.nextInt(3) == 0 ? 0xFF : UInt8(truncatingIfNeeded: random.nextInt())
            }
            let image = MemoryTestFile("card.bin", data)

            func attempt(_ action: (ImageCard) throws -> Void) {
                let start = image.data
                do {
                    try action(open(image))
                } catch is UserException {
                    XCTAssertEqual(start, image.data, "Round \(round)")
                } catch {
                    XCTFail("Round \(round) ends with \(error)")
                }
            }

            attempt { try CardTransfer.extract($0, CardJobs.read($0, "").entries, MemoryTestFolder(), Operation()) }
            XCTAssertEqual(image.data, data)
            attempt {
                opened += 1
                try add($0, "BASLUS-20062", file("save.bin", 60_000), file("other", 5000))
            }
            attempt { try $0.createFolder("BASLUS-20062/new", Operation()) }
            attempt { card in for entry in try card.list("") { try card.delete(entry, Operation()) } }
            attempt { try $0.format(Operation()) }
        }
        XCTAssertGreaterThan(opened, 100)
        XCTAssertTrue(changes.entries.isEmpty)
    }

    /// The largest card has 128 times the space of the smallest one, and no function may need more than some seconds for it.
    func testWorksWithLargeCards() throws {
        let folder = MemoryTestFolder()
        let card = try ImageCard.create(folder, "large.ps2", 64, changes, Operation())
        let content = CardRuns.content(40_000_000, 9)
        let begin = clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID)
        try add(card, "", MemoryTestFile("large", content))
        XCTAssertEqual(try read(card, "large"), content)
        try card.saveImage(folder, "copy.bin", Operation())
        XCTAssertEqual(try read(open(folder.file("copy.bin")), "large"), content)
        try card.delete(entry(card, "large"), Operation())
        // The list of the root folder has one more cluster and keeps it.
        XCTAssertEqual(try card.info().free, 64_999 * 1024)
        XCTAssertLessThan(clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID) - begin, 20_000_000_000)
    }
}
