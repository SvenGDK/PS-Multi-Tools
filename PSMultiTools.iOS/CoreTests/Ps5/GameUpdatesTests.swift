import XCTest
@testable import Core

final class GameUpdatesTests: XCTestCase {
    private static let set = "UP9000-PPSA01325_00-ASTROBOT00000000-A0110-V0100"
    private static let other = "UP9000-PPSA99999_00-OTHER00000000000-A0110-V0100"

    private let operation = Operation()
    private let updates = GameUpdates()
    private let values = Ps5Samples.values
    private let set = GameUpdatesTests.set
    private let other = GameUpdatesTests.other
    private var folder: DiskFolder!

    override func setUpWithError() throws { folder = try temporaryFolder() }

    private func put(_ path: String, _ text: String? = nil) throws { try folder.put(path, text ?? path) }

    private var items: [UpdateItem] { updates.state.value.items }

    /// The parts of a small package for the PS5: two parts and the last one, which has the details.
    private static func samples() throws -> (first: [UInt8], second: [UInt8], last: [UInt8]) {
        let package = try Zlib.gunzip(Expected.bytes("packages/ps5.pkg.gz"))
        return (package.part(0, 0x50000), package.part(0x50000, 0x80000), package.part(0xD0000, 0x20000))
    }

    func testReadsPagesAndNamesLikeTheDesktopProgram() {
        values.compare("site") { html in
            guard let title = UpdateSite.parse(html, "PPSA99999") else { return "null" }
            return [title.titleId, title.name, title.contentId, title.publisher, title.region, title.coverUrl ?? "null"].joined(separator: "|")
        }
        func shown(_ value: Bool) -> String { value ? "True" : "False" }
        let names = values.lines("updates.in").map { name in
            UpdatePackage.parse(name).map { "\($0.titleId)|\($0.set)|\($0.part)|\(shown($0.isSource))|\(shown($0.isMerged))|\($0.mergedName)" } ?? "null"
        }
        XCTAssertEqual(names.joined(separator: "\n"), values["updates.out"])
        XCTAssertEqual(values.lines("addresses.in").map { UpdateSite.packageName($0) ?? "null" }.joined(separator: "\n"), values["addresses.out"])
        XCTAssertEqual(UpdateSite.pageOf("PPSA01325"), "https://prosperopatches.com/PPSA01325")
        XCTAssertTrue(UpdateSite.layoutScript.hasPrefix("(function () {\n  var style") && UpdateSite.layoutScript.hasSuffix("})();\n"))
    }

    func testSurvivesCutOffAndDeepPages() {
        let page = Array(values["site.0.in"].unicodeScalars)
        for length in 0...page.count { _ = UpdateSite.parse(String(String.UnicodeScalarView(page[..<length])), "PPSA99999") }
        XCTAssertEqual(UpdateSite.parse(String(repeating: "<div>", count: 150) + "<h1 class=\"bd-title\">Deep</h1>", "PPSA99999")?.name, "Deep")
        XCTAssertNil(UpdateSite.parse(String(repeating: "<div>", count: 100_000), "PPSA99999"))
        XCTAssertNil(UpdateSite.parse(String(repeating: "<", count: 100_000), "PPSA99999"))
        XCTAssertNil(UpdateSite.parse(String(repeating: "<a b='", count: 20_000), "PPSA99999"))
    }

