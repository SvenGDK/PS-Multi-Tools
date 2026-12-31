import XCTest
@testable import Core

/// The pictures have random blocks of every kind. Their pixels were decoded by the desktop version.
final class TextureTests: XCTestCase {
    /// The start of the SHA-256 of the pixels (red, green, blue, alpha).
    private func hashOf(_ picture: Picture) -> String { String(sha256(ImagingSamples.bytesOf(picture.argb)).toHex().prefix(32)) }

    func testDecodesEveryTextureFormatLikeTheDesktopVersion() throws {
        let rows = try Expected.text("media/textures.txt").lines().filter { !$0.isEmpty }.map { $0.components(separatedBy: "|") }
        XCTAssertEqual(rows.count, 22)
        for row in rows { XCTAssertEqual(hashOf(try DdsImage.decode(Expected.bytes("media/\(row[0]).dds"))), row[1], row[0]) }
    }

    func testSavesTexturesAsPngWithoutLoss() throws {
        for name in ["bc7", "bc4", "rgb24", "argb1555"] {
            let picture = try DdsImage.decode(Expected.bytes("media/\(name).dds"))
            let png = picture.toPng()
            XCTAssertEqual(try Pictures.sizeOf(png), PictureSize(width: picture.width, height: picture.height))
            XCTAssertEqual(try ImagingSamples.readPng(png), picture.argb, name)
        }
    }

    func testAnswersDamagedTexturesWithAnError() throws {
        for name in ["bc1", "bc6", "bc7", "rgb24", "rgb10a2"] { ImagingSamples.checkDamaged(try Expected.bytes("media/\(name).dds")) { _ = try DdsImage.decode($0) } }
        XCTAssertEqual(userMessage { try DdsImage.decode(Expected.bytes("media/bc7.dds").part(0, 400)) }, "The DDS picture is incomplete.")
        XCTAssertFalse(userMessage { try DdsImage.decode(bytes(200)) }.isEmpty)
    }

    func testReadsTheSamePixelsFromTexturesAsTheDesktopVersion() throws {
        XCTAssertEqual(ImagingSamples.textures.map(\.name), hashes.map(\.key))
        for (texture, expected) in zip(ImagingSamples.textures, hashes) { XCTAssertEqual(hashOf(try DdsImage.decode(texture.data)), expected.value, texture.name) }
    }

    func testReadsAllNamesOfTheSameFormats() throws {
        func picture(_ code: String, _ format: Int, _ blocks: Int) throws -> String {
            hashOf(try DdsImage.decode(ImagingSamples.header(code: code, format: format) + ImagingSamples.noise(3, blocks * 272)))
        }
        let groups: [(codes: [String], formats: [Int], blocks: Int)] = [
            (["DXT1"], [70, 71, 72], 8), (["DXT2", "DXT3"], [73, 74, 75], 16), (["DXT4", "DXT5"], [76, 77, 78], 16),
            (["ATI1", "BC4U"], [79, 80], 8), (["ATI2", "BC5U"], [82, 83], 16),
        ]
        for group in groups {
            let hashes = try group.codes.map { try picture($0, 0, group.blocks) } + group.formats.map { try picture("", $0, group.blocks) }
            XCTAssertEqual(Set(hashes).count, 1, "\(group.codes)")
        }
    }

    func testSaysWhatIsWrongWithATexture() {
        func problem(_ data: [UInt8]) -> String { userMessage { try DdsImage.decode(data) } }
        let texture = ImagingSamples.texture("dxt5")
        XCTAssertEqual(problem(texture.part(0, texture.count - 1)), "The DDS picture is incomplete.")
        XCTAssertEqual(problem(ImagingSamples.texture("masks24").part(0, 12000)), "The DDS picture is incomplete.")
        XCTAssertEqual(problem(bytes(200)), "This is not a DDS picture.")
        XCTAssertEqual(problem(ImagingSamples.header(code: "DXT9")), "The DDS format DXT9 cannot be read.")
        XCTAssertEqual(problem(ImagingSamples.header(format: 999)), "The DDS format 999 cannot be read.")
        XCTAssertEqual(problem(ImagingSamples.header(code: "\u{1}\0\0\0")), "The DDS format 1 cannot be read.")
        XCTAssertEqual(problem(ImagingSamples.header(flags: 0x40, bits: 12)), "DDS pictures with 12 bits per pixel cannot be read.")
        XCTAssertEqual(userMessage { try Pictures.sizeOf(ImagingSamples.header(0, code: "DXT1")) }, "The picture has a size that cannot be read (0 x 67).")
        let largest = ImagingSamples.header(65535, 65535, code: "DXT1")
        XCTAssertEqual(userMessage { try Pictures.sizeOf(largest) }, "The picture has a size that cannot be read (65535 x 65535).")
        // A phone has not enough memory for the pixels.
        XCTAssertEqual(problem(ImagingSamples.header(16384, 4096, code: "DXT1")), "The picture has a size that cannot be read (16384 x 4096).")
    }

