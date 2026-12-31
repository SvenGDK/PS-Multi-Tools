// The files Atrac9*.swift in this folder are part of LibAtrac9, https://github.com/Thealexbarney/LibAtrac9
//
// MIT License
//
// Copyright (c) 2018 Alex Barney
//
// Permission is hereby granted, free of charge, to any person obtaining a copy
// of this software and associated documentation files (the "Software"), to deal
// in the Software without restriction, including without limitation the rights
// to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
// copies of the Software, and to permit persons to whom the Software is
// furnished to do so, subject to the following conditions:
//
// The above copyright notice and this permission notice shall be included in all
// copies or substantial portions of the Software.
//
// THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
// IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
// FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
// AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
// LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
// OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
// SOFTWARE.
import Foundation

/// Decodes an ATRAC9 stream. The superframes have to come one after the other, because each one overlaps with the one before.
final class Atrac9Decoder {
    let config: Atrac9Config
    private let blocks: [Atrac9Block]
    private var data: [UInt8]

    init(config: Atrac9Config) {
        self.config = config
        blocks = config.blockTypes.map { Atrac9Block(config, $0) }
        data = bytes(config.superframeBytes + Atrac9BitReader.slack)
    }

    /// Decodes the superframe at an offset of the list.
    /// - Parameter pcm: Gets the samples, one channel after the other. They are not rounded and have the range of 16-bit numbers.
    func decode(_ frames: [UInt8], _ offset: Int, _ pcm: UnsafeMutablePointer<Double>) throws {
        data.put(0, frames, from: offset, count: config.superframeBytes)
        try data.withUnsafeBufferPointer { data in
            var reader = Atrac9BitReader(data.baseAddress!, config.superframeBytes)
            for frame in 0..<config.framesPerSuperframe {
                for block in blocks { try Atrac9FrameReader.read(&reader, block, frame == 0) }
                var next = pcm + frame * config.frameSamples
                for block in blocks {
                    fillSpectra(block)
                    try Atrac9BandExtension.apply(block)
                    for channel in block.channels {
                        channel.mdct.inverse(channel.spectrum, next)
                        next += config.superframeSamples
                    }
                }
            }
        }
    }

    /// Forgets the last superframe, to continue at another place of the stream.
    func reset() { for block in blocks { for channel in block.channels { channel.mdct.reset() } } }

    private func fillSpectra(_ block: Atrac9Block) {
        for channel in block.channels {
            let spectrum = channel.spectrum
            let quantized = channel.quantized
            let quantizedFine = channel.quantizedFine
            spectrum.update(repeating: 0, count: Atrac9Channel.frequencies)
            for unit in 0..<channel.codedUnits {
                let step = Atrac9Tables.stepSize[channel.precisions[unit]]
                let fineStep = Atrac9Tables.fineStepSize[channel.finePrecisions[unit]]
                for i in Atrac9Tables.range(unit) { spectrum[i] = Double(quantized[i]) * step + Double(quantizedFine[i]) * fineStep }
            }
        }
        if block.type == .stereo { copyPrimarySpectrum(block) }
        for channel in block.channels {
            let spectrum = channel.spectrum
            for unit in 0..<block.unitCount {
                let scale = Atrac9Tables.spectrumScale[channel.scaleFactors[unit]]
                for i in Atrac9Tables.range(unit) { spectrum[i] *= scale }
            }
        }
    }

    private func copyPrimarySpectrum(_ block: Atrac9Block) {
        let source = block.channels[block.primaryChannel].spectrum
        let target = block.channels[1 - block.primaryChannel].spectrum
        for unit in stride(from: block.stereoUnit, to: block.unitCount, by: 1) {
            let sign = block.invertsUnit[unit] ? -1.0 : 1.0
            for i in Atrac9Tables.range(unit) { target[i] = source[i] * sign }
        }
    }
}
