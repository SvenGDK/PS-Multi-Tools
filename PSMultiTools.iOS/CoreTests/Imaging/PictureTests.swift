import CoreGraphics
import XCTest
@testable import Core

/// Sizes of picture files, PNG files, smaller pictures and pictures for the screen.
final class PictureTests: XCTestCase {
    private let red: UInt32 = 0xFFFF_0000

    func testTellsTheSizeOfPictures() throws {
        for file in try ImagingSamples.files() { XCTAssertEqual(try Pictures.sizeOf(file.data), PictureSize(width: 40, height: 30), file.name) }
        for texture in ImagingSamples.textures {
            let size = texture.name.hasPrefix("bc") ? PictureSize(width: 256, height: 256) : PictureSize(width: 61, height: 67)
            XCTAssertEqual(try Pictures.sizeOf(texture.data), size, texture.name)
        }
        // The number 0 of an icon stands for 256 pixels.
        XCTAssertEqual(try Pictures.sizeOf([0, 0, 1, 0, 1, 0] + bytes(16)), PictureSize(width: 256, height: 256))
        XCTAssertTrue(Pictures.isPng(try ImagingSamples.files()[0].data))
        XCTAssertFalse(Pictures.isPng(try ImagingSamples.files()[1].data))
        XCTAssertFalse(Pictures.isPng([]))
    }

    func testTurnsTheSizeOfPhotos() throws {
        let jpg = try ImagingSamples.files()[1].data
        for isLittle in [true, false] {
            for direction in 1...8 {
                let size = direction < 5 ? PictureSize(width: 40, height: 30) : PictureSize(width: 30, height: 40)
                XCTAssertEqual(try Pictures.sizeOf(ImagingSamples.photo(jpg, direction, isLittle: isLittle)), size, "\(direction)")
            }
        }
    }

    func testSaysWhatIsWrongWithAPicture() throws {
        let unknown = "The picture is damaged or has an unknown format. PNG, JPG, JPEG XR, BMP, WebP, GIF, ICO and DDS work."
        XCTAssertEqual(userMessage { try Pictures.sizeOf(bytes(100)) }, unknown)
        XCTAssertEqual(userMessage { try Pictures.sizeOf([]) }, unknown)
        for file in try ImagingSamples.files() {
            XCTAssertEqual(userMessage { try Pictures.sizeOf(file.data.part(0, 8)) }, unknown, file.name)
            for length in 0..<min(file.data.count, 64) { _ = try? Pictures.sizeOf(file.data.part(0, length)) }
            ImagingSamples.checkDamaged(file.data.part(0, min(file.data.count, 64)), 600) { _ = try Pictures.sizeOf($0) }
        }
    }

    func testWritesPicturesAsPng() throws {
        let noise = ImagingSamples.noise(9, 61 * 67 * 4)
        let colors = ImagingSamples.make(61, 67) { x, y in UInt32(noise.u32be((y * 61 + x) * 4)) }
        let smooth = ImagingSamples.make(61, 67) { x, y in ImagingSamples.color(x * 4, y * 3, (y * 61 + x) % 7) }
        let white = ImagingSamples.make(61, 67) { _, _ in UInt32.max }
        for (picture, isOpaque) in [(colors, false), (smooth, true), (white, true)] {
            XCTAssertEqual(picture.isOpaque, isOpaque)
            let png = picture.toPng()
            XCTAssertEqual(try Pictures.sizeOf(png), PictureSize(width: 61, height: 67))
            XCTAssertEqual(try ImagingSamples.readPng(png), picture.argb)
            let image = try ImagingSamples.decode(png)
            XCTAssertEqual([image.width, image.height], [61, 67])
            XCTAssertEqual([CGImageAlphaInfo.none, .noneSkipLast, .noneSkipFirst].contains(image.alphaInfo), isOpaque)
        }
        // The rows are stored in the way that needs the least space.
        XCTAssertLessThan(smooth.toPng().count, 2000)
    }

    /// Several threads pack large pictures, each one a part of the rows.
    func testWritesLargePicturesAsPng() throws {
        for (width, height) in [(1500, 1100), (7, 65535), (65535, 9)] {
            for isOpaque in [true, false] {
                let picture = ImagingSamples.make(width, height) { x, y in
                    let i = y * width + x
                    return ImagingSamples.color(x / 5 & 255, y & 255, (i * 7919) >> 9 & 15, alpha: isOpaque ? 255 : i / 3 & 255)
                }
                let png = picture.toPng()
                XCTAssertTrue(try ImagingSamples.readPng(png) == picture.argb, "\(width) x \(height)")
                let image = try ImagingSamples.decode(png)
                XCTAssertEqual([image.width, image.height], [width, height])
            }
        }
    }

