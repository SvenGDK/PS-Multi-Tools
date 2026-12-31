import Foundation

/// Turns the numbers of a JPEG XR picture into upright pixels with 8 bits for each color. The lines come from several threads.
/// HDR pictures need two steps: the brightest light has to be known before the final colors can be calculated.
final class JpegXrPainter {
    private enum Kind {
        /// The numbers are sRGB colors.
        case numbers

        /// Inks: cyan, magenta, yellow and black.
        case inks

        /// The numbers follow the PQ curve, the colors are those of BT.2020.
        case pq

        /// The numbers are light (scRGB).
        case light
    }

    private static let colorMask: UInt32 = 0xFFFFFF
    private static let smallestNormal: UInt32 = 0x3880_0000
    private static let largestHalf: UInt32 = 0x7BFF
    private static let enoughPixels = 500_000
    private static let nearlyTransparent = 32

    private let header: JpegXrHeader
    private let lineWidth: Int
    private let isPremultiplied: Bool
    private let depth: JpegXrDepth
    private let hasColors: Bool
    private let kind: Kind

    /// Size of the upright picture.
    private let width: Int
    private let height: Int

    // The place of the first pixel, the distance to the next one in a line and the distance to the next line.
    private let start: Int
    private let step: Int
    private let lineStep: Int

    private let pixels: UnsafeMutableBufferPointer<UInt32>

    /// One for each pixel of the upright picture, nil when the picture has no transparency.
    private var alpha: UnsafeMutableBufferPointer<UInt8>?

    /// Three half floating point numbers for each pixel, nil when the picture does not store light.
    private let light: UnsafeMutableBufferPointer<UInt16>?

    /// - Parameters:
    ///   - lineWidth: Pixels in a line of the file, before the picture is turned.
    ///   - lineCount: Lines in the file, after the reduction.
    ///   - pixels: Memory for the finished picture. A complete picture fills all of it.
    init(header: JpegXrHeader, lineWidth: Int, lineCount: Int, orientation: Int, isPq: Bool, isPremultiplied: Bool, pixels: UnsafeMutableBufferPointer<UInt32>) {
        self.header = header
        self.lineWidth = lineWidth
        self.isPremultiplied = isPremultiplied
        self.pixels = pixels
        depth = header.depth
        // Pictures with other numbers of channels are gray, only the first one counts.
        hasColors = header.planes.channels > 2
        kind = Self.kindOf(header, isPq)

        let isTurned = orientation > 3
        let mirrorsX = orientation == 2 || orientation == 3 || orientation == 5 || orientation == 7
        let mirrorsY = orientation == 1 || orientation == 3 || orientation == 4 || orientation == 5
        width = isTurned ? lineCount : lineWidth
        height = isTurned ? lineWidth : lineCount
        let across = isTurned ? width : 1
        let down = isTurned ? 1 : width
        step = mirrorsX ? -across : across
        lineStep = mirrorsY ? -down : down
        start = (mirrorsX ? across * (lineWidth - 1) : 0) + (mirrorsY ? down * (lineCount - 1) : 0)
        alpha = header.alpha == nil ? nil : .allocate(capacity: pixels.count)
        light = kind == .light ? .allocate(capacity: pixels.count * 3) : nil
    }

    deinit {
        alpha?.deallocate()
        light?.deallocate()
    }

    private static func kindOf(_ header: JpegXrHeader, _ isPq: Bool) -> Kind {
        if header.colors == .cmyk && header.planes.channels == 4 { return .inks }
        if header.colors == .rgbe { return .light }
        return switch header.depth {
        case .half, .float, .signed16, .signed32: .light
        case .bit10, .bit16: isPq ? .pq : .numbers
        default: .numbers
        }
    }

    /// Reads the transparency from its own picture. This has to be done before the colors.
    func readAlpha(_ decoder: JpegXrDecoder, _ depth: JpegXrDepth, _ operation: Operation?) throws {
        let target = UnsafeMutableBufferPointer<UInt8>.allocate(capacity: pixels.count)
        alpha?.deallocate()
        alpha = target
        try decoder.decode({ y, lines, from in self.paintAlpha(target, y, lines[0], from, depth) }, operation)
    }

    /// Takes a line of the picture: one list for each color channel and one for the transparency when it is stored between them.
    func take(_ y: Int, _ lines: [JpegXrValues], _ from: Int) {
        if let alpha, header.alpha != nil { paintAlpha(alpha, y, lines[header.planes.channels], from, depth) }
        switch kind {
        case .inks: paintInks(y, lines, from)
        case .light: paintLight(y, lines, from)
        default: paintNumbers(y, lines, from)
        }
    }

    /// Calculates the final colors of HDR pictures and adds the transparency.
    func finish() -> PictureSize {
        if kind == .pq { finishPq() } else if let light { finishLight(light) }
        if let alpha { for i in pixels.indices { pixels[i] = pixels[i] & Self.colorMask | UInt32(alpha[i]) << 24 } }
        return PictureSize(width: width, height: height)
    }

