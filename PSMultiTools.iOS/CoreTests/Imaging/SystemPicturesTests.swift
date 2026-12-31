import CoreGraphics
import ImageIO
import UniformTypeIdentifiers
import XCTest
@testable import Core

/// Pictures of the user for packages and pages: photos, icons and textures.
final class SystemPicturesTests: XCTestCase {
    private let quarters: [UInt32] = [0xFFFF_0000, 0xFF00_FF00, 0xFF00_00FF, 0xFFFF_FFFF]

    /// A photo of 128 x 80 pixels with another color in every quarter, as a camera stores it for this direction.
    private func photo(_ direction: Int, _ type: UTType = .jpeg) throws -> [UInt8] {
        let width = 128
        let height = 80
        let lies = direction >= 5
        let stored = ImagingSamples.make(lies ? height : width, lies ? width : height) { x, y in
            let (u, v) = switch direction {
            case 1: (x, y)
            case 2: (width - 1 - x, y)
            case 3: (width - 1 - x, height - 1 - y)
            case 4: (x, height - 1 - y)
            case 5: (y, x)
            case 6: (width - 1 - y, x)
            case 7: (width - 1 - y, height - 1 - x)
            default: (y, height - 1 - x)
            }
            return quarters[(u < width / 2 ? 0 : 1) + (v < height / 2 ? 0 : 2)]
        }
        let data = NSMutableData()
        let target = try XCTUnwrap(CGImageDestinationCreateWithData(data, type.identifier as CFString, 1, nil))
        let options: [CFString: Any] = [kCGImagePropertyOrientation: direction, kCGImageDestinationLossyCompressionQuality: 1]
        CGImageDestinationAddImage(target, try XCTUnwrap(stored.cgImage()), options as CFDictionary)
        XCTAssertTrue(CGImageDestinationFinalize(target))
        return [UInt8](data as Data)
    }

    private func assertColor(_ place: String, _ found: UInt32, _ expected: UInt32, line: UInt = #line) {
        let difference = [0, 8, 16, 24].map { abs(Int(expected >> UInt32($0) & 255) - Int(found >> UInt32($0) & 255)) }.max()!
        XCTAssertLessThan(difference, 24, "\(place): \(String(found, radix: 16)) instead of \(String(expected, radix: 16))", line: line)
    }

    private func pixel(_ picture: Picture, _ x: Int, _ y: Int) -> UInt32 { picture.argb[y * picture.width + x] }

    func testPhotosStandUpright() throws {
        for direction in 1...8 {
            let photo = try photo(direction)
            XCTAssertEqual(try Pictures.sizeOf(photo), PictureSize(width: 128, height: 80), "\(direction)")
            for (width, height) in [(128, 80), (64, 40), (320, 200)] {
                let shown = try SystemPictures.decode(photo, width, height)
                XCTAssertEqual([shown.width, shown.height], [width, height])
                for i in 0...3 {
                    let found = pixel(shown, width / 4 + i % 2 * width / 2, height / 4 + i / 2 * height / 2)
                    assertColor("direction \(direction), \(width) x \(height), quarter \(i)", found, quarters[i])
                }
            }
        }
    }

    func testTheMiddleOfLongPicturesStays() throws {
        let wide = ImagingSamples.make(300, 100) { x, _ in quarters[x / 100] }.toPng()
        let high = ImagingSamples.make(100, 300) { _, y in quarters[y / 100] }.toPng()
        for data in [wide, high] {
            for size in [100, 40, 150] {
                let shown = try SystemPictures.decode(data, size, size)
                for x in [3, size / 2, size - 4] { for y in [3, size / 2, size - 4] { assertColor("\(x), \(y) of \(size)", pixel(shown, x, y), quarters[1]) } }
            }
        }
    }

