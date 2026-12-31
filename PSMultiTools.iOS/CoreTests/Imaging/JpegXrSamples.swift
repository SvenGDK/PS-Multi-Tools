import XCTest
@testable import Core

/// Small files that Windows has written, with the results of the desktop program. Its numbers are the same as those of the decoder of Windows.
struct JpegXrSamples {
    /// What a file has to give. The checksum counts the pixels as red, green, blue and alpha.
    struct Result {
        let name: String
        let minSize: Int
        let width: Int
        let height: Int
        let checksum: String
    }

    /// The files in their order in the archive.
    let files: [(name: String, data: [UInt8])]
    let results: [Result]
    private let colors: [[String]]

    private static var loaded: JpegXrSamples?
    private static let lock = NSLock()

    /// All tests share the unpacked files.
    static func load() throws -> JpegXrSamples {
        lock.lock()
        defer { lock.unlock() }
        if let loaded { return loaded }
        let samples = try JpegXrSamples()
        loaded = samples
        return samples
    }

    private init() throws {
        let entries = try Self.unzip(Expected.bytes("jpegxr/files.zip"))
        func lines(_ name: String) throws -> [[String]] {
            let text = try XCTUnwrap(entries.first { $0.name == name }).data.text()
            return text.lines().filter { !$0.isEmpty }.map { $0.components(separatedBy: " ") }
        }
        files = entries.filter { $0.name.hasSuffix(".jxr") }
        results = try lines("expected.txt").map { Result(name: $0[0], minSize: Int($0[1])!, width: Int($0[2])!, height: Int($0[3])!, checksum: $0[4]) }
        colors = try lines("colors.txt")
    }

    /// Reads the files of a ZIP archive with the list at its end.
    private static func unzip(_ zip: [UInt8]) throws -> [(name: String, data: [UInt8])] {
        let end = zip.count - 22
        XCTAssertEqual(zip.u32le(end), 0x0605_4B50)
        var at = zip.u32le(end + 16)
        var entries: [(name: String, data: [UInt8])] = []
        for _ in 0..<zip.u16le(end + 10) {
            let packedSize = zip.u32le(at + 20)
            let size = zip.u32le(at + 24)
            let name = zip.text(at + 46, zip.u16le(at + 28))
            let local = zip.u32le(at + 42)
            let packed = zip.part(local + 30 + zip.u16le(local + 26) + zip.u16le(local + 28), packedSize)
            entries.append((name, zip.u16le(at + 10) == 0 ? packed : try Zlib.unpack(packed, size: size, raw: true)))
            at += 46 + zip.u16le(at + 28) + zip.u16le(at + 30) + zip.u16le(at + 32)
        }
        return entries
    }

    /// The light of each square with 16 x 16 pixels in the pictures with this name: red, green and blue of BT.709 in candela per square meter.
    func light(_ name: String) -> [[Double]] { colors.filter { $0[0] == name }.map { $0[1...3].map { Double($0)! } } }

    func file(_ name: String) throws -> [UInt8] { try XCTUnwrap(files.first { $0.name == name + ".jxr" }, name).data }

    static func checksum(_ picture: Picture) -> String {
        let crc = Crc32()
        crc.update(ImagingSamples.bytesOf(picture.argb))
        return hex(crc.value, digits: 8).lowercased()
    }

    /// Place of the value of a tag in the container.
    static func tag(_ file: [UInt8], _ number: Int) -> Int {
        let list = file.i32le(4)
        return (0..<file.u16le(list)).map { list + 2 + $0 * 12 }.first { file.u16le($0) == number }! + 8
    }

    /// The file with another value in a tag.
    static func withTag(_ file: [UInt8], _ number: Int, _ value: Int) -> [UInt8] {
        var file = file
        let place = tag(file, number)
        file.putU16le(place - 6, 4)
        file.putI32le(place, value)
        return file
    }

    static func utf16(_ text: String) -> [UInt8] { text.utf16.flatMap { [UInt8($0 >> 8), UInt8($0 & 255)] } }

    /// A color profile with a name, and with a curve or the numbers of the tag cicp.
    static func profile(_ name: String, curve: [Int] = [], codes: [UInt8]? = nil) -> [UInt8] {
        let letters = utf16(name)
        var text = bytes(28)
        text.put(0, "mluc".latin1)
        text.putI32be(8, 1)
        text.putI32be(12, 12)
        text.put(16, "enUS".latin1)
        text.putI32be(20, letters.count)
        text.putI32be(24, 28)
        text += letters
        var tone = bytes(12 + curve.count * 2)
        tone.put(0, "curv".latin1)
        tone.putI32be(8, curve.count)
        for (i, value) in curve.enumerated() { tone.putU16be(12 + i * 2, value) }

        var tags: [(name: String, data: [UInt8])] = [("desc", text), ("rTRC", tone), ("gTRC", tone), ("bTRC", tone)]
        if let codes { tags.append(("cicp", "cicp".latin1 + bytes(4) + codes)) }
        var head = bytes(128 + 4 + tags.count * 12)
        var data: [UInt8] = []
        head.put(12, "mntrRGB XYZ ".latin1)
        head.put(36, "acsp".latin1)
        head.putI32be(128, tags.count)
        for (i, tag) in tags.enumerated() {
            let entry = 132 + i * 12
            head.put(entry, tag.name.latin1)
            head.putI32be(entry + 4, head.count + data.count)
            head.putI32be(entry + 8, tag.data.count)
            data += tag.data
            while data.count % 4 != 0 { data.append(0) }
        }
        head.putI32be(0, head.count + data.count)
        return head + data
    }
}
