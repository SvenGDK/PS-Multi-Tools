import XCTest
@testable import Core

/// Encodes generated pictures (BC7) and compares them with the ones of the C# library.
final class DdsEncoderTests: XCTestCase {
    func testPicturesAreTheSameAsThoseOfTheDesktopProgram() throws {
        let workers = Workers(threads: 4)
        defer { workers.close() }
        let lines = try Expected.text("builder/pictures.txt").components(separatedBy: "\n").filter { !$0.isEmpty && !$0.hasPrefix("#") }
        XCTAssertFalse(lines.isEmpty)
        for line in lines {
            let parts = line.components(separatedBy: " ")
            let picture = SamplePictures.make(parts[0], Int(parts[1])!, Int(parts[2])!, Int(parts[3])!)
            XCTAssertEqual(String(sha256(SamplePictures.bytesOf(picture)).toHex().lowercased().prefix(16)), parts[4], line)
            XCTAssertEqual(sha256(try DdsEncoder.encode(picture, workers, Operation())).toHex().lowercased(), parts[5], line)
        }
    }

    func testASoftPictureLooksTheSameAfterReadingItAgain() throws {
        for kind in ["soft", "smooth+"] {
            let picture = SamplePictures.make(kind, 64, 48, 3)
            let workers = Workers(threads: 1)
            defer { workers.close() }
            let again = try DdsImage.decode(DdsEncoder.encode(picture, workers, Operation()))
            XCTAssertEqual(again.width, 64)
            XCTAssertEqual(again.height, 48)
            let differences = zip(SamplePictures.bytesOf(picture), SamplePictures.bytesOf(again)).map { abs(Int($0) - Int($1)) }
            XCTAssertLessThanOrEqual(differences.max()!, 24, kind)
            XCTAssertLessThan(Double(differences.reduce(0, +)) / Double(differences.count), 3, kind)
        }
    }

    func testTheProgressEndsAtOne() throws {
        let workers = Workers(threads: 3)
        defer { workers.close() }
        var progress: [Double] = []
        _ = try DdsEncoder.encode(SamplePictures.make("lines", 40, 100, 1), workers, Operation()) { progress.append($0) }
        XCTAssertEqual(progress.count, 7)
        XCTAssertEqual(progress, progress.sorted())
        XCTAssertEqual(progress.last, 1)
    }

    func testACancelledJobEndsWithoutAPicture() {
        let workers = Workers(threads: 2)
        defer { workers.close() }
        let operation = Operation()
        assertThrows(CancellationException.self) {
            try DdsEncoder.encode(SamplePictures.make("noise", 256, 256, 1), workers, operation) { _ in operation.cancel() }
        }
    }
}