    func testKeepsAListOfPackages() throws {
        XCTAssertEqual(userMessage { try updates.search("PPSA", operation) }, "Enter a title ID with four letters and five digits, for example PPSA01650.")
        XCTAssertEqual(updates.browserPage(" ppsa01325 "), "https://prosperopatches.com/PPSA01325")
        XCTAssertEqual(updates.browserPage("x"), "https://prosperopatches.com/")
        XCTAssertEqual(updates.state.value.downloadsLabel, "Downloads")
        XCTAssertNil(updates.addAddress("https://a.example/file.zip"))
        XCTAssertEqual(userMessage { try updates.addText("nothing here https://a.example/") }, "The text contains no address of a .pkg file.")
        let text = "See \"https://a.example/\(set)_1.pkg?key=1\" and\nHTTPS://b.example/\(set)_0.pkg, https://b.example/\(set)_sc.pkg\thttps://a.example/\(set)_1.pkg"
        XCTAssertEqual(try updates.addText(text).count, 4)
        XCTAssertEqual(items.map(\.fileName), ["\(set)_0.pkg", "\(set)_1.pkg", "\(set)_sc.pkg"])
        XCTAssertEqual(updates.state.value.message, "\(set)_1.pkg is already in the list.")
        XCTAssertEqual(updates.state.value.downloadsLabel, "Downloads (3 new)")
        XCTAssertEqual(items[0].titleId, "PPSA01325")
        XCTAssertEqual(items.map(\.mayHaveCertificateProblem), [false, false, true])
        XCTAssertEqual(items[0].mergeText, "Not merged")
        XCTAssertTrue(updates.certificateQuestion(items[2], "b.example").hasPrefix("\(set)_sc.pkg comes from b.example. "))

        updates.setSize(items[1].id, 5000)
        updates.setSize(items[1].id, 7000)
        XCTAssertEqual(items[1].sizeText, "4.88 KB")
        updates.sort(.size)
        XCTAssertEqual(items.map(\.fileName), ["\(set)_0.pkg", "\(set)_sc.pkg", "\(set)_1.pkg"])
        updates.sort(.size)
        XCTAssertTrue(updates.state.value.isDescending)
        XCTAssertEqual(items.map(\.fileName), ["\(set)_1.pkg", "\(set)_0.pkg", "\(set)_sc.pkg"])
        updates.sort(.file)
        XCTAssertEqual(items[0].fileName, "\(set)_0.pkg")
    }

    func testFollowsDownloads() throws {
        let added = try updates.addText("https://b.example/\(set)_0.pkg https://b.example/\(set)_sc.pkg")
        XCTAssertEqual(Set(try updates.toLoad([]).map(\.id)), Set(added.map(\.id)))
        func item(_ index: Int) -> UpdateItem { items.first { $0.id == added[index].id }! }
        let file = try updates.load(added[0].id, folder) { address, name in
            XCTAssertEqual(address, "https://b.example/\(set)_0.pkg")
            XCTAssertEqual(item(0).state, .loading)
            return try folder.write(name, bytes(2000))
        }
        XCTAssertEqual(file.size, 2000)
        XCTAssertEqual(item(0).state.text, "Downloaded")
        XCTAssertEqual(userMessage { try updates.toLoad([added[0].id]) }, "The selected packages are already downloaded.")
        assertThrows(IOException.self) {
            try updates.load(added[1].id, folder) { _, _ in
                XCTAssertEqual(userMessage { try updates.pieces(added[0].id) }, "Wait until all parts of this update are downloaded.")
                XCTAssertEqual(updates.delete([added[1].id]), ["\(set)_sc.pkg is being downloaded. Cancel it on the Activity page first."])
                throw IOException("lost")
            }
        }
        XCTAssertEqual(item(1).state, .failed)
        assertThrows(CancellationException.self) { try updates.load(added[1].id, folder) { _, _ in throw CancellationException() } }
        XCTAssertEqual(item(1).state, .waiting)

        XCTAssertEqual(updates.deleteQuestion([added[0].id]), "This deletes \(file.location) from this device.")
        XCTAssertNil(updates.deleteQuestion([added[1].id]))
        XCTAssertEqual(updates.delete(Set(added.map(\.id))), [])
        XCTAssertTrue(items.isEmpty)
        XCTAssertEqual(folder.entryNames, [])
    }

    func testKeepsTheFileOfAnotherPackage() throws {
        // An address of the user can lead to a package without the name of an update.
        let added = try XCTUnwrap(updates.addAddress("https://b.example/homebrew.pkg"))
        try updates.load(added.id, folder) { _, name in try folder.write(name, bytes(100)) }
        XCTAssertEqual(items[0].file?.name, "homebrew.pkg")
        try updates.scan(folder, operation)
        XCTAssertEqual(items.map(\.fileName), ["homebrew.pkg"])
        XCTAssertEqual(userMessage { try updates.pieces(added.id) }, "Choose a downloaded part of the update, for example the last one with _sc.pkg.")
        XCTAssertNotNil(updates.deleteQuestion([added.id]))
        XCTAssertEqual(updates.delete([added.id]), [])
        XCTAssertEqual(folder.entryNames, [])
    }

