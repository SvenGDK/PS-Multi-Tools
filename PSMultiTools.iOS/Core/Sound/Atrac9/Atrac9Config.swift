// Part of LibAtrac9 by Alex Barney (MIT License, see Atrac9Decoder.swift), https://github.com/Thealexbarney/LibAtrac9
import Foundation

/// The data breaks the rules of ATRAC9.
final class Atrac9Exception: IOException, @unchecked Sendable {}

/// Kinds of the substreams that a stream is made of.
enum Atrac9BlockType {
    case mono
    case stereo
    case lowFrequency

    var channels: Int { self == .stereo ? 2 : 1 }
}

/// Settings of a stream, read from the four bytes that the header of the file has for the decoder.
struct Atrac9Config {
    static let configSize = 4

    /// Mono, two times mono, stereo, 5.1, 7.1 and two times stereo.
    private static let layouts: [[Atrac9BlockType]] = [
        [.mono],
        [.mono, .mono],
        [.stereo],
        [.stereo, .mono, .lowFrequency, .stereo],
        [.stereo, .mono, .lowFrequency, .stereo, .stereo],
        [.stereo, .stereo],
    ]

    let sampleRateIndex: Int
    let blockTypes: [Atrac9BlockType]

    /// Average size of a frame.
    let frameBytes: Int
    let framesPerSuperframe: Int
    let channelCount: Int
    let sampleRate: Int

    /// Streams with these rates have other limits for the bands.
    let isHighSampleRate: Bool

    /// Samples of a frame as power of two.
    let frameSamplesPower: Int
    let frameSamples: Int
    let superframeBytes: Int
    let superframeSamples: Int

    init(data: [UInt8]) throws {
        if data.count != Self.configSize { throw Atrac9Exception("The settings need four bytes.") }
        let bits = data.u32be(0)
        let layout = bits >> 17 & 7
        if bits >> 24 != 0xFE || bits >> 16 & 1 != 0 { throw Atrac9Exception("The settings are damaged.") }
        guard let blockTypes = Self.layouts.at(layout) else { throw Atrac9Exception("Unknown channel layout \(layout).") }
        self.blockTypes = blockTypes
        sampleRateIndex = bits >> 20 & 15
        frameBytes = (bits >> 5 & 0x7FF) + 1
        framesPerSuperframe = 1 << (bits >> 3 & 3)
        channelCount = blockTypes.reduce(0) { $0 + $1.channels }
        sampleRate = Atrac9Tables.sampleRates[sampleRateIndex]
        isHighSampleRate = sampleRateIndex > 7
        frameSamplesPower = Atrac9Tables.frameSamplesPower[sampleRateIndex]
        frameSamples = 1 << frameSamplesPower
        superframeBytes = frameBytes * framesPerSuperframe
        superframeSamples = frameSamples * framesPerSuperframe
    }
}
