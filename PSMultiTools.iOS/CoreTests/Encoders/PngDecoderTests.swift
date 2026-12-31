import XCTest
@testable import Core

/// The packages of the other tests have pictures of all color types and depths.
final class PngDecoderTests: XCTestCase {
    func testDamagedPicturesEndWithAnErrorThatTheBuilderExpects() throws {
        var random = JavaRandom(5)
        for spec in ["33:21:soft:6:8:0", "33:21:soft:3:4:1", "33:21:soft:2:16:1", "33:21:soft:0:1:0"] {
            let file = SamplePng.make(spec, 1)
            XCTAssertEqual(try PngDecoder.decode(file).argb.count, 33 * 21)
            for round in 0..<400 {
                var copy = round % 4 == 0 ? file.part(0, random.nextInt(file.count)) : file
                if round % 4 != 0 {
                    for _ in 0..<(1 + random.nextInt(4)) { copy[random.nextInt(round % 2 == 0 ? copy.count : 60)] = UInt8(truncatingIfNeeded: random.nextInt()) }
                }
                do {
                    _ = try PngDecoder.decode(copy)
                } catch is FormatException {
                    // The expected answer.
                } catch is IOException {
                    // Also expected: the packed data is damaged.
                } catch {
                    XCTFail("\(spec) \(round): \(error)")
                }
            }
        }
    }

    func testAPictureThatNeedsMoreMemoryThanTheAppHasIsRefused() {
        var file = SamplePng.make("4:4:soft:6:8:0", 1)
        // Width and height are the first values behind the signature and the name of the header.
        for side: [UInt8] in [[0x00, 0x00, 0x7F, 0x7F], [0x7F, 0xFF, 0xFF, 0xFF]] {
            for i in [16, 20] { file.put(i, side) }
            XCTAssertEqual(userMessage { try PngDecoder.decode(file) }, "The PNG picture is too large.")
        }
    }

    /// No other data gets as small as one color everywhere.
    func testALargePictureWithOneColorIsRead() throws {
        let size = 1024
        var file: [UInt8] = [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]
        func addChunk(_ name: String, _ data: [UInt8]) {
            var head = bytes(4)
            head.putI32be(0, data.count)
            file += head + Array(name.utf8) + data + bytes(4)
        }
        var header = bytes(13)
        header.putI32be(0, size)
        header.putI32be(4, size)
        header[8] = 8
        header[9] = 6
        addChunk("IHDR", header)
        let packed = Zlib.pack(bytes(size * (size * 4 + 1)), level: 9)
        addChunk("IDAT", packed)
        addChunk("IEND", [])
        XCTAssertLessThan(packed.count, 5000)
        XCTAssertEqual(try PngDecoder.decode(file).argb, [UInt32](repeating: 0, count: size * size))

        // The same data does not fill a picture that has twice as many rows.
        file.putI32be(20, size * 2)
        XCTAssertEqual(userMessage { try PngDecoder.decode(file) }, "The PNG picture is not complete.")
    }

    /// The colors of the pixels as they are in the file.
    func testPicturesHaveTheColorsOfTheFile() throws {
        for size in ["33:21", "1:1", "8:9", "3:2"] {
            let parts = size.components(separatedBy: ":")
            for kind in ["soft", "noise+"] {
                let picture = SamplePictures.make(kind, Int(parts[0])!, Int(parts[1])!, 4)
                for interlace in 0...1 {
                    for depth in [8, 16] {
                        let again = try PngDecoder.decode(SamplePng.make("\(size):\(kind):6:\(depth):\(interlace)", 4))
                        XCTAssertEqual(again.argb, picture.argb, "\(size) \(kind) \(depth) \(interlace)")
                        let opaque = try PngDecoder.decode(SamplePng.make("\(size):\(kind):2:\(depth):\(interlace)", 4))
                        XCTAssertEqual(opaque.argb, picture.argb.map { $0 | 0xFF00_0000 }, "\(size) \(kind) \(depth) \(interlace) without alpha")
                    }
                }
            }
        }
    }
}