    func testFindsThePackagesOfTheDownloadFolder() throws {
        for name in ["\(set)_0.pkg", "sub/\(set)_1.pkg", "\(other)-merged.pkg", "\(other)_0.pkg", "game.pkg"] { try put(name) }
        let waiting = try updates.addText("https://b.example/\(set)_0.pkg https://b.example/\(set)_sc.pkg")
        try updates.scan(folder, operation)
        try updates.scan(folder, operation)
        XCTAssertEqual(Set(items.map(\.fileName)), ["\(set)_0.pkg", "\(set)_1.pkg", "\(set)_sc.pkg", "\(other)-merged.pkg", "\(other)_0.pkg"])
        XCTAssertEqual(items.count, 5)
        XCTAssertEqual(items.first { $0.id == waiting[0].id }?.state, .loaded)
        XCTAssertEqual(items.filter { $0.fileName.hasPrefix(other) }.map(\.mergeText), ["Merged", "Merged"])
        let part = try XCTUnwrap(items.first { $0.fileName == "\(other)_0.pkg" })
        XCTAssertEqual(updates.mergeQuestion(part.id), "\(other)-merged.pkg already exists.")
        XCTAssertNil(updates.mergeQuestion(waiting[0].id))
        let merged = try XCTUnwrap(items.first { $0.fileName == "\(other)-merged.pkg" })
        XCTAssertEqual(userMessage { try updates.pieces(merged.id) }, "\(other)-merged.pkg is already merged.")
        XCTAssertEqual(userMessage { try updates.pieces(waiting[1].id) }, "Choose a downloaded part of the update, for example the last one with _sc.pkg.")
        // Deleted with another app.
        try folder.fileAt("\(other)_0.pkg")?.delete()
        try updates.scan(folder, operation)
        XCTAssertFalse(items.contains { $0.fileName == "\(other)_0.pkg" })
        let cancelled = Operation()
        cancelled.cancel()
        assertThrows(CancellationException.self) { try updates.scan(folder, cancelled) }
    }

    private func pieces(_ name: String) throws -> [StorageFile] { try XCTUnwrap(UpdatePackage.find(folder, operation).first { $0.update.fileName == name }, name).pieces() }

    private func texts(_ files: [StorageFile]) throws -> [String] { try files.map { try $0.readAll().text() } }

    func testCollectsThePiecesOfAnUpdate() throws {
        try put("\(set)_0.pkg", "zero")
        try put("\(set)_1.pkg", "one")
        XCTAssertEqual(userMessage { try pieces("\(set)_0.pkg") }, "\(set)_sc.pkg is missing. On the site it is the button SC.")
        try put("\(set)_SC.pkg", "last")
        let found = try pieces("\(set)_1.pkg")
        XCTAssertEqual(found.map(\.name), ["\(set)_0.pkg", "\(set)_1.pkg", "\(set)_2.pkg"])
        XCTAssertEqual(try texts(found), ["zero", "one", "last"])
        XCTAssertEqual(folder.entryNames.count, 3)
        try put("\(set)_3.pkg", "three")
        XCTAssertEqual(userMessage { try pieces("\(set)_0.pkg") }, "\(set)_2.pkg is missing. Download all pieces of the update first.")
        try put("\(other)_sc.pkg")
        XCTAssertEqual(userMessage { try pieces("\(other)_sc.pkg") }, "\(other)_0.pkg is missing. Download all pieces of the update first.")
        try put("\(other).pkg")
        XCTAssertEqual(userMessage { try pieces("\(other).pkg") }, "\(other).pkg is not part of a split update.")
    }

    func testFindsPiecesInTheFolderOfTheDesktopProgram() throws {
        try put("\(set)/\(set)_0.pkg", "zero")
        try put("\(set)/\(set)_1.pkg", "last")
        XCTAssertEqual(try texts(pieces("\(set)_0.pkg")), ["zero", "last"])
        // The last part was downloaded a second time.
        try put("\(set)_sc.pkg", "LAST")
        XCTAssertEqual(try texts(pieces("\(set)_sc.pkg")), ["zero", "last"])
        try put("\(set)_sc.pkg", "another")
        XCTAssertEqual(try texts(pieces("\(set)_sc.pkg")), ["zero", "last", "another"])
        try put("\(set)_0.pkg", "zero")
        XCTAssertEqual(try pieces("\(set)_sc.pkg").count, 3)
        try put("\(set)_0.pkg", "zero with another size")
        let error = userMessage { try pieces("\(set)_sc.pkg") }
        XCTAssertTrue(error.hasPrefix("\(set)_0.pkg exists twice with different sizes: in ") && error.hasSuffix(" Delete the wrong one."), error)
    }