    func testMakesTexturesReadyForTheScreen() throws {
        let texture = ImagingSamples.texture("bc7")
        XCTAssertEqual(try ImagingSamples.readPng(Pictures.toDisplayable(texture)), try DdsImage.decode(texture).argb)
        let jpg = try ImagingSamples.files()[1].data
        XCTAssertEqual(try Pictures.toDisplayable(jpg), jpg)
    }

    func testMakesPicturesSmallerWithoutDarkEdges() {
        let picture = Picture(width: 4, height: 2, argb: [red, red, red, 0, red, red, 0, 0]).smaller(2)
        XCTAssertEqual(picture.width, 2)
        XCTAssertEqual(picture.height, 1)
        XCTAssertEqual(picture.argb, [red, 0x40FF_0000])
        XCTAssertEqual(Picture(width: 100, height: 3, argb: [UInt32](repeating: 0, count: 300)).smaller(10).height, 1)
        // Nothing to do.
        XCTAssertEqual(Picture(width: 3, height: 2, argb: [1, 2, 3, 4, 5, 6]).smaller(3).argb, [1, 2, 3, 4, 5, 6])
    }

    func testMakesLargePicturesSmaller() {
        // Every square of 8 x 8 pixels has one color, only the last columns and rows are left over.
        let small = ImagingSamples.make(1003, 805) { x, y in ImagingSamples.color(0, x / 8, y / 8) }.smaller(130)
        XCTAssertEqual([small.width, small.height], [125, 100])
        XCTAssertEqual(small.argb, ImagingSamples.make(125, 100) { x, y in ImagingSamples.color(0, x, y) }.argb)
    }

    func testMakesLargePicturesSmallerStripByStrip() {
        var random = JavaRandom(7)
        let picture = ImagingSamples.make(60, 44) { _, _ in UInt32(truncatingIfNeeded: random.nextInt()) }
        var result = [UInt32](repeating: 0, count: 20 * 14)
        for row in stride(from: 0, to: 44, by: 12) {
            let lines = min(12, 44 - row)
            Picture(width: 60, height: lines, argb: Array(picture.argb[row * 60..<(row + lines) * 60])).shrinkInto(&result, 20, row / 3, 3)
        }
        XCTAssertEqual(result, picture.smaller(20).argb)

        // The short side of a flat texture has fewer pixels than one square. Its small picture was completely transparent.
        let green: UInt32 = 0xFF00_FF00
        var flat = [UInt32](repeating: 0, count: 204)
        ImagingSamples.make(2048, 8) { _, _ in green }.shrinkInto(&flat, 204, 0, 10)
        XCTAssertEqual(flat, [UInt32](repeating: green, count: 204))
        // There is no space for the lines of the picture.
        Picture(width: 2, height: 2, argb: [1, 2, 3, 4]).shrinkInto(&flat, 204, 1, 2)
        XCTAssertEqual(flat, [UInt32](repeating: green, count: 204))
    }

    func testGivesPicturesToTheSystem() throws {
        let colors: [UInt32] = [0xFF10_2030, 0xFF40_5060, 0xFFFF_FFFF, 0xFF00_0000, 0xFFFF_0000, 0xFF00_00FF]
        for pixels in [colors, [0x8010_2030] + colors[1...]] {
            var image = try XCTUnwrap(Picture(width: 3, height: 2, argb: pixels).cgImage())
            XCTAssertEqual([image.width, image.height, image.bitsPerPixel], [3, 2, 32])
            XCTAssertEqual(image.alphaInfo, pixels == colors ? .noneSkipFirst : .first)
            // A copy of the image needs the pixels longer than the picture exists.
            image = try XCTUnwrap(image.copy())
            var shown = [UInt32](repeating: 0, count: 6)
            let bitmap = try XCTUnwrap(CGContext(
                data: &shown, width: 3, height: 2, bitsPerComponent: 8, bytesPerRow: 12, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
            ))
            bitmap.draw(image, in: CGRect(x: 0, y: 0, width: 3, height: 2))
            XCTAssertEqual(Array(shown[1...]), Array(colors[1...]))
            XCTAssertEqual(shown[0], pixels == colors ? colors[0] : 0x8008_1018)
        }
    }

    func testSharesThePixelsWithTheSystem() throws {
        let picture = Picture(width: 2000, height: 1000, argb: [UInt32](repeating: 0xFF12_3456, count: 2_000_000))
        let image = try XCTUnwrap(picture.cgImage())
        let shown = try XCTUnwrap(image.dataProvider?.data)
        XCTAssertEqual(CFDataGetLength(shown), 8_000_000)
        XCTAssertEqual([UInt8](Data(referencing: shown).suffix(4)), [0x56, 0x34, 0x12, 0xFF])
    }
}
