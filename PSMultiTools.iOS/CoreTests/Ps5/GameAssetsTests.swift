import XCTest
@testable import Core

final class GameAssetsTests: XCTestCase {
    private var folder: DiskFolder!

    override func setUpWithError() throws { folder = try temporaryFolder() }

    func testListsVideosSoundsPicturesAndFonts() throws {
        let game = try folder.subfolder("PPSA01234-app0")
        for name in ["eboot.bin", "Z.png", "media/intro.MP4", "media/b.at9", "media/A.ogg", "media/font.otf", "media/wood.dds", "media/photo.jpeg", "media/photo.txt"] { try game.put(name, bytes(10)) }
        let assets = try GameAssets.find(game, Operation())
        XCTAssertEqual(assets.map(\.path), ["media/intro.MP4", "media/A.ogg", "media/b.at9", "media/photo.jpeg", "media/wood.dds", "Z.png", "media/font.otf"])
        XCTAssertEqual(assets[0].name, "intro.MP4")
        XCTAssertEqual(assets[0].folder, "media")
        XCTAssertEqual(assets[0].size, 10)
        XCTAssertEqual(assets[5].folder, "")
        XCTAssertEqual(GameAssets.filters(assets).map(\.label), ["All (7)", "Videos (1)", "Sounds (2)", "Pictures (3)", "Fonts (1)"])
        XCTAssertEqual(GameAssets.filter(assets, .picture, "PHOTO").map(\.path), ["media/photo.jpeg"])
        XCTAssertEqual(GameAssets.filter(assets, nil, " media/ ").count, 6)
        XCTAssertEqual(GameAssets.emptyText(game), "PPSA01234-app0 contains no videos, sounds, pictures or fonts that can be shown.")
    }

    func testReadsSizeAndPixelsOfPictures() throws {
        let texture = try Expected.bytes("media/bc7.dds")
        let picture = try DdsImage.decode(texture)
        try folder.put("a.dds", texture)
        try folder.put("b.png", picture.toPng())
        let assets = try GameAssets.find(folder, Operation())
        let dds = try GameAssets.readPicture(assets[0])
        XCTAssertEqual(dds.sizeText, "31 x 34 pixels")
        XCTAssertEqual(dds.texture?.argb, picture.argb)
        XCTAssertEqual(try GameAssets.readPicture(assets[0], maxSide: 12).texture?.height, 11)
        XCTAssertEqual(try GameAssets.readPicture(assets[0], maxSide: .max).texture?.height, 34)
        let png = try GameAssets.readPicture(assets[1])
        XCTAssertEqual(png.sizeText, "31 x 34 pixels")
        XCTAssertNil(png.texture)
    }

    /// A font file that only has names, each with its platform, its language and the text.
    private func font(_ names: (Int, Int, String)...) -> [UInt8] {
        func short(_ values: Int...) -> [UInt8] { values.flatMap { [UInt8($0 >> 8 & 255), UInt8($0 & 255)] } }
        func int(_ values: Int...) -> [UInt8] { values.flatMap { short($0 >> 16, $0) } }
        var table = short(0, names.count, 6 + names.count * 12)
        var texts: [UInt8] = []
        for (platform, language, name) in names {
            let data = name.bytes(platform == 1 ? .isoLatin1 : .utf16BigEndian)
            table += short(platform, 1, language, 1, data.count, texts.count)
            texts += data
        }
        table += texts
        return int(0x0001_0000) + short(1) + bytes(6) + Array("name".utf8) + int(0, 28, table.count) + table
    }

    func testReadsTheNameOfAFont() throws {
        func name(_ data: [UInt8]) throws -> String { try FontSample.nameOf(folder.put("a.ttf", data)) }
        let file = font((1, 0, "Mac"), (3, 0x407, "Überschrift"), (3, 0x409, "Headline"))
        XCTAssertEqual(try name(file), "Headline")
        XCTAssertEqual(try name(font((3, 0x407, "Überschrift 😀"), (1, 0, "Mac"))), "Überschrift 😀")
        XCTAssertEqual(try name(font((1, 0, "Mäc"))), "Mäc")
        // The first font of a collection.
        XCTAssertEqual(try name(Array("ttcf".utf8) + [0, 1, 0, 0, 0, 0, 0, 1, 0, 0, 0, 16] + file.moved(16)), "Headline")
        for data in [bytes(500), [], Array("true".utf8)] { XCTAssertEqual(userMessage { try name(data) }, "This file is not a readable font.") }

        var random = JavaRandom(1)
        for round in 0..<300 {
            var copy = file
            if round % 3 == 0 { copy = Array(file.prefix(random.nextInt(file.count + 1))) } else {
                for _ in 0..<1 + random.nextInt(8) { copy[random.nextInt(copy.count)] = random.nextInt(3) == 0 ? 255 : UInt8(truncatingIfNeeded: random.nextInt()) }
            }
            do { _ = try name(copy) } catch { XCTAssertTrue(error is UserException || error is EOFException, "Round \(round) ends with \(error)") }
        }
    }

    func testReadsAFontOfTheSystem() throws {
        let path = "/System/Library/Fonts/Supplemental/Arial.ttf"
        try XCTSkipUnless(FileManager.default.fileExists(atPath: path))
        XCTAssertEqual(try FontSample.nameOf(DiskFile(path)), "Arial")
        XCTAssertFalse(FontSample.lines.isEmpty)
    }
}

private extension [UInt8] {
    /// A font of one table that starts at another place of its file.
    func moved(_ by: Int) -> [UInt8] {
        var copy = self
        copy.putI32be(20, copy.u32be(20) + by)
        return copy
    }
}