    func testIconsKeepTheirTransparency() throws {
        let icon = ImagingSamples.make(200, 200) { x, _ in x < 100 ? 0 : quarters[0] }.toPng()
        let png = try SystemPictures().toPng(icon, 512, 512)
        XCTAssertEqual(try Pictures.sizeOf(png), PictureSize(width: 512, height: 512))
        let shown = try ImagingSamples.readPng(png)
        XCTAssertEqual(shown[256 * 512 + 100], 0)
        XCTAssertEqual(shown[256 * 512 + 400], quarters[0])
        // The colors of transparent parts do not mix with the ones beside them.
        XCTAssertTrue(shown.allSatisfy { $0 >> 24 < 8 || $0 & 0xFFFFFF == quarters[0] & 0xFFFFFF })
        // Pictures without transparency get files without it.
        XCTAssertEqual(try SystemPictures().toPng(photo(1), 64, 64)[25], 2)
    }

    func testOtherFilesGiveAnError() throws {
        let photo = try photo(1)
        for data in ["This is only text.".latin1, photo.part(0, 100), []] {
            XCTAssertFalse(userMessage { try SystemPictures.decode(data, 512, 512) }.isEmpty)
            XCTAssertFalse(userMessage { try SystemPictures.forBuilder(data) }.isEmpty)
            XCTAssertNil(SystemPictures.decode(data, 512))
            XCTAssertEqual(userMessage { try SystemPictures.toJpg(data) }, "The picture is damaged.")
        }
        XCTAssertEqual(
            userMessage { try SystemPictures.forBuilder("This is only text.".latin1) },
            "The picture is damaged or has an unknown format. PNG, JPG, JPEG XR, BMP, WebP, GIF, ICO and DDS work."
        )
    }

    func testGivesFilesThatTheBuilderCanRead() throws {
        // These formats work without the system.
        for file in [try photo(6), ImagingSamples.texture("bc7"), try JpegXrSamples.load().file("gradient")] { XCTAssertEqual(try SystemPictures.forBuilder(file), file) }
        // Others become PNG files, upright and not larger than the pictures of a package.
        let tiff = try photo(6, .tiff)
        assertThrows(FormatException.self) { try Pictures.sizeOf(tiff) }
        let png = try SystemPictures.forBuilder(tiff)
        XCTAssertEqual(try Pictures.sizeOf(png), PictureSize(width: 128, height: 80))
        for i in 0...3 { assertColor("quarter \(i)", try ImagingSamples.readPng(png)[(20 + i / 2 * 40) * 128 + 32 + i % 2 * 64], quarters[i]) }
        let large = try ImagingSamples.encode(ImagingSamples.make(5000, 100) { x, _ in ImagingSamples.color(x / 20, 0, 0) }, .tiff)
        XCTAssertEqual(try Pictures.sizeOf(SystemPictures.forBuilder(large)), PictureSize(width: 3840, height: 76))
    }

    func testAShortcutWithAPhotoIsRight() throws {
        BuildData.useAppFiles()
        let shortcut = Ps5Shortcut()
        shortcut.title = "Test"
        shortcut.link = "https://example.org"
        shortcut.icon = try SystemPictures.forBuilder(photo(6, .tiff))
        shortcut.background = try SystemPictures.forBuilder(photo(3))
        let built = try shortcut.build(temporaryFolder(), "test.pkg", SystemPictures(), Operation())
        let package = try Ps5Package.open(built.file)
        defer { package.close() }
        let report = try Ps5PackageCheck.run(package, shortcut.contentId, true, Operation())
        XCTAssertEqual(report.state, .right, report.lines.map { "\($0.name): \($0.text)" }.joined(separator: "\n"))
        let icon = try XCTUnwrap(package.readFile("icon0.png"))
        XCTAssertEqual(try Pictures.sizeOf(icon), PictureSize(width: 512, height: 512))
        // The icon is a square, so it shows the middle of the photo.
        for i in 0...3 { assertColor("icon, quarter \(i)", try ImagingSamples.readPng(icon)[(128 + i / 2 * 256) * 512 + 128 + i % 2 * 256], quarters[i]) }
        XCTAssertEqual(try Pictures.sizeOf(XCTUnwrap(package.readFile("pic0.png"))), PictureSize(width: 3840, height: 2160))
    }

