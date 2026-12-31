import Foundation

/// Makes ordinary sRGB pixels of light, where 1 is white. A picture without anything brighter than white stays exactly as it is.
/// In HDR pictures a curve compresses the bright parts: dark and middle tones keep their brightness, and the sky or a lamp keeps its details and its color.
final class JpegXrTone {
    // Light of white in HDR pictures (BT.2408) and of the number 1 in scRGB pictures, in candela per square meter. The PQ curve ends at `mostNits`.
    private static let whiteNits = 203.0
    private static let scRgbNits = 80.0
    private static let mostNits = 10000.0

    /// A bit more than white is only noise of the compression.
    private static let almostWhite = 1.05
    private static let opaque: UInt32 = 0xFF00_0000

    // The tables have 512 steps for each power of two, the highest bits of a floating point number are the index.
    private static let mantissaBits: Int32 = 23
    private static let stepBits: Int32 = 14
    private static let darkestPower: Int32 = 13
    private static let darkestStep: Int32 = (127 - 13) << 9

    // The curve of SMPTE ST 2084 between light and the numbers from 0 to 1.
    private static let m1 = 2610 / 16384.0
    private static let m2 = 2523 / 4096.0 * 128
    private static let c1 = 3424 / 4096.0
    private static let c2 = 2413 / 4096.0 * 32
    private static let c3 = 2392 / 4096.0 * 32

    /// The numbers of sRGB pictures for each step of the light.
    private static let srgb: UnsafeBufferPointer<UInt8> = permanentTable((0..<darkestPower << (mantissaBits - stepBits)).map { step in
        let light = middleOf(darkestStep + step)
        let number = light <= 0.0031308 ? light * 12.92 : 1.055 * pow(light, 1 / 2.4) - 0.055
        return UInt8(number * 255 + 0.5)
    })

    /// What light has to be multiplied with before ``toPixel(_:_:_:)``.
    let scale: Float

    private let knee: Float
    private let firstStep: Int32

    /// The light after the curve for each step of the light before it, from the knee to the peak.
    private let curve: UnsafeMutableBufferPointer<Float>
    private let srgb = JpegXrTone.srgb

    private init(brightest: Double, scale: Double) {
        self.scale = Float(scale)
        let peak = min(brightest, Self.mostNits / Self.whiteNits)
        if peak <= Self.almostWhite {
            knee = 1
            firstStep = 0
            curve = .allocate(capacity: 0)
            return
        }
        // The curve of BT.2390: a straight line up to the knee, after it a bend that ends at white. It works with the numbers of the PQ curve, because the eye sees equal
        // steps there.
        let top = Self.toPq(peak * Self.whiteNits)
        let white = Self.toPq(Self.whiteNits) / top
        let start = 1.5 * white - 0.5
        let first = Self.stepOf(Float(Self.fromPq(start * top) / Self.whiteNits))
        firstStep = first
        knee = Float(bitPattern: UInt32(bitPattern: first << Self.stepBits))
        curve = .allocate(capacity: Int(Self.stepOf(Float(peak)) - first + 1))
        for i in curve.indices {
            let light = Self.middleOf(first + Int32(i))
            let place = Self.toPq(light * Self.whiteNits) / top
            let t = min(max((place - start) / (1 - start), 0), 1)
            let t2 = t * t
            let t3 = t2 * t
            let line = (2 * t3 - 3 * t2 + 1) * start + (t3 - 2 * t2 + t) * (1 - start)
            let bent = line + (3 * t2 - 2 * t3) * white
            curve.initializeElement(at: i, to: Float(place <= start ? light : Self.fromPq(bent * top) / Self.whiteNits))
        }
    }

    deinit { curve.deallocate() }

    /// For pictures with the PQ curve. The peak is the brightest light, 1 is white.
    static func forPq(_ peak: Double) -> JpegXrTone { JpegXrTone(brightest: peak, scale: 1) }

    /// For scRGB pictures. An ordinary picture ends at 1, there this is white. HDR pictures are made for a white of 203 candela, a number of about 2.5.
    /// Between both the brightest light becomes white.
    static func forScRgb(_ peak: Double) -> JpegXrTone {
        let white = peak <= almostWhite ? 1 : min(peak, whiteNits / scRgbNits)
        return JpegXrTone(brightest: peak / white, scale: 1 / white)
    }

