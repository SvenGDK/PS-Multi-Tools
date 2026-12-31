import XCTest
@testable import Core

/// Reads files with all pixel formats and settings that Windows can write, and some of the time before the standard.
final class JpegXrImageTests: XCTestCase {
    private let gradientSize = PictureSize(width: 50, height: 35)

    private func sizeOf(_ picture: Picture) -> PictureSize { PictureSize(width: picture.width, height: picture.height) }

    private func colorOf(_ x: Int, _ y: Int, alpha: Int = 255) -> UInt32 { ImagingSamples.color(x * 5, y * 7, (x + y) * 3, alpha: alpha) }

    private func assertPixels(_ picture: Picture, line: UInt = #line, _ color: (Int, Int) -> UInt32) {
        let expected = ImagingSamples.make(picture.width, picture.height, color).argb
        guard let i = expected.indices.first(where: { expected[$0] != picture.argb[$0] }) else { return }
        XCTFail("\(i % picture.width) \(i / picture.width): \(String(picture.argb[i], radix: 16)) instead of \(String(expected[i], radix: 16))", line: line)
    }

    private func part(_ pixel: UInt32, _ shift: Int) -> Int { Int(pixel >> UInt32(shift) & 255) }

    func testReadsAllFormatsAndSettingsLikeWindows() throws {
        let samples = try JpegXrSamples.load()
        XCTAssertGreaterThan(samples.results.count, 200)
        for result in samples.results {
            let picture = try JpegXrImage.decode(XCTUnwrap(samples.files.first { $0.name == result.name }).data, minSize: result.minSize)
            XCTAssertEqual(sizeOf(picture), PictureSize(width: result.width, height: result.height), "\(result.name) (\(result.minSize))")
            XCTAssertEqual(JpegXrSamples.checksum(picture), result.checksum, "\(result.name) (\(result.minSize))")
        }
    }

    func testGivesExactlyTheColorsOfALosslessFile() throws {
        let picture = try JpegXrImage.decode(JpegXrSamples.load().file("gradient"))
        XCTAssertEqual(sizeOf(picture), gradientSize)
        assertPixels(picture) { colorOf($0, $1) }
        XCTAssertTrue(picture.isOpaque)
    }

    func testReadsTransparencyInBothKindsOfStorage() throws {
        for name in ["gradient-alpha", "gradient-alpha-interleaved"] {
            assertPixels(try JpegXrImage.decode(JpegXrSamples.load().file(name))) { colorOf($0, $1, alpha: 255 - $0 * 3) }
        }
    }

    func testTakesTheTransparencyOutOfPremultipliedColors() throws {
        let picture = try JpegXrImage.decode(JpegXrSamples.load().file("gradient-premultiplied"))
        for y in 0..<35 {
            for x in 0..<50 {
                let pixel = picture.argb[y * 50 + x]
                XCTAssertEqual(part(pixel, 24), 255 - x * 3)
                for (shift, value) in [(16, x * 5), (8, y * 7), (0, (x + y) * 3)] { XCTAssertLessThanOrEqual(abs(part(pixel, shift) - value), 2, "\(x) \(y)") }
            }
        }
    }

    func testTurnsThePictureAsTheContainerSays() throws {
        // Where the pixel of the file at x and y gets to in the upright picture. The size is 50 x 35.
        let places: [(Int, Int) -> (Int, Int)] = [
            { x, y in (x, y) }, { x, y in (x, 34 - y) }, { x, y in (49 - x, y) }, { x, y in (49 - x, 34 - y) },
            { x, y in (34 - y, x) }, { x, y in (34 - y, 49 - x) }, { x, y in (y, x) }, { x, y in (y, 49 - x) },
        ]
        for (orientation, place) in places.enumerated() {
            let file = JpegXrSamples.withTag(try JpegXrSamples.load().file("gradient"), 0xBC02, orientation)
            let picture = try JpegXrImage.decode(file)
            let size = orientation > 3 ? PictureSize(width: 35, height: 50) : gradientSize
            XCTAssertEqual(sizeOf(picture), size)
            XCTAssertEqual(try JpegXrImage.sizeOf(file), size)
            for y in 0..<35 {
                for x in 0..<50 {
                    let (toX, toY) = place(x, y)
                    XCTAssertEqual(picture.argb[toY * picture.width + toX], colorOf(x, y), "\(orientation): \(x) \(y)")
                }
            }
        }
    }

    private func average(_ picture: Picture, _ shift: Int) -> Double { Double(picture.argb.reduce(0) { $0 + part($1, shift) }) / Double(picture.argb.count) }

    func testGivesSmallerPicturesForPreviews() throws {
        for name in ["scene-48bppRGB", "scene-half", "gradient-alpha", "420-overlap2-spatial", "422-overlap1-spatial"] {
            let file = try JpegXrSamples.load().file(name)
            let full = try JpegXrImage.decode(file)
            let longer = max(full.width, full.height)
            let averages = [0, 8, 16].map { average(full, $0) }
            for minSize in 1...longer + 1 {
                let small = try JpegXrImage.decode(file, minSize: minSize)
                let size = max(small.width, small.height)
                XCTAssertTrue(size == longer || size >= minSize, "\(name) \(minSize): \(size)")
                XCTAssertTrue(size < minSize * 2 + 2 || size <= longer / 16 + 1, "\(name) \(minSize): \(size)")
                // The colors stay the same on average. In tiny pictures the parts at the border count too much for this test.
                if size * 4 < longer { continue }
                for i in 0..<3 { XCTAssertEqual(average(small, i * 8), averages[i], accuracy: 8, "\(name) \(minSize)") }
            }
        }
    }

