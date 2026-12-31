// Part of LibAtrac9 by Alex Barney (MIT License, see Atrac9Decoder.swift), https://github.com/Thealexbarney/LibAtrac9
import Foundation

/// Turns the frequencies of a frame into samples. Neighbouring frames overlap, so it keeps one half of the last result.
final class Atrac9Mdct {
    private static let maxBits = 8

    /// Cosine and sine of the angles for each size.
    private static let angles: [UnsafePointer<SIMD2<Double>>] = (0...maxBits).map { bits in
        Atrac9Tables.table((0..<1 << bits).map { index in
            let angle = Double.pi * Double(4 * index + 1) / Double(4 << bits)
            return SIMD2(cos(angle), sin(angle))
        })
    }

    /// Where the result of the butterflies has each number.
    private static let orders: [UnsafePointer<Int>] = (0...maxBits).map { bits in Atrac9Tables.table((0..<1 << bits).map { reversed($0 ^ $0 / 2, bits) }) }

    private static let windows: [UnsafePointer<Double>] = (0...maxBits).map { bits in
        let size = 1 << bits
        let rise = (0..<size).map { (sin(((Double($0) + 0.5) / Double(size) - 0.5) * Double.pi) + 1) * 0.5 }
        return Atrac9Tables.table((0..<size).map { rise[$0] / (rise[size - 1 - $0] * rise[size - 1 - $0] + rise[$0] * rise[$0]) })
    }

    /// The lowest bits of a number in the opposite order.
    private static func reversed(_ value: Int, _ bits: Int) -> Int { (0..<bits).reduce(0) { $0 << 1 | value >> $1 & 1 } }

    private let bits: Int
    private let size: Int
    private let window: UnsafePointer<Double>
    private let previous: UnsafeMutablePointer<Double>
    private let transformed: UnsafeMutablePointer<Double>
    private let work: UnsafeMutablePointer<SIMD2<Double>>

    /// - Parameter bits: Samples of a frame as power of two.
    init(_ bits: Int) {
        self.bits = bits
        size = 1 << bits
        window = Self.windows[bits]
        previous = .allocate(capacity: size)
        transformed = .allocate(capacity: size)
        work = .allocate(capacity: size / 2)
        previous.initialize(repeating: 0, count: size)
        transformed.initialize(repeating: 0, count: size)
        work.initialize(repeating: .zero, count: size / 2)
    }

    deinit {
        previous.deallocate()
        transformed.deallocate()
        work.deallocate()
    }

    /// Forgets the last frame.
    func reset() { previous.update(repeating: 0, count: size) }

    func inverse(_ input: UnsafePointer<Double>, _ output: UnsafeMutablePointer<Double>) {
        transform(input)
        let window = window
        let previous = previous
        let transformed = transformed
        let size = size
        let half = size / 2
        for i in 0..<half {
            output[i] = window[i] * transformed[i &+ half] + previous[i]
            output[i &+ half] = window[i &+ half] * -transformed[size &- 1 &- i] - previous[i &+ half]
            previous[i] = window[size &- 1 &- i] * -transformed[half &- 1 &- i]
            previous[i &+ half] = window[half &- 1 &- i] * transformed[i]
        }
    }

    /// Turns a pair of numbers by an angle: x * cosine + y * sine and x * sine - y * cosine.
    @inline(__always) private static func turned(_ pair: SIMD2<Double>, _ angle: SIMD2<Double>) -> SIMD2<Double> {
        SIMD2(repeating: pair.x) * angle + SIMD2(pair.y, -pair.y) * SIMD2(angle.y, angle.x)
    }

    /// Discrete cosine transform of type 4.
    private func transform(_ input: UnsafePointer<Double>) {
        let work = work
        let size = size
        var angles = Self.angles[bits]
        for i in 0..<size / 2 { work[i] = Self.turned(SIMD2(input[i &* 2], input[size &- 1 &- i &* 2]), angles[i]) }
        for step in 0..<bits - 1 {
            let half = 1 << (bits - 2 - step)
            angles = Self.angles[bits - 2 - step]
            for block in 0..<1 << step {
                let front = work + block * half * 2
                let back = front + half
                for i in 0..<half {
                    let (a, b) = (front[i], back[i])
                    front[i] = a + b
                    back[i] = Self.turned(a - b, angles[i])
                }
            }
        }
        let order = Self.orders[bits]
        let transformed = transformed
        work.withMemoryRebound(to: Double.self, capacity: size) { numbers in for i in 0..<size { transformed[i] = numbers[order[i]] } }
    }
}