    /// Changes random bytes of all textures. Damage in the header can also make a picture of another size.
    func testSurvivesDamagedTextures() {
        for texture in ImagingSamples.textures {
            ImagingSamples.checkDamaged(texture.data, 60, seed: 17) { data in
                let size = try Pictures.sizeOf(data)
                // Large sizes are allowed, but they would only make the test slow.
                if DdsImage.isDds(data) && size.width * size.height < 1 << 20 { _ = try DdsImage.decode(data).toPng() }
            }
        }
    }

    func testDecodesLargeTexturesQuickly() throws {
        let formats: [(name: String, format: Int, block: Int)] = [
            ("BC1", 71, 8), ("BC2", 74, 16), ("BC3", 77, 16), ("BC4", 80, 8), ("BC5", 83, 16), ("BC6", 95, 16), ("BC7", 98, 16), ("RGBA", 28, 64),
        ]
        for (name, format, block) in formats {
            var data = ImagingSamples.header(4096, 4096, format: format)
            let noise = ImagingSamples.noise(6, 1 << 16)
            while data.count < 148 + 1024 * 1024 * block { data += noise }
            let start = DispatchTime.now().uptimeNanoseconds
            let picture = try DdsImage.decode(data)
            let milliseconds = Double(DispatchTime.now().uptimeNanoseconds - start) / 1_000_000
            XCTAssertEqual(picture.argb.count, 4096 * 4096)
            print("\(name) with 4096 x 4096 pixels: \(milliseconds) ms")
            #if !DEBUG
            XCTAssertLessThan(milliseconds, 500, name)
            #endif
        }
    }

    /// From the desktop program.
    private let hashes: KeyValuePairs = [
        "dxt1": "2BE9413060D350229DD328F274299C28", "dxt3": "729AC916D0D9521B575A45871DB92120", "dxt5": "369C51D74B7ADAE976604E93334AF0D7",
        "ati1": "8783BE1DB1D21892FD99B4029CFCC7EE", "ati2": "885B2E0E40A744393A37FDC7E97CC54A", "bc7": "2A3619C34B8576F18C7BFE1065DF0B78",
        "bc6u": "08E7C5F0C4E1BCA3C15EB777C89B7912", "bc6s": "6D635209F965766E2F24855FA501E63B", "plain28": "C95BD73FE6D184B13D284FC1FCBEDE5F",
        "plain87": "0D28D7275994F0FF4B5D87909FF8ADD9", "plain88": "98CD142FB5EA68312BBC0656B1AB836D", "plain24": "2F26E7E9436C154DAA0547F17D390C74",
        "plain61": "F2742DB0004C540E1728489C00FE9828", "plain65": "F87C6F521102D8854FA7687EA5E4E3C9", "plain49": "F3FDAC77995EC8E6576CF6DDE8D29D6E",
        "plain85": "2DC8BCF9501C27E3DA9C02B678029578", "plain86": "03C18C3809AE4E5C9966B4BA78BC2486", "plain115": "D98550A3F82F956F5A06A7792FD3037C",
        "masks24": "0B01EC03BC788A35AD4A1BAE32447556", "masks32": "F5EB33EAEF2EA09DE1B486A2F5DBF8F0", "masks16": "EE997A8E40AFDC3060E7E9D74EA78A12",
        "grey8": "F898BD2C922D35A8E85CB142529191D1", "greyalpha16": "A3511A2A50137DBB3705F54C57D476C7", "pitch": "7DA55DADB09D8A3261E6EA05B0195595",
    ]
}