    func testJoinsThePiecesToOnePackage() throws {
        let (first, second, last) = try Self.samples()
        for (name, data) in [("_0", first), ("_1", second), ("_sc", last)] { try folder.put("\(set)\(name).pkg", data) }
        try updates.scan(folder, operation)
        let id = items.last!.id
        let outcome = try updates.merge(id, folder, operation)
        XCTAssertEqual(outcome.message, "3 parts were merged into \(set)-merged.pkg.")
        XCTAssertTrue(try folder.fileAt("\(set)-merged.pkg")?.readAll() == first + second + last)
        XCTAssertTrue(items.allSatisfy(\.isMerged))
        XCTAssertEqual(updates.mergeQuestion(id), "\(set)-merged.pkg already exists.")
        XCTAssertEqual(try updates.titleIdOf(outcome.files[0]), "PPSA54321")
        try folder.put("\(set)_sc.pkg", bytes(100))
        let error = userMessage { try updates.merge(id, folder, operation) }
        XCTAssertTrue(error.hasPrefix("\(set) cannot be merged. The last part"), error)
    }

    /// A small update has only two files, and the first one has no number in its name.
    func testJoinsAnUpdateWithTwoFiles() throws {
        let (first, second, last) = try Self.samples()
        try folder.put("\(set).pkg", first + second)
        try updates.scan(folder, operation)
        XCTAssertEqual(items.map(\.mergeText), ["Not merged"])
        XCTAssertEqual(userMessage { try updates.merge(items[0].id, folder, operation) }, "\(set)_sc.pkg is missing. On the site it is the button SC.")

        // The last part comes from the site.
        let waiting = try updates.addText("https://b.example/\(set)_sc.pkg")[0]
        try updates.load(waiting.id, folder) { try folder.write($1, last) }
        XCTAssertEqual(items.map(\.isPiece), [true, true])
        try updates.scan(folder, operation)
        XCTAssertEqual(items.map(\.isPiece), [true, true])
        // The details are only in the last part.
        let id = try updates.titleIdOf(folder.put("complete.pkg", first + second + last))
        for name in ["\(set).pkg", "\(set)_sc.pkg"] { XCTAssertEqual(try updates.titleIdOf(XCTUnwrap(folder.fileAt(name)), folder: folder), id) }
        for item in items {
            XCTAssertEqual(try updates.pieces(item.id).map(\.name), ["\(set)_0.pkg", "\(set)_1.pkg"])
            XCTAssertEqual(try updates.merge(item.id, folder, operation).message, "2 parts were merged into \(set)-merged.pkg.")
            XCTAssertTrue(try folder.fileAt("\(set)-merged.pkg")?.readAll() == first + second + last)
        }
        XCTAssertEqual(items.map(\.mergeText), ["Merged", "Merged"])

        // A complete package with the same name has nothing to do with a last part that was left over.
        try folder.put("\(set).pkg", first + second + last)
        try folder.fileAt("\(set)-merged.pkg")?.delete()
        try updates.scan(folder, operation)
        XCTAssertEqual(items.map(\.mergeText), ["", "Not merged"])
        XCTAssertEqual(userMessage { try updates.pieces(items[0].id) }, "Choose a downloaded part of the update, for example the last one with _sc.pkg.")
        XCTAssertEqual(userMessage { try updates.pieces(items[1].id) }, "\(set)_0.pkg is missing. Download all pieces of the update first.")
        XCTAssertEqual(userMessage { try pieces("\(set).pkg") }, "\(set).pkg is not part of a split update.")
        // That includes a complete one that was loaded a moment ago.
        let complete = try updates.addText("https://b.example/\(other).pkg")[0]
        try updates.load(complete.id, folder) { try folder.write($1, first + second + last) }
        XCTAssertEqual(items.first { $0.id == complete.id }?.isPiece, false)
        XCTAssertEqual(items.first { $0.id == complete.id }?.mergeText, "")

        // The parts with a number count more.
        try folder.put("\(set).pkg", first + second)
        try folder.put("\(set)_0.pkg", first)
        try folder.put("\(set)_1.pkg", second)
        XCTAssertEqual(try pieces("\(set)_sc.pkg").map(\.size), [first.count, second.count, last.count])
    }

    func testFindsTheTitleIdOfAGame() throws {
        try put("Game/sce_sys/param.json", "{\"titleId\":\"PPSA07777\"}")
        XCTAssertEqual(try updates.titleIdOf(folder.subfolder("Game")), "PPSA07777")
        try put("Other/sce_sys/param.json", "{")
        try put("PS4/sce_sys/param.json", "{\"titleId\":\"CUSA7\"}")
        for name in ["Other", "PS4"] { XCTAssertEqual(userMessage { try updates.titleIdOf(folder.subfolder(name)) }, "\(name) has no PS5 title ID.") }
        XCTAssertEqual(userMessage { try updates.titleIdOf(folder.put("text.pkg", "text")) }, "text.pkg has no PS5 title ID.")
    }
}
