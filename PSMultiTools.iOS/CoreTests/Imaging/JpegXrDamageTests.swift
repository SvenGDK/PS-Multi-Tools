import XCTest
@testable import Core

/// Every damaged file has to end quickly with a picture or a ``FormatException``. An index outside of the memory would end the tests without optimization at once.
final class JpegXrDamageTests: XCTestCase {
    /// The smallest files with all kinds of storage, and one that is decoded by several threads.
    private func files() throws -> [(name: String, data: [UInt8])] { try JpegXrSamples.load().files.filter { $0.data.count < 3000 || $0.name == "tiles-48bppRGB.jxr" } }

    /// True when the result is a picture.
    @discardableResult
    private func attempt(_ name: String, _ file: [UInt8], minSize: Int = 0) -> Bool {
        let size = check(name) { try JpegXrImage.sizeOf(file) }
        guard let picture = check(name, { try JpegXrImage.decode(file, minSize: minSize) }) else { return false }
        if minSize == 0 { XCTAssertEqual(size, PictureSize(width: picture.width, height: picture.height), name) }
        return true
    }

    private func check<T>(_ name: String, _ action: () throws -> T) -> T? {
        do {
            return try action()
        } catch let error as FormatException {
            XCTAssertFalse(error.message.isEmpty, name)
        } catch {
            XCTFail("\(name): \(error)")
        }
        return nil
    }

    func testRefusesFilesThatAreCutOff() throws {
        for (name, file) in try files() {
            for length in stride(from: 0, to: file.count, by: 1 + file.count / 40) { attempt("\(name) \(length)", file.part(0, length)) }
            // Without the second half there is no picture.
            XCTAssertFalse(attempt(name, file.part(0, file.count / 2)), name)
        }
    }

    func testSurvivesChangedBytes() throws {
        var random = JavaRandom(4711)
        var pictures = 0
        var cases = 0
        for (name, file) in try files() {
            let start = file.indexOf("WMPHOTO".latin1)
            for round in 0..<60 {
                var bad = file
                for _ in 0..<1 + random.nextInt(3) {
                    // Changes in the header do the most harm.
                    let place = switch random.nextInt(3) {
                    case 0: random.nextInt(start)
                    case 1: min(file.count - 1, start + 8 + random.nextInt(60))
                    default: random.nextInt(file.count)
                    }
                    bad[place] = switch random.nextInt(3) {
                    case 0: bad[place] ^ 1 << UInt8(random.nextInt(8))
                    case 1: UInt8(random.nextInt(256))
                    default: random.nextInt(2) == 0 ? 0 : 255
                    }
                }
                cases += 1
                if attempt("\(name) \(round)", bad, minSize: round % 4 == 0 ? 1 + random.nextInt(30) : 0) { pictures += 1 }
            }
        }
        XCTAssertGreaterThan(cases, 4000)
        XCTAssertTrue((cases / 10...cases * 9 / 10).contains(pictures), "\(pictures) of \(cases)")
    }

    func testRefusesAbsurdSizesAtOnce() throws {
        let file = try JpegXrSamples.load().file("gradient")
        let size = file.indexOf("WMPHOTO".latin1) + 12
        let start = uptime
        for width in [0, 15, 16, 255, 4095, 32767, 65535] {
            for height in [0, 16, 4095, 65535] {
                // The size follows the signature, the version and three bytes with settings. Small pictures have 16 bits for each number.
                var bad = file
                bad.putU16be(size, width)
                bad.putU16be(size + 2, height)
                let isPicture = attempt("\(width) \(height)", bad)
                if width > 255 && height > 4000 { XCTAssertFalse(isPicture, "\(width) \(height)") }
            }
        }
        XCTAssertLessThan(uptime - start, 20_000)
    }
}
