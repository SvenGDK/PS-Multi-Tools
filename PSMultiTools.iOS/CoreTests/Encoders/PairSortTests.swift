import XCTest
@testable import Core

/// The expected orders come from Array.Sort of the .NET runtime.
final class PairSortTests: XCTestCase {
    func testEqualNumbersHaveTheSameOrderAsInTheDesktopProgram() {
        let expected = [
            1: "6e340b9cffb37a98", 2: "47dc540c94ceb704", 3: "ae4b3280e56e2faf", 4: "1666d9845b241586", 16: "11c205f0ce6700e6", 17: "b371f46268898fa6",
            40: "f52cfe127c859b05", 64: "991e8e5a965df2a9", 200: "d862e89fb0683c5b", 255: "9a7f6a637a9f3f6f",
        ]
        for (count, hash) in expected {
            var state = UInt64(count)
            func next(_ limit: Int) -> Int {
                state &+= 0x9E37_79B9_7F4A_7C15
                var z = state
                z = (z ^ z >> 30) &* 0xBF58_476D_1CE4_E5B9
                z = (z ^ z >> 27) &* 0x94D0_49BB_1331_11EB
                return Int((z ^ z >> 31) >> 33) % limit
            }
            check((0..<count).map { _ in Float(next(count / 3 + 2)) * 0.5 }, hash)
        }
    }

    /// The parts get very uneven with these numbers, so a heap has to sort the last one.
    func testUnevenPartsAreSortedInAnotherWay() {
        var keys = [Float](repeating: 128, count: 128)
        keys[0] = 0
        for i in stride(from: 2, through: 28, by: 2) { keys[i] = Float(i + 3) }
        keys[63] = 3
        for i in 1...15 { keys[63 + i] = Float(2 * i) }
        keys[127] = 1
        check(keys, "ab77be7e9e83dfb2")
    }

    private func check(_ keys: [Float], _ hash: String, line: UInt = #line) {
        var sorted = keys
        var values = keys.indices.map { UInt8($0) }
        sorted.withUnsafeMutableBufferPointer { keys in values.withUnsafeMutableBufferPointer { PairSort.sort(keys.baseAddress!, $0.baseAddress!, keys.count) } }
        XCTAssertEqual(sorted, keys.sorted(), line: line)
        XCTAssertEqual(values.map { keys[Int($0)] }, sorted, line: line)
        XCTAssertEqual(String(sha256(values).toHex().lowercased().prefix(16)), hash, "\(keys.count) numbers", line: line)
    }
}
