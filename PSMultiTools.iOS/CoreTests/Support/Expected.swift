import XCTest
@testable import Core

/// Foundation has a class with this name, too.
typealias Operation = Core.Operation

/// Values and files that the C# code of the desktop program has created. The tests of the Android app use the same ones.
enum Expected {
    static let folder: String = ProcessInfo.processInfo.environment["PSMT_TEST_FILES"]
        ?? URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("../../../PSMultiTools.Android/core/src/test/resources").standardized.path

    static func has(_ name: String) -> Bool { FileManager.default.fileExists(atPath: folder + "/" + name) }

    static func bytes(_ name: String) throws -> [UInt8] { [UInt8](try Data(contentsOf: URL(fileURLWithPath: folder + "/" + name))) }

    /// Long texts are packed, so the tests stay small.
    static func text(_ name: String) throws -> String {
        String(decoding: has(name) ? try bytes(name) : try Zlib.gunzip(bytes(name + ".gz")), as: UTF8.self)
    }

    static func read(_ name: String) throws -> Json { try JsonText.parse(text(name)) }
}

/// Short forms for expected values that have to exist.
extension Json {
    func at(_ name: String) throws -> Json { try XCTUnwrap(self[name], "The value \(name) does not exist.") }

    var items: [Json] { list ?? [] }

    var string: String { asText ?? "" }

    var int: Int { asInt ?? 0 }

    var strings: [String] { items.map(\.string) }

    func textAt(_ name: String) -> String? { self[name]?.asText }
}

/// Inputs and results of the desktop program from a file with one value per line: a name, a tab and a text with escaped line breaks.
final class TestValues {
    private let values: [String: String]

    init(_ file: String) throws {
        var values: [String: String] = [:]
        for line in String(decoding: try Expected.bytes(file), as: UTF8.self).components(separatedBy: "\n") where !line.isEmpty {
            values[line.substringBefore("\t")] = Self.unescape(line.substringAfter("\t"))
        }
        self.values = values
    }

    subscript(_ name: String) -> String {
        guard let value = values[name] else {
            XCTFail("The value \(name) does not exist.")
            return ""
        }
        return value
    }

    func lines(_ name: String) -> [String] { self[name].components(separatedBy: "\n") }

    /// The numbers of the texts name.0.in, name.1.in and so on.
    func samples(_ name: String) -> [Int] {
        var all: [Int] = []
        while values["\(name).\(all.count).in"] != nil { all.append(all.count) }
        return all
    }

    /// Compares all samples of a group with what the function makes of them. An error counts as "error: " and its message.
    func compare(_ name: String, file: StaticString = #filePath, line: UInt = #line, _ work: (String) throws -> String) {
        let samples = samples(name)
        XCTAssertFalse(samples.isEmpty, "There are no samples for \(name).", file: file, line: line)
        for i in samples { XCTAssertEqual(Self.result { try work(self["\(name).\(i).in"]) }, self["\(name).\(i).out"], "\(name).\(i)", file: file, line: line) }
    }

    /// The result, or the message of the error for the user.
    static func result(_ work: () throws -> String) -> String {
        do {
            return try work()
        } catch let error as UserException {
            return "error: " + error.message
        } catch {
            return "unexpected: \(error)"
        }
    }

    private static let code = Pattern("\\\\(u[0-9A-F]{4}|.)")

    /// Two codes can stand for one character, so the text is put together from its UTF-16 units.
    private static func unescape(_ text: String) -> String {
        let units = Array(text.utf16)
        var result: [UInt16] = []
        var i = 0
        while i < units.count {
            if units[i] != 92 || i + 1 == units.count {
                result.append(units[i])
                i += 1
                continue
            }
            switch units[i + 1] {
            case 110: result.append(10)
            case 114: result.append(13)
            case 116: result.append(9)
            case 117:
                result.append(UInt16(String(decoding: units[(i + 2)..<(i + 6)], as: UTF16.self), radix: 16)!)
                i += 4
            default: result.append(units[i + 1])
            }
            i += 2
        }
        return String(decoding: result, as: UTF16.self)
    }
}

extension XCTestCase {
    /// A new folder that the test removes at its end.
    func temporaryFolder() throws -> DiskFolder {
        let path = NSTemporaryDirectory() + "psmt-" + UUID().uuidString
        try FileManager.default.createDirectory(atPath: path, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(atPath: path) }
        return DiskFolder(path)
    }

    /// Expects an error for the user and returns its message.
    @discardableResult
    func userMessage<R>(file: StaticString = #filePath, line: UInt = #line, _ work: () throws -> R) -> String {
        do {
            _ = try work()
            XCTFail("An error was expected.", file: file, line: line)
        } catch let error as UserException {
            return error.message
        } catch {
            XCTFail("An error for the user was expected, not \(error).", file: file, line: line)
        }
        return ""
    }

    /// Expects an error of a type.
    func assertThrows<E: Error, R>(_ type: E.Type, file: StaticString = #filePath, line: UInt = #line, _ work: () throws -> R) {
        do {
            _ = try work()
            XCTFail("\(type) was expected.", file: file, line: line)
        } catch {
            XCTAssertTrue(error is E, "\(type) was expected, not \(error).", file: file, line: line)
        }
    }
}

/// Bytes that look random but are the same in every run.
func noise(_ count: Int, seed: UInt64 = 1) -> [UInt8] {
    var state = seed &* 0x9E37_79B9_7F4A_7C15 | 1
    return (0..<count).map { _ in
        state ^= state << 13
        state ^= state >> 7
        state ^= state << 17
        return UInt8(truncatingIfNeeded: state >> 24)
    }
}

/// Java's java.util.Random, because some expected values were made with it.
struct JavaRandom {
    private var seed: Int64

    init(_ seed: Int64) { self.seed = (seed ^ 0x5DEECE66D) & ((1 << 48) - 1) }

    mutating func next(_ bits: Int) -> Int32 {
        seed = (seed &* 0x5DEECE66D &+ 0xB) & ((1 << 48) - 1)
        return Int32(truncatingIfNeeded: seed >> (48 - Int64(bits)))
    }

    mutating func nextInt() -> Int { Int(next(32)) }

    /// 0 up to `bound` - 1.
    mutating func nextInt(_ bound: Int) -> Int {
        let bound = Int32(bound)
        if bound & -bound == bound { return Int((Int64(bound) &* Int64(next(31))) >> 31) }
        while true {
            let bits = next(31)
            let value = bits % bound
            if bits &- value &+ (bound - 1) >= 0 { return Int(value) }
        }
    }

    mutating func nextLong() -> Int { Int(truncatingIfNeeded: Int64(next(32)) << 32 &+ Int64(next(32))) }

    mutating func nextDouble() -> Double { Double(Int64(next(26)) << 27 + Int64(next(27))) * 0x1.0p-53 }

    mutating func nextBytes(_ count: Int) -> [UInt8] {
        var result: [UInt8] = []
        while result.count < count {
            var value = next(32)
            for _ in 0..<min(4, count - result.count) {
                result.append(UInt8(truncatingIfNeeded: value))
                value >>= 8
            }
        }
        return result
    }
}
