import Foundation

/// Turns samples into the numbers of the picture: undoes the change of the color space, adds the middle value and removes what is out of range.
enum JpegXrNumbers {
    private static let scaledBits: Int32 = 3
    private static let floatBits: Int32 = 23
    private static let floatBias: Int32 = 127

    /// Largest number of each channel, 0 when all numbers are possible.
    static func highestOf(_ depth: JpegXrDepth) -> Int32 {
        switch depth {
        case .bit1: 1
        case .bit5: 31
        case .bit565: 63
        case .bit8: 255
        case .bit10: 1023
        case .bit16: 65535
        default: 0
        }
    }

    /// Converts a part of a line of all color planes in place. RGB pictures with only one plane are gray.
    static func convert(_ header: JpegXrHeader, _ lines: [JpegXrValues], _ from: Int, _ count: Int) {
        let planes = header.planes
        let shift = planes.isScaled ? scaledBits : 0
        let middle = header.colors == .rgbe ? 0 : middleOf(header.depth, planes.shift) &<< shift
        let rounding = roundingOf(header.depth, planes)
        var channels = planes.channels
        let part = from..<from + count
        if header.depth == .bit1 {
            let limit: Int32 = planes.isScaled ? 4 : 1
            let white: Int32 = header.isInverted ? 0 : 1
            let line = lines[0]
            for x in part { line[x] = line[x] >= limit ? white : 1 - white }
            return
        }

        if channels >= 3 && (header.colors == .rgb || header.colors == .rgbe) {
            channels = 3
            // The names of the packed formats start with the lowest bits: blue. Without the mark in the file the first color is there.
            let isPacked = header.depth == .bit5 || header.depth == .bit565 || header.depth == .bit10
            toRgb(lines, part, middle &+ rounding, shift, isSwapped: isPacked && !header.isRedBlueSwapped)
        } else if header.colors == .cmyk && channels == 4 {
            toCmyk(lines, part, middle, rounding, shift)
        } else {
            for line in lines[0..<channels] { for x in part { line[x] = (line[x] &+ middle &+ rounding) &>> shift } }
        }

        if header.colors == .rgbe { return }
        for channel in 0..<channels { finish(lines[channel], part, header.depth, planes, isRedOrBlue: channels > 1 && channel != 1) }
    }

    /// Converts a part of a line of the transparency that is stored together with the colors.
    static func convertAlpha(_ header: JpegXrHeader, _ planes: JpegXrPlanes, _ line: JpegXrValues, _ from: Int, _ count: Int) {
        let shift = planes.isScaled ? scaledBits : 0
        let bias = middleOf(header.depth, planes.shift) &<< shift &+ roundingOf(header.depth, planes)
        for x in from..<from + count { line[x] = (line[x] &+ bias) &>> shift }
        finish(line, from..<from + count, header.depth, planes, isRedOrBlue: false)
    }

    private static func middleOf(_ depth: JpegXrDepth, _ cutBits: Int32) -> Int32 {
        switch depth {
        case .bit5: 16
        case .bit565: 32
        case .bit8: 128
        case .bit10: 512
        case .bit16: 32768 &>> cutBits
        case .bit32: Int32.min &>> cutBits
        default: 0
        }
    }

    private static func roundingOf(_ depth: JpegXrDepth, _ planes: JpegXrPlanes) -> Int32 { !planes.isScaled ? 0 : depth == .bit16 || depth == .bit32 ? 4 : 3 }

    private static func toRgb(_ lines: [JpegXrValues], _ part: Range<Int>, _ bias: Int32, _ shift: Int32, isSwapped: Bool) {
        let first = lines[0]
        let second = lines[1]
        let third = lines[2]
        for x in part {
            var g = first[x] &+ bias
            var r = 0 &- second[x]
            var b = third[x]
            g &-= r &>> 1
            r &-= ((b &+ 1) &>> 1) &- g
            b &+= r
            first[x] = (isSwapped ? b : r) &>> shift
            second[x] = g &>> shift
            third[x] = (isSwapped ? r : b) &>> shift
        }
    }

    private static func toCmyk(_ lines: [JpegXrValues], _ part: Range<Int>, _ middle: Int32, _ rounding: Int32, _ shift: Int32) {
        for x in part {
            var m = middle &- lines[0][x]
            var c = lines[1][x]
            var y = 0 &- lines[2][x]
            var k = lines[3][x] &+ rounding
            k &-= (m &+ 1) &>> 1
            m &-= (c &>> 1) &- k
            c &-= ((y &+ 1) &>> 1) &- m
            y &+= c
            lines[0][x] = c &>> shift
            lines[1][x] = m &>> shift
            lines[2][x] = y &>> shift
            lines[3][x] = k &>> shift
        }
    }

    private static func finish(_ line: JpegXrValues, _ part: Range<Int>, _ depth: JpegXrDepth, _ planes: JpegXrPlanes, isRedOrBlue: Bool) {
        let cutBits = planes.shift
        switch depth {
        case .bit565: if isRedOrBlue { limit(line, part, 1, 0, 0, 31) } else { limit(line, part, 0, 0, 0, 63) }
        case .signed16: limit(line, part, 0, cutBits, -32768, 32767)
        case .bit32, .signed32: for x in part { line[x] = line[x] &<< cutBits }
        case .half:
            // The numbers are the bits of the floating point number, negative ones count backwards.
            for x in part {
                let value = line[x]
                let sign = value &>> 31
                line[x] = (((value & 0x7FFF) ^ sign) &- sign) & 0xFFFF
            }
        case .float: for x in part { line[x] = toFloat(line[x], planes.exponentBias, cutBits) }
        default: limit(line, part, 0, depth == .bit16 ? cutBits : 0, 0, highestOf(depth))
        }
    }

    private static func limit(_ line: JpegXrValues, _ part: Range<Int>, _ right: Int32, _ left: Int32, _ lowest: Int32, _ highest: Int32) {
        for x in part { line[x] = max(lowest, min(highest, (line[x] &>> right) &<< left)) }
    }

    /// Makes the bits of a floating point number from a shorter one with its own length of the mantissa and its own exponents.
    private static func toFloat(_ number: Int32, _ exponentBias: Int32, _ mantissaBits: Int32) -> Int32 {
        let sign = number &>> 31
        let one: Int32 = 1 &<< mantissaBits
        let value = (number ^ sign) &- sign
        var exponent = Int32(bitPattern: UInt32(bitPattern: value) &>> UInt32(bitPattern: mantissaBits))
        var mantissa = value & (one - 1)
        if exponent == 0 { exponent = 1 } else { mantissa |= one }
        exponent &+= floatBias - exponentBias
        while mantissa > 0 && mantissa < one && exponent > 1 {
            exponent -= 1
            mantissa <<= 1
        }
        if mantissa < one { exponent = 0 } else { mantissa ^= one }
        return sign & Int32.min | exponent &<< floatBits | mantissa &<< (floatBits - mantissaBits)
    }
}
