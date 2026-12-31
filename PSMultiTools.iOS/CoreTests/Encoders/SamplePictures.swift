@testable import Core

/// Pictures with generated content. The C# program that made the expected values has the same function.
enum SamplePictures {
    /// The kinds with "+" at the end have transparent pixels.
    static func make(_ kind: String, _ width: Int, _ height: Int, _ seed: Int) -> Picture {
        var state = UInt32(seed) &* 2_654_435_761 &+ 1
        func next() -> UInt32 {
            state ^= state << 13
            state ^= state >> 17
            state ^= state << 5
            return state
        }

        var pixels = [UInt32](repeating: 0, count: width * height)
        let steps = (0..<12).map { _ in next() >> 8 }
        var colors = [UInt32](repeating: 0, count: 4)
        let hasAlpha = kind.hasSuffix("+")
        let name = hasAlpha ? String(kind.dropLast()) : kind
        for y in 0..<height {
            for x in 0..<width {
                // Red is in the lowest byte.
                var color: UInt32 = 0
                switch name {
                case "noise": color = next()
                case "soft", "smooth":
                    for k in 0..<4 {
                        let steep = UInt32(x) &* (steps[k] % 700) &+ UInt32(y) &* (steps[k + 4] % 700) &+ steps[k + 8]
                        let wave = steep >> 6 & 511
                        var value = wave > 255 ? 511 - wave : wave
                        if name == "soft" { value = min(255, value + next() >> 29) }
                        color |= value << UInt32(8 * k)
                    }
                case "colors":
                    // Every block of 16 x 16 pixels has its own four colors.
                    if x % 16 == 0 {
                        for k in 0..<4 { colors[k] = steps[k] &* UInt32(x / 16 + 1) &* 40503 &+ steps[k + 4] &* UInt32(y / 16 + 1) &* 30011 }
                    }
                    color = colors[Int(next() >> 28 % (UInt32(x / 16 % 3) + 2))]
                case "lines": color = ((UInt32(x * 3 + y * 5) + next() >> 31) % 17 < 8 ? steps[0] : steps[1]) &* 257
                // Few colors with soft edges, like letters.
                case "text": color = ((x * 7 + y * 3) % 23 < 4 ? 255 : (x * 7 + y * 3) % 23 < 7 ? 128 : 16) * 0x0101_0101
                default: break
                }
                let alpha = hasAlpha ? color >> 24 : 255
                pixels[y * width + x] = alpha << 24 | (color & 255) << 16 | color & 0xFF00 | color >> 16 & 255
            }
        }
        return Picture(width: width, height: height, argb: pixels)
    }

    /// Red, green, blue and alpha of every pixel.
    static func bytesOf(_ picture: Picture) -> [UInt8] {
        picture.argb.flatMap { [UInt8(truncatingIfNeeded: $0 >> 16), UInt8(truncatingIfNeeded: $0 >> 8), UInt8(truncatingIfNeeded: $0), UInt8($0 >> 24)] }
    }
}
