// Part of LibAtrac9 by Alex Barney (MIT License, see Atrac9Decoder.swift), https://github.com/Thealexbarney/LibAtrac9
import Foundation

/// Numbers that the format defines. A unit is a group of neighbouring frequencies with one scale factor.
enum Atrac9Tables {
    static let sampleRates = [11025, 12000, 16000, 22050, 24000, 32000, 44100, 48000, 44100, 48000, 64000, 88200, 96000, 128_000, 176_400, 192_000]
    static let frameSamplesPower = [6, 6, 7, 7, 7, 8, 8, 8, 6, 6, 7, 7, 7, 8, 8, 8]

    /// Highest number of bands for each sample rate.
    static let maxBandCount = [8, 8, 12, 12, 12, 18, 18, 18, 8, 8, 12, 12, 12, 16, 16, 16]

    /// Number of units for a number of bands.
    static let bandsToUnits = [0, 4, 8, 10, 12, 13, 14, 15, 16, 18, 20, 21, 22, 23, 24, 25, 26, 28, 30]

    /// First frequency of a unit, with the end of the last one.
    private static let unitStart = table([0, 2, 4, 6, 8, 10, 12, 14, 16, 20, 24, 28, 32, 40, 48, 56, 64, 72, 80, 88, 96, 112, 128, 144, 160, 176, 192, 208, 224, 240, 256])

    /// The frequencies of a unit.
    static func range(_ unit: Int) -> Range<Int> { unitStart[unit]..<unitStart[unit + 1] }

    /// Code book of a unit, by its size: 2, 4, 8 or 16 frequencies.
    static func book(_ unit: Int) -> Int { unit < 8 ? 0 : unit < 12 ? 1 : unit < 20 ? 2 : 3 }

    static let spectrumScale = table((0..<32).map { pow(2, Double($0 - 15)) })
    static let stepSize = table((0..<16).map { 2 / Double(1 << ($0 + 1) - 1) })
    static let fineStepSize = table((0..<16).map { 2 / Double(1 << ($0 + 1) - 1) / 65535 })

    private static let longestCurve = [
        1, 1, 1, 1, 2, 2, 2, 2, 3, 3, 3, 4, 4, 5, 5, 6, 7, 8, 9, 10, 11, 12, 13, 15,
        16, 18, 19, 20, 21, 22, 23, 24, 25, 26, 26, 27, 27, 28, 28, 28, 29, 29, 29, 29, 30, 30, 30, 30,
    ]

    /// Curves from one gradient value to the other, by the number of units between them minus one.
    static let gradientCurves: [[Int]] = (1...longestCurve.count).map { count in (0..<count).map { longestCurve[$0 * longestCurve.count / count] } }

    /// A table that stays as long as the app runs. The decoder reads it without checks.
    static func table<T>(_ values: [T]) -> UnsafePointer<T> {
        let table = UnsafeMutablePointer<T>.allocate(capacity: values.count)
        table.initialize(from: values, count: values.count)
        return UnsafePointer(table)
    }
}
