// Part of LibAtrac9 by Alex Barney (MIT License, see Atrac9Decoder.swift), https://github.com/Thealexbarney/LibAtrac9
import Foundation

/// Works out how many bits the values of each unit have. Nothing of this is in the stream, it follows from the scale factors and a curve, the gradient.
enum Atrac9BitAllocation {
    /// Units with more bits have the rest in a second, finer number.
    private static let maxPrecision = 15

    static func createGradient(_ block: Atrac9Block) throws {
        let startUnit = block.gradientStartUnit
        let endUnit = block.gradientEndUnit
        let startValue = block.gradientStartValue
        let endValue = block.gradientEndValue
        let gradient = block.gradient
        if endUnit > Atrac9Channel.units + 1 { throw Atrac9Exception("The gradient is too long.") }
        gradient.update(repeating: startValue, count: endUnit)
        if endUnit <= block.unitCount { (gradient + endUnit).update(repeating: endValue, count: block.unitCount + 1 - endUnit) }
        let units = endUnit - startUnit
        if units <= 0 || endValue == startValue { return }
        let curve = Atrac9Tables.gradientCurves[units - 1]
        let isFalling = endValue < startValue
        let scale = Double(abs(endValue - startValue) - 1) / 31
        for i in 0..<units {
            let change = 1 + Int(Double(curve[i]) * scale)
            gradient[startUnit + i] = isFalling ? startValue - change : startValue + change
        }
    }

    /// Units that are louder than a neighbour get more bits.
    static func calculateMask(_ block: Atrac9Block, _ channel: Atrac9Channel) {
        let mask = channel.precisionMask
        let factors = channel.scaleFactors
        mask.update(repeating: 0, count: Atrac9Channel.units)
        for i in stride(from: 1, to: block.unitCount, by: 1) {
            let change = factors[i] - factors[i - 1]
            if change > 1 { mask[i] += min(change - 1, 5) } else if change < -1 { mask[i - 1] += min(-change - 1, 5) }
        }
    }

    static func calculatePrecisions(_ block: Atrac9Block, _ channel: Atrac9Channel) {
        let mode = block.gradientMode
        for i in 0..<block.unitCount {
            var precision = channel.scaleFactors[i] - block.gradient[i]
            if mode != 0 {
                precision += channel.precisionMask[i]
                if precision > 0 {
                    switch mode {
                    case 1: precision /= 2
                    case 2: precision = 3 * precision / 8
                    default: precision /= 4
                    }
                }
            }
            precision = max(precision, 1) + (i < block.gradientBoundary ? 1 : 0)
            // Changed for PS Multi Tools: vibration sounds of PS5 games have so many bits that this limit counts.
            precision = min(precision, 2 * maxPrecision)
            channel.finePrecisions[i] = max(precision - maxPrecision, 0)
            channel.precisions[i] = min(precision, maxPrecision)
        }
    }
}