    private func paintAlpha(_ target: UnsafeMutableBufferPointer<UInt8>, _ y: Int, _ line: JpegXrValues, _ from: Int, _ depth: JpegXrDepth) {
        toBytes(line, from, depth, JpegXrNumbers.highestOf(depth))
        var to = start + y * lineStep
        for x in from..<from + lineWidth {
            target[to] = UInt8(truncatingIfNeeded: line[x])
            to += step
        }
    }

    private func paintNumbers(_ y: Int, _ lines: [JpegXrValues], _ from: Int) {
        let r = lines[0]
        let g = hasColors ? lines[1] : r
        let b = hasColors ? lines[2] : r
        let highest = JpegXrNumbers.highestOf(depth)
        if isPremultiplied, let alpha { for line in hasColors ? [r, g, b] : [r] { divide(alpha, y, line, from, highest) } }

        let end = from + lineWidth
        var to = start + y * lineStep
        let step = step
        let pixels = pixels
        if kind == .pq {
            // Only 10 bits are real, the console fills up the rest. The order is the one that finishPq expects.
            let hasMoreBits = depth == .bit16
            for x in from..<end {
                let (red, green, blue) = hasMoreBits ? (toTenBits(r[x]), toTenBits(g[x]), toTenBits(b[x])) : (r[x], g[x], b[x])
                pixels[to] = UInt32(bitPattern: red | green << 10 | blue << 20)
                to += step
            }
            return
        }

        if hasColors {
            let outer = depth == .bit565 ? 31 : highest
            toBytes(r, from, depth, outer)
            toBytes(g, from, depth, highest)
            toBytes(b, from, depth, outer)
        } else {
            toBytes(r, from, depth, highest)
        }
        for x in from..<end {
            pixels[to] = ~Self.colorMask | UInt32(bitPattern: r[x] << 16 | g[x] << 8 | b[x])
            to += step
        }
    }

    @inline(__always)
    private func toTenBits(_ number: Int32) -> Int32 { (number &* 1023 &+ 32768) &>> 16 }

    private func paintInks(_ y: Int, _ lines: [JpegXrValues], _ from: Int) {
        for line in lines[0..<4] { toBytes(line, from, depth, JpegXrNumbers.highestOf(depth)) }
        let (cyan, magenta, yellow, black) = (lines[0], lines[1], lines[2], lines[3])
        var to = start + y * lineStep
        for x in from..<from + lineWidth {
            let paper = 255 - black[x]
            let r = ((255 - cyan[x]) * paper + 127) / 255
            let g = ((255 - magenta[x]) * paper + 127) / 255
            let b = ((255 - yellow[x]) * paper + 127) / 255
            pixels[to] = ~Self.colorMask | UInt32(bitPattern: r << 16 | g << 8 | b)
            to += step
        }
    }

    private func paintLight(_ y: Int, _ lines: [JpegXrValues], _ from: Int) {
        guard let light else { return }
        let r = lines[0]
        let g = hasColors ? lines[1] : r
        let b = hasColors ? lines[2] : r
        let alpha = isPremultiplied ? alpha : nil
        var to = start + y * lineStep
        for x in from..<from + lineWidth {
            let factor: Float = alpha.map { 255 / Float(max(1, $0[to])) } ?? 1
            light[to * 3] = Self.toHalf(lightOf(r[x]) * factor)
            light[to * 3 + 1] = Self.toHalf(lightOf(g[x]) * factor)
            light[to * 3 + 2] = Self.toHalf(lightOf(b[x]) * factor)
            to += step
        }
    }

    /// Colors that were multiplied with the transparency get their own value back.
    private func divide(_ alpha: UnsafeMutableBufferPointer<UInt8>, _ y: Int, _ line: JpegXrValues, _ from: Int, _ highest: Int32) {
        var to = start + y * lineStep
        for x in from..<from + lineWidth {
            let part = Int(alpha[to])
            line[x] = part == 0 ? 0 : Int32(truncatingIfNeeded: min(Int(highest), (Int(line[x]) * 255 + part / 2) / part))
            to += step
        }
    }

    /// Changes the numbers of a line to 0 to 255.
    private func toBytes(_ line: JpegXrValues, _ from: Int, _ depth: JpegXrDepth, _ highest: Int32) {
        let part = from..<from + lineWidth
        switch depth {
        case .bit8: return
        case .bit16: for x in part { line[x] = (line[x] &* 255 &+ 32895) &>> 16 }
        case .bit32: for x in part { line[x] = Int32(bitPattern: UInt32(bitPattern: line[x]) >> 24) }
        case .bit1, .bit5, .bit565, .bit10: for x in part { line[x] = (line[x] &* 255 &+ highest / 2) / highest }
        default:
            for x in part {
                let light = Self.lightOf(line[x], depth)
                // Numbers that are none become 0.
                line[x] = light > 0 ? Int32(min(light, 1) * 255 + 0.5) : 0
            }
        }
    }

