import Foundation

/// BC6: light values with 16 bits. They are turned into the colors of a normal picture, brighter parts than white become white.
struct Bc6Decoder: BlockDecoder {
    /// One of the 14 ways to store the four colors w, x, y and z.
    private struct Mode {
        /// Length of the first color, 0 for a mode that does not exist.
        var colorBits = 0
        /// Length of the other colors for red, green and blue.
        var otherBits = UnsafeBufferPointer<Int32>(start: nil, count: 0)
        /// True when the other colors are the difference to the first one.
        var isDifference = false
        /// Where the bits of the block belong. Each number has the color (0 to 11, three for each of w, x, y and z) times 16 and the number of the bit.
        var order = UnsafeBufferPointer<UInt8>(start: nil, count: 0)
        /// Only the modes with two pairs of colors use y and z.
        var hasTwoParts = false

        init() {}

        /// - Parameter order: The name of a color and its bits: "gx0-4" are the bits 0 to 4 of green in x, "rw11-10" the bits 11 and 10 of red in w.
        init(_ colorBits: Int, _ otherBits: [Int32], _ isDifference: Bool, _ order: String) {
            self.colorBits = colorBits
            self.otherBits = permanentTable(otherBits)
            self.isDifference = isDifference
            var places: [UInt8] = []
            for part in order.components(separatedBy: " ") {
                let signs = part.utf8Bytes
                let target = "rgb".utf8Bytes.firstIndex(of: signs[0])! + 3 * "wxyz".utf8Bytes.firstIndex(of: signs[1])!
                let ends = signs[2...].split(separator: 45).map { Int(String(decoding: $0, as: UTF8.self))! }
                let step = ends[0] <= ends[ends.count - 1] ? 1 : -1
                for bit in stride(from: ends[0], through: ends[ends.count - 1], by: step) { places.append(UInt8(target * 16 + bit)) }
            }
            self.order = permanentTable(places)
            hasTwoParts = places.contains { $0 / 16 >= 6 }
        }
    }

    private let isSigned: Bool
    private let modes = Self.modes
    private let brightness = Self.brightness
    private let weights = BlockTables.weights
    private let twoParts = BlockTables.twoParts
    private let twoAnchors = BlockTables.twoAnchors

    init(isSigned: Bool) { self.isSigned = isSigned }

    func decode(_ block: UnsafePointer<UInt8>, _ pixels: UnsafeMutablePointer<UInt32>) {
        // The first two modes have two bits, all others five.
        let start = Int(block[0])
        let mode = modes[start & 2 == 0 ? start & 1 : start & 31]
        if mode.colorBits == 0 {
            for i in 0..<16 { pixels[i] = damagedBlock }
            return
        }
        var bits = BlockBits(block)
        _ = bits.read(start & 2 == 0 ? 2 : 5)
        withUnsafeTemporaryAllocation(of: Int32.self, capacity: 12) { ends in
            for i in 0..<12 { ends[i] = 0 }
            for place in mode.order { ends[Int(place >> 4)] |= Int32(truncatingIfNeeded: bits.read(1)) &<< Int32(place & 15) }
            let partition = mode.hasTwoParts ? Int(bits.read(5)) : 0
            prepareEnds(mode, ends)

            let size = mode.hasTwoParts ? 3 : 4
            let pattern = mode.hasTwoParts ? twoParts[partition] : 0
            let second = mode.hasTwoParts ? Int(twoAnchors[partition]) : 0
            for i in 0..<16 {
                let weight = Int32(weights[1 << size + Int(bits.read(i == 0 || i == second ? size - 1 : size))])
                let at = Int(pattern &>> UInt32(i) & 1) * 6
                pixels[i] = 0xFF00_0000 | colorOf(ends, at, weight) << 16 | colorOf(ends, at + 1, weight) << 8 | colorOf(ends, at + 2, weight)
            }
        }
    }

    @inline(__always)
    private func prepareEnds(_ mode: Mode, _ ends: UnsafeMutableBufferPointer<Int32>) {
        let size = Int32(truncatingIfNeeded: mode.colorBits)
        let mask: Int32 = 1 &<< size &- 1
        for i in 0..<12 {
            let channel = i % 3
            if i < 3 {
                if isSigned { ends[i] = extend(ends[i], size) }
                continue
            }
            if mode.isDifference {
                ends[i] = (ends[channel] &+ extend(ends[i], mode.otherBits[channel])) & mask
                if isSigned { ends[i] = extend(ends[i], size) }
            } else if isSigned {
                ends[i] = extend(ends[i], mode.otherBits[channel])
            }
        }
        for i in 0..<12 { ends[i] = isSigned ? scaleSigned(ends[i], size) : scale(ends[i], size) }
    }

    /// Copies the sign of a short number into all higher bits.
    @inline(__always)
    private func extend(_ value: Int32, _ size: Int32) -> Int32 { (value &<< (32 &- size)) &>> (32 &- size) }

    /// Spreads a number over the full range of 16 bits.
    @inline(__always)
    private func scale(_ value: Int32, _ size: Int32) -> Int32 {
        if size >= 15 || value == 0 { return value }
        return value == 1 &<< size &- 1 ? 0xFFFF : (value &<< 15 &+ 0x4000) &>> (size &- 1)
    }

    @inline(__always)
    private func scaleSigned(_ value: Int32, _ size: Int32) -> Int32 {
        if size >= 16 || value == 0 { return value }
        let positive = value < 0 ? 0 &- value : value
        let scaled = positive >= 1 &<< (size &- 1) &- 1 ? 0x7FFF : (positive &<< 15 &+ 0x4000) &>> (size &- 1)
        return value < 0 ? 0 &- scaled : scaled
    }

