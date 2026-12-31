// Part of LibAtrac9 by Alex Barney (MIT License, see Atrac9Decoder.swift), https://github.com/Thealexbarney/LibAtrac9
import Foundation

/// Reads the loudness of each unit. The stream can store it in four ways for each channel.
enum Atrac9ScaleFactors {
    static func read(_ reader: inout Atrac9BitReader, _ block: Atrac9Block, _ channel: Atrac9Channel) throws {
        let factors = channel.scaleFactors
        factors.update(repeating: 0, count: Atrac9Channel.units + 1)
        let mode = reader.read(2)
        let units = block.extensionUnit
        if mode == 0 {
            readDeltas(&reader, factors, units)
        } else if channel.index == 0 {
            switch mode {
            case 1: readPlain(&reader, factors, units)
            case 2: readDistances(&reader, factors, units, try ofLastFrame(block, channel), block.previousUnitCount)
            default: readDeltasFrom(&reader, factors, units, try ofLastFrame(block, channel), block.previousUnitCount)
            }
        } else {
            let first = block.channels[0].scaleFactors
            switch mode {
            case 1: readDistances(&reader, factors, units, first, units)
            case 2: readDeltasFrom(&reader, factors, units, first, units)
            default: readDistances(&reader, factors, units, try ofLastFrame(block, channel), block.previousUnitCount)
            }
        }
        for i in 0..<units where factors[i] < 0 || factors[i] > 31 { throw Atrac9Exception("A scale factor is out of range.") }
        channel.previousScaleFactors.update(from: factors, count: Atrac9Channel.units + 1)
    }

    private static func ofLastFrame(_ block: Atrac9Block, _ channel: Atrac9Channel) throws -> UnsafeMutablePointer<Int> {
        if block.isFirstInSuperframe { throw Atrac9Exception("The first frame has no frame before it.") }
        return channel.previousScaleFactors
    }

    private static func readPlain(_ reader: inout Atrac9BitReader, _ factors: UnsafeMutablePointer<Int>, _ units: Int) {
        let bits = reader.read(2) + 2
        let base = bits < 5 ? reader.read(5) : 0
        for i in 0..<units { factors[i] = reader.read(bits) + base }
    }

    private static func readDeltas(_ reader: inout Atrac9BitReader, _ factors: UnsafeMutablePointer<Int>, _ units: Int) {
        let weights = weights[reader.read(3)]
        let base = reader.read(5)
        let bits = reader.read(2) + 3
        readChain(&reader, factors, bits, units)
        for i in 0..<units { factors[i] += base - weights[i] }
    }

    private static func readDistances(
        _ reader: inout Atrac9BitReader, _ factors: UnsafeMutablePointer<Int>, _ units: Int, _ baseline: UnsafeMutablePointer<Int>, _ baselineUnits: Int
    ) {
        let book = Atrac9HuffmanTables.signedScaleFactors[reader.read(2) + 2]!
        let known = min(units, baselineUnits)
        for i in 0..<known { factors[i] = (baseline[i] + book.readSigned(&reader)) & 31 }
        for i in known..<units { factors[i] = reader.read(5) }
    }

    private static func readDeltasFrom(
        _ reader: inout Atrac9BitReader, _ factors: UnsafeMutablePointer<Int>, _ units: Int, _ baseline: UnsafeMutablePointer<Int>, _ baselineUnits: Int
    ) {
        let base = reader.read(5) - 16
        let bits = reader.read(2) + 1
        let known = min(units, baselineUnits)
        readChain(&reader, factors, bits, known)
        for i in 0..<known { factors[i] += base + baseline[i] }
        for i in known..<units { factors[i] = reader.read(5) }
    }

    /// The first number is stored as it is, each other one as distance to the one before.
    private static func readChain(_ reader: inout Atrac9BitReader, _ factors: UnsafeMutablePointer<Int>, _ bits: Int, _ units: Int) {
        let book = Atrac9HuffmanTables.unsignedScaleFactors[bits]!
        let mask = 1 << bits - 1
        factors[0] = reader.read(bits)
        for i in stride(from: 1, to: units, by: 1) { factors[i] = (factors[i - 1] + book.read(&reader)) & mask }
    }

    private static let weights: [[Int]] = [
        [0, 0, 0, 1, 1, 2, 2, 2, 2, 2, 2, 3, 2, 3, 3, 4, 4, 4, 4, 4, 4, 5, 5, 6, 6, 7, 7, 8, 10, 12, 12, 12],
        [3, 2, 2, 1, 1, 1, 1, 1, 0, 1, 1, 1, 0, 0, 0, 1, 0, 1, 1, 1, 1, 1, 1, 2, 3, 3, 4, 5, 7, 10, 10, 10],
        [0, 2, 4, 5, 6, 6, 6, 6, 6, 6, 6, 6, 6, 6, 6, 6, 6, 6, 6, 6, 6, 6, 6, 7, 7, 7, 7, 8, 9, 12, 12, 12],
        [0, 1, 1, 2, 2, 2, 3, 3, 3, 3, 3, 4, 4, 4, 5, 5, 5, 6, 6, 6, 6, 7, 8, 8, 10, 11, 11, 12, 13, 13, 13, 13],
        [0, 2, 2, 3, 3, 4, 4, 5, 4, 5, 5, 5, 5, 6, 7, 8, 8, 8, 8, 9, 9, 9, 10, 10, 11, 12, 12, 13, 13, 14, 14, 14],
        [1, 1, 0, 0, 0, 0, 1, 0, 0, 1, 1, 1, 1, 1, 2, 2, 2, 2, 2, 3, 3, 3, 4, 4, 5, 6, 7, 7, 9, 11, 11, 11],
        [0, 5, 8, 10, 11, 11, 12, 12, 12, 13, 13, 13, 13, 13, 13, 13, 13, 13, 13, 13, 13, 13, 13, 13, 12, 12, 12, 12, 13, 15, 15, 15],
        [0, 2, 3, 4, 5, 6, 6, 7, 7, 8, 8, 8, 9, 9, 10, 10, 10, 11, 11, 11, 11, 11, 11, 12, 12, 12, 12, 13, 13, 15, 15, 15],
    ]
}
