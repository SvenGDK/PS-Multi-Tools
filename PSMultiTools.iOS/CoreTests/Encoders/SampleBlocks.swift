import Foundation

/// Blocks with generated content. The programs that made the expected values have the same functions.
enum SampleBlocks {
    private struct Numbers {
        var state: UInt64

        /// 0 up to `limit` - 1.
        mutating func next(_ limit: Int) -> Int {
            state &+= 0x9E37_79B9_7F4A_7C15
            var z = state
            z = (z ^ z >> 30) &* 0xBF58_476D_1CE4_E5B9
            z = (z ^ z >> 27) &* 0x94D0_49BB_1331_11EB
            return Int((z ^ z >> 31) >> 33) % limit
        }
    }

    /// Runs, repeated parts, numbers, words and noise one after the other.
    static func mixed(_ count: Int, seed: UInt64) -> [UInt8] {
        var numbers = Numbers(state: seed)
        let words = Array("the quick brown fox jumps over a lazy dog and ".utf8)
        var data = [UInt8](repeating: 0, count: count)
        let symbols = [2, 20, 100, 256][numbers.next(4)]
        var at = 0
        while at < count {
            let length = min(count - at, 1 + numbers.next(numbers.next(2) == 0 ? 400 : 20000))
            let kind = numbers.next(6)
            let first = numbers.next(256)
            let step = 1 + numbers.next(8)
            let distance = 1 + numbers.next(at + 1)
            for i in 0..<length {
                let value: Int
                switch kind {
                case 0: value = first % symbols
                case 1 where distance <= at: value = Int(data[at + i - distance])
                case 2: value = first + i / step * (i % step)
                case 3: value = min(numbers.next(symbols), numbers.next(symbols)) / 2
                case 4: value = Int(words[(i + numbers.next(20) / 19) % words.count])
                default: value = numbers.next(symbols)
                }
                data[at + i] = UInt8(truncatingIfNeeded: value)
            }
            at += length
        }
        return data
    }

    /// One kind of data.
    static func make(_ kind: String, _ count: Int, seed: UInt64) -> [UInt8] {
        var numbers = Numbers(state: seed)
        var data: [UInt8] = []
        data.reserveCapacity(count + 64)
        func add(_ value: Int, _ size: Int) { for k in 0..<size { data.append(UInt8(truncatingIfNeeded: value >> (8 * k))) } }
        var x = 0
        var y = 0
        var i = 0
        while data.count < count {
            switch kind {
            case "text":
                let n = numbers.next(400)
                data += Array(words[(n * n + n / 9) % 16].utf8)
                data += Array((n % 13 == 0 ? " \(numbers.next(1000)).\n" : n % 5 == 0 ? ", " : " ").utf8)
            case "records":
                // A number that rises, a few flags and a small number.
                add(i * 7 + numbers.next(3), 4)
                add(numbers.next(4) << 8 | Int(seed), 4)
                add(i / 50 * 3 + numbers.next(2), 4)
            case "sound":
                // Two channels with 16 bits.
                x += numbers.next(801) - 400 - x / 64
                y += numbers.next(301) - 150 - y / 32
                add(x, 2)
                add(y, 2)
            case "picture":
                // Rows of 256 pixels with soft colors.
                let row = i / 256
                let column = i % 256
                add(row + column / 2 + numbers.next(2), 1)
                add(row * 2 - column / 3, 1)
                add(column + numbers.next(3), 1)
                add(255, 1)
            default:
                // Nearly random, with a few values less.
                add(numbers.next(200) + numbers.next(2), 1)
            }
            i += 1
        }
        return Array(data[0..<count])
    }

    private static let words = [
        "block", "image", "folder", "table", "key", "number", "package", "sector", "console", "entry", "place", "size", "file", "name", "value", "list",
    ]
}