    @inline(__always)
    private func colorOf(_ ends: UnsafeMutableBufferPointer<Int32>, _ at: Int, _ weight: Int32) -> UInt32 {
        let value = (ends[at] &* (64 &- weight) &+ ends[at + 3] &* weight &+ 32) &>> 6
        // Negative light is black.
        let half = (value &* 31) &>> (isSigned ? 5 : 6)
        return half <= 0 ? 0 : half >= 0x3C01 ? 255 : UInt32(brightness[Int(half)])
    }

    /// The color for each number from 0 to 1 in the format with 16 bits (5 bits exponent, 10 bits value).
    private static let brightness: UnsafeBufferPointer<UInt8> = {
        let gamma: Float = 1 / 2.2
        var colors = [UInt8](repeating: 0, count: 0x3C01)
        for half in colors.indices {
            let exponent = half >> 10
            var light = Float(half & 0x3FF)
            if exponent == 0 { light /= 16777216 } else { light = Float(sign: .plus, exponent: exponent - 25, significand: light + 1024) }
            let color: Float = 255 * Float(pow(Double(light), Double(gamma)))
            colors[half] = UInt8(color.rounded(.toNearestOrEven))
        }
        return permanentTable(colors)
    }()

    private static let modes: UnsafeBufferPointer<Mode> = {
        var modes = [Mode](repeating: Mode(), count: 32)
        let end = "gz4 gy0-3 gx0-4 bz0 gz0-3 bx0-4 bz1 by0-3 ry0-4 bz2 rz0-4 bz3"
        modes[0x00] = Mode(10, [5, 5, 5], true, "gy4 by4 bz4 rw0-9 gw0-9 bw0-9 rx0-4 " + end)
        modes[0x01] = Mode(
            7, [6, 6, 6], true,
            "gy5 gz4-5 rw0-6 bz0-1 by4 gw0-6 by5 bz2 gy4 bw0-6 bz3 bz5 bz4 rx0-5 gy0-3 gx0-5 gz0-3 bx0-5 by0-3 ry0-5 rz0-5"
        )
        modes[0x02] = Mode(11, [5, 4, 4], true, "rw0-9 gw0-9 bw0-9 rx0-4 rw10 gy0-3 gx0-3 gw10 bz0 gz0-3 bx0-3 bw10 bz1 by0-3 ry0-4 bz2 rz0-4 bz3")
        modes[0x06] = Mode(11, [4, 5, 4], true, "rw0-9 gw0-9 bw0-9 rx0-3 rw10 gz4 gy0-3 gx0-4 gw10 gz0-3 bx0-3 bw10 bz1 by0-3 ry0-3 bz0 bz2 rz0-3 gy4 bz3")
        modes[0x0A] = Mode(11, [4, 4, 5], true, "rw0-9 gw0-9 bw0-9 rx0-3 rw10 by4 gy0-3 gx0-3 gw10 bz0 gz0-3 bx0-4 bw10 by0-3 ry0-3 bz1-2 rz0-3 bz4 bz3")
        modes[0x0E] = Mode(9, [5, 5, 5], true, "rw0-8 by4 gw0-8 gy4 bw0-8 bz4 rx0-4 " + end)
        modes[0x12] = Mode(8, [6, 5, 5], true, "rw0-7 gz4 by4 gw0-7 bz2 gy4 bw0-7 bz3-4 rx0-5 gy0-3 gx0-4 bz0 gz0-3 bx0-4 bz1 by0-3 ry0-5 rz0-5")
        modes[0x16] = Mode(8, [5, 6, 5], true, "rw0-7 bz0 by4 gw0-7 gy5 gy4 bw0-7 gz5 bz4 rx0-4 gz4 gy0-3 gx0-5 gz0-3 bx0-4 bz1 by0-3 ry0-4 bz2 rz0-4 bz3")
        modes[0x1A] = Mode(8, [5, 5, 6], true, "rw0-7 bz1 by4 gw0-7 by5 gy4 bw0-7 bz5 bz4 rx0-4 gz4 gy0-3 gx0-4 bz0 gz0-3 bx0-5 by0-3 ry0-4 bz2 rz0-4 bz3")
        modes[0x1E] = Mode(
            6, [6, 6, 6], false,
            "rw0-5 gz4 bz0-1 by4 gw0-5 gy5 by5 bz2 gy4 bw0-5 gz5 bz3 bz5 bz4 rx0-5 gy0-3 gx0-5 gz0-3 bx0-5 by0-3 ry0-5 rz0-5"
        )
        modes[0x03] = Mode(10, [10, 10, 10], false, "rw0-9 gw0-9 bw0-9 rx0-9 gx0-9 bx0-9")
        modes[0x07] = Mode(11, [9, 9, 9], true, "rw0-9 gw0-9 bw0-9 rx0-8 rw10 gx0-8 gw10 bx0-8 bw10")
        modes[0x0B] = Mode(12, [8, 8, 8], true, "rw0-9 gw0-9 bw0-9 rx0-7 rw11-10 gx0-7 gw11-10 bx0-7 bw11-10")
        modes[0x0F] = Mode(16, [4, 4, 4], true, "rw0-9 gw0-9 bw0-9 rx0-3 rw15-10 gx0-3 gw15-10 bx0-3 bw15-10")
        return permanentTable(modes)
    }()
}