    func testReadsPicturesInTheSizeThatIsNeeded() throws {
        let picture = ImagingSamples.make(640, 400) { x, y in ImagingSamples.color(x / 3, y / 2, 90) }
        var texture = ImagingSamples.header(640, 400, format: 87)
        for color in picture.argb { texture += [UInt8(truncatingIfNeeded: color), UInt8(truncatingIfNeeded: color >> 8), UInt8(truncatingIfNeeded: color >> 16), 255] }
        for (name, data) in [("png", picture.toPng()), ("jpg", try ImagingSamples.encode(picture, .jpeg)), ("dds", texture)] {
            for size in [1, 100, 256, 320, 639, 640, 5000, .max] {
                let image = try XCTUnwrap(SystemPictures.decode(data, size), "\(name) \(size)")
                XCTAssertGreaterThanOrEqual(image.width, min(size, 640), "\(name) \(size)")
                XCTAssertLessThan(image.width, max(4, min(size, 640) * 2), "\(name) \(size)")
                XCTAssertEqual(Double(image.height), Double(image.width) * 0.625, accuracy: 1, "\(name) \(size)")
                let shown = try XCTUnwrap(Picture(image: image, width: image.width, height: image.height))
                if size >= 100 { assertColor("\(name) \(size)", pixel(shown, image.width / 2, image.height / 2), ImagingSamples.color(106, 100, 90)) }
            }
        }
        let hdr = try JpegXrSamples.load().file("scene-half")
        XCTAssertEqual(SystemPictures.decode(hdr, .max)?.width, try Pictures.sizeOf(hdr).width)
        XCTAssertEqual(SystemPictures.decode(hdr, 100)?.width, try JpegXrImage.decode(hdr, minSize: 100).width)
    }

    func testWritesPicturesAsJpg() throws {
        for file in [try JpegXrSamples.load().file("scene-48bppRGB"), ImagingSamples.texture("bc7"), try photo(6)] {
            let jpg = try SystemPictures.toJpg(file)
            XCTAssertTrue(jpg.hasAt(0, [0xFF, 0xD8, 0xFF]))
            XCTAssertEqual(try Pictures.sizeOf(jpg), try Pictures.sizeOf(file))
        }
        // The colors of a screenshot are the same, except for what gets lost in the file.
        let file = try JpegXrSamples.load().file("ordinary-48bppRGB")
        let expected = try JpegXrImage.decode(file)
        let shown = try SystemPictures.decode(SystemPictures.toJpg(file), 128, 64)
        for i in 0..<32 { assertColor("square \(i)", pixel(shown, i % 8 * 16 + 8, i / 8 * 16 + 8), pixel(expected, i % 8 * 16 + 8, i / 8 * 16 + 8)) }
    }

    func testPicturesOfTheSystemHaveTheSamePixels() throws {
        let opaque = ImagingSamples.make(61, 40) { x, y in ImagingSamples.color(x * 4, y * 6, (x * y) % 256) }
        XCTAssertEqual(try XCTUnwrap(Picture(image: XCTUnwrap(opaque.cgImage()), width: 61, height: 40)).argb, opaque.argb)
        // The system rounds the colors after it has multiplied them with alpha.
        let clear = ImagingSamples.make(61, 40) { x, y in ImagingSamples.color(x * 4, y * 6, (x * y) % 256, alpha: 255 - x * 2) }
        let shown = try XCTUnwrap(Picture(image: XCTUnwrap(clear.cgImage()), width: 61, height: 40))
        for (a, b) in zip(clear.argb, shown.argb) {
            XCTAssertEqual(a >> 24, b >> 24)
            for shift in [0, 8, 16] as [UInt32] { XCTAssertLessThanOrEqual(abs(Int(a >> shift & 255) - Int(b >> shift & 255)), 2) }
        }
        XCTAssertTrue(try XCTUnwrap(Picture(image: XCTUnwrap(opaque.cgImage()), width: 10, height: 10)).isOpaque)
    }
}