    @inline(__always)
    private func lightOf(_ number: Int32) -> Float { header.colors == .rgbe ? Self.sharedLightOf(number) : Self.lightOf(number, depth) }

    /// The light for a number of a picture with floating point or fixed point numbers.
    @inline(__always)
    private static func lightOf(_ number: Int32, _ depth: JpegXrDepth) -> Float {
        switch depth {
        case .half: fromHalf(UInt16(truncatingIfNeeded: number))
        case .float: Float(bitPattern: UInt32(bitPattern: number))
        case .signed16: Float(number) * (1 / 8192)
        default: Float(number) * (1 / 16777216)
        }
    }

    /// The format RGBE: a mantissa of 8 bits, the numbers have the highest one only for the smallest exponent.
    private static func sharedLightOf(_ number: Int32) -> Float {
        if number <= 0 { return 0 }
        let exponent = Int(min(number >> 7, 255))
        if exponent <= 1 { return Float(sign: .plus, exponent: 1 - 136, significand: Float(number)) }
        return Float(sign: .plus, exponent: exponent - 136, significand: Float(number & 0x7F | 0x80))
    }

    @inline(__always)
    private static func fromHalf(_ number: UInt16) -> Float {
        let size = UInt32(number & 0x7FFF)
        let light: Float = size < 0x400 ? Float(size) * (1 / 16777216) : size >= 0x7C00 ? 65504 : Float(bitPattern: size << 13 + 0x3800_0000)
        return number & 0x8000 != 0 ? -light : light
    }

    @inline(__always)
    private static func toHalf(_ light: Float) -> UInt16 {
        let bits = light.bitPattern
        let size = bits & 0x7FFF_FFFF
        if size > 0x7F80_0000 { return 0 }
        let half = size < smallestNormal ? UInt32(Float(bitPattern: size) * 16777216 + 0.5) : min(largestHalf, (size - 0x3800_0000 + 0x1000) >> 13)
        return UInt16(truncatingIfNeeded: half | bits >> 16 & 0x8000)
    }

    /// Finds the brightest light with about half a million pixels. Nearly transparent ones do not count, their colors are not exact.
    private func findPeak(_ strongestOf: (Int) -> Float) -> Double {
        var peak = JpegXrPeak()
        let distance = max(1, Int((Double(width) * Double(height) / Double(Self.enoughPixels)).squareRoot()))
        for y in stride(from: 0, to: height, by: distance) {
            for i in stride(from: y * width, to: (y + 1) * width, by: distance) where alpha.map({ $0[i] >= Self.nearlyTransparent }) ?? true { peak.add(strongestOf(i)) }
        }
        return peak.find()
    }

    private func finishPq() {
        JpegXrTone.pqTable().withUnsafeBufferPointer { table in
            let pixels = pixels
            func colorOf(_ i: Int) -> (r: Float, g: Float, b: Float) {
                let number = Int(pixels[i])
                return Self.toOrdinary(table[number & 1023], table[number >> 10 & 1023], table[number >> 20])
            }
            let tone = JpegXrTone.forPq(findPeak {
                let (r, g, b) = colorOf($0)
                return JpegXrTone.strongestOf(r, g, b)
            })
            let width = width
            inParallel(height, pixels: pixels.count) { y in
                for i in y * width..<(y + 1) * width {
                    let (r, g, b) = colorOf(i)
                    pixels[i] = tone.toPixel(r, g, b)
                }
            }
        }
    }

    private func finishLight(_ light: UnsafeMutableBufferPointer<UInt16>) {
        let pixels = pixels
        let width = width
        func colorOf(_ i: Int) -> (r: Float, g: Float, b: Float) { (Self.fromHalf(light[i * 3]), Self.fromHalf(light[i * 3 + 1]), Self.fromHalf(light[i * 3 + 2])) }
        let tone = JpegXrTone.forScRgb(findPeak {
            let (r, g, b) = colorOf($0)
            return JpegXrTone.strongestOf(r, g, b)
        })
        let scale = tone.scale
        inParallel(height, pixels: pixels.count) { y in
            for i in y * width..<(y + 1) * width {
                let (r, g, b) = colorOf(i)
                pixels[i] = tone.toPixel(r * scale, g * scale, b * scale)
            }
        }
    }

    /// From the colors of BT.2020 to those of BT.709.
    @inline(__always)
    private static func toOrdinary(_ r: Float, _ g: Float, _ b: Float) -> (r: Float, g: Float, b: Float) {
        (1.660491 * r - 0.587641 * g - 0.07285 * b, -0.12455 * r + 1.1329 * g - 0.008349 * b, -0.018151 * r - 0.100579 * g + 1.11873 * b)
    }
}