    /// The light for each number of a picture with the PQ curve and 10 bits, 1 is white.
    static func pqTable() -> [Float] { (0..<1024).map { Float(fromPq(Double($0) / 1023) / whiteNits) } }

    /// A pixel of linear light with the colors of BT.709 as alpha, red, green and blue.
    @inline(__always)
    func toPixel(_ red: Float, _ green: Float, _ blue: Float) -> UInt32 {
        var r = red
        var g = green
        var b = blue
        let low = r < g ? (b < r ? b : r) : b < g ? b : g
        if low < 0 {
            // A color that sRGB does not have. It moves in the direction of gray until it fits, that keeps brightness and hue.
            let gray = Self.grayOf(r, g, b)
            if gray <= 0 { return Self.opaque }
            let part = gray / (gray - low)
            r = gray + (r - gray) * part
            g = gray + (g - gray) * part
            b = gray + (b - gray) * part
        }

        // All colors get the same factor, so the hue does not change.
        let high = r > g ? (b > r ? b : r) : b > g ? b : g
        if high > knee {
            let step = Int(Self.stepOf(high) - firstStep)
            let gain = (step >= 0 && step < curve.count ? curve[step] : 1) / high
            r *= gain
            g *= gain
            b *= gain
        }
        return Self.opaque | toSrgb(r) << 16 | toSrgb(g) << 8 | toSrgb(b)
    }

    /// The strongest color of a pixel. When sRGB does not have the color, it is the one after the change in ``toPixel(_:_:_:)``.
    static func strongestOf(_ r: Float, _ g: Float, _ b: Float) -> Float {
        let low = min(r, g, b)
        let high = max(r, g, b)
        if low >= 0 { return high }
        let gray = grayOf(r, g, b)
        return gray <= 0 ? 0 : gray + (high - gray) * (gray / (gray - low))
    }

    @inline(__always)
    private static func grayOf(_ r: Float, _ g: Float, _ b: Float) -> Float { 0.2126 * r + 0.7152 * g + 0.0722 * b }

    @inline(__always)
    private func toSrgb(_ light: Float) -> UInt32 {
        let step = Int(Self.stepOf(light) - Self.darkestStep)
        return step < 0 ? 0 : step >= srgb.count ? 255 : UInt32(srgb[step])
    }

    @inline(__always)
    private static func stepOf(_ light: Float) -> Int32 { Int32(bitPattern: light.bitPattern) >> stepBits }

    private static func middleOf(_ step: Int32) -> Double { Double(Float(bitPattern: UInt32(bitPattern: step << stepBits | 1 << (stepBits - 1)))) }

    private static func toPq(_ nits: Double) -> Double {
        let power = pow(nits / mostNits, m1)
        return pow((c1 + c2 * power) / (1 + c3 * power), m2)
    }

    private static func fromPq(_ number: Double) -> Double {
        let power = pow(number, 1 / m2)
        return mostNits * pow(max(power - c1, 0) / (c2 - c3 * power), 1 / m1)
    }
}

/// Counts how bright the pixels of a picture are and finds the brightest light that matters. A few very bright pixels do not count, they would make everything else
/// darker.
struct JpegXrPeak {
    // 64 steps for each power of two.
    private static let stepBits: Int32 = 17
    private static let firstStep: Int32 = (127 - 10) << 6
    private static let lastStep: Int32 = (127 + 17) << 6
    private static let ignoredPart = 0.0005

    private var counts = [Int](repeating: 0, count: Int(lastStep - firstStep))
    private var all = 0

    /// Adds the strongest color of a pixel.
    mutating func add(_ light: Float) {
        let step = Int(Int32(bitPattern: light.bitPattern) >> Self.stepBits - Self.firstStep)
        counts[min(max(step, 0), counts.count - 1)] += 1
        all += 1
    }

    func find() -> Double {
        var left = Int(Double(all) * Self.ignoredPart)
        var step = counts.count - 1
        while step > 0 && counts[step] <= left {
            left -= counts[step]
            step -= 1
        }
        return Double(Float(bitPattern: UInt32(bitPattern: (Self.firstStep + Int32(step)) << Self.stepBits)))
    }
}