    func testKeepsTheColorsInPreviews() throws {
        let file = try JpegXrSamples.load().file("ordinary-48bppRGB")
        let full = try JpegXrImage.decode(file)
        // Every square of 16 x 16 pixels has one color, in the smallest picture it is one pixel.
        for minSize in [64, 32, 16, 8] {
            let small = try JpegXrImage.decode(file, minSize: minSize)
            let size = minSize / 8
            XCTAssertEqual(sizeOf(small), PictureSize(width: minSize, height: minSize / 2))
            for y in 0..<4 {
                for x in 0..<8 {
                    let expected = full.argb[(y * 16 + 8) * full.width + x * 16 + 8]
                    let actual = small.argb[(y * size + size / 2) * small.width + x * size + size / 2]
                    for shift in [0, 8, 16] { XCTAssertLessThanOrEqual(abs(part(expected, shift) - part(actual, shift)), 3, "\(minSize): \(x) \(y)") }
                }
            }
        }
    }

    func testTellsTheSizeWithoutTheWholeFile() throws {
        let samples = try JpegXrSamples.load()
        for result in samples.results where result.minSize == 0 {
            let file = try XCTUnwrap(samples.files.first { $0.name == result.name }).data
            XCTAssertEqual(try JpegXrImage.sizeOf(file), PictureSize(width: result.width, height: result.height), result.name)
            XCTAssertEqual(try Pictures.sizeOf(file), PictureSize(width: result.width, height: result.height), result.name)
        }
        let file = try samples.file("gradient")
        let start = file.indexOf("WMPHOTO".latin1)
        for length in stride(from: start, to: file.count, by: 7) { XCTAssertEqual(try JpegXrImage.sizeOf(file.part(0, length)), gradientSize, "\(length)") }
        assertThrows(FormatException.self) { try JpegXrImage.sizeOf(file.part(0, 40)) }
    }

    func testReadsAPictureWithoutContainer() throws {
        let file = try JpegXrSamples.load().file("gradient")
        let stream = Array(file[file.indexOf("WMPHOTO".latin1)...])
        XCTAssertTrue(JpegXrImage.isJpegXr(stream))
        assertPixels(try JpegXrImage.decode(stream)) { colorOf($0, $1) }
    }

    func testRecognizesJpegXrFiles() throws {
        XCTAssertTrue(try JpegXrSamples.load().files.allSatisfy { JpegXrImage.isJpegXr($0.data) })
        for other in ["", "II", "II*\0\u{8}\0\0\0", "MM\0*", "\u{89}PNG\r\n", "WMPHOT"] {
            XCTAssertFalse(JpegXrImage.isJpegXr(other.latin1))
            assertThrows(FormatException.self) { try JpegXrImage.decode(other.latin1) }
            assertThrows(FormatException.self) { try JpegXrImage.sizeOf(other.latin1) }
        }
    }

    func testStopsWhenTheJobIsCancelled() throws {
        let samples = try JpegXrSamples.load()
        let operation = Operation()
        for name in ["tiles-48bppRGB", "gradient-alpha"] { _ = try JpegXrImage.decode(samples.file(name), operation: operation) }
        operation.cancel()
        for name in ["tiles-48bppRGB", "gradient-alpha"] { assertThrows(CancellationException.self) { try JpegXrImage.decode(samples.file(name), operation: operation) } }
    }

    func testNamesFormatsThatNobodyUses() throws {
        // The last byte of the number of the pixel format: 0x54 is CMYK with 32 bits that is stored without a change of the colors.
        var format = try JpegXrSamples.load().file("gradient")
        var version = format
        format[format.i32le(JpegXrSamples.tag(format, 0xBC01)) + 15] = 0x54
        version[version.indexOf("WMPHOTO".latin1) + 8] = 0x21
        XCTAssertEqual(userMessage { try JpegXrImage.decode(format) }, "PS Multi Tools cannot read the JPEG XR format 54.")
        XCTAssertEqual(userMessage { try JpegXrImage.decode(version) }, "PS Multi Tools cannot read the JPEG XR format 2.1.")
        // The format of the colors comes from the picture itself: the four bits behind the signature, the version and three bytes with settings.
        var colors = try JpegXrSamples.load().file("gradient")
        let place = colors.indexOf("WMPHOTO".latin1) + 11
        XCTAssertEqual(colors[place] >> 4, 7)
        colors[place] = 0x30 | colors[place] & 15
        XCTAssertEqual(userMessage { try JpegXrImage.decode(colors) }, "PS Multi Tools cannot read the JPEG XR format Yuv444.")
    }

    func testMakesHdrScreenshotsReadyForTheScreen() throws {
        let file = try JpegXrSamples.load().file("bright-48bppRGB")
        XCTAssertEqual(try ImagingSamples.readPng(Pictures.toDisplayable(file)), try JpegXrImage.decode(file).argb)
    }
}
