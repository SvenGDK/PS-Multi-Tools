// Part of LibAtrac9 by Alex Barney (MIT License, see Atrac9Decoder.swift), https://github.com/Thealexbarney/LibAtrac9
import Foundation

/// Reads the numbers of a frame from the stream.
enum Atrac9FrameReader {
    static func read(_ reader: inout Atrac9BitReader, _ block: Atrac9Block, _ isFirstFrame: Bool) throws {
        block.isFirstInSuperframe = !reader.readFlag()
        block.reusesBands = reader.readFlag()
        if block.isFirstInSuperframe != isFirstFrame { throw Atrac9Exception("The frame is at the wrong place.") }
        if block.type == .lowFrequency {
            readLowFrequencyBlock(&reader, block)
        } else {
            if isFirstFrame && block.reusesBands { throw Atrac9Exception("The first frame has no bands.") }
            try readBlock(&reader, block)
        }
        reader.align()
    }

    private static func readBlock(_ reader: inout Atrac9BitReader, _ block: Atrac9Block) throws {
        if !block.reusesBands { try readBands(&reader, block) }
        try readGradient(&reader, block)
        try Atrac9BitAllocation.createGradient(block)
        readStereo(&reader, block)
        try readExtension(&reader, block)
        for channel in block.channels {
            channel.codedUnits = block.primaryChannel == channel.index ? block.unitCount : block.stereoUnit
            try Atrac9ScaleFactors.read(&reader, block, channel)
            Atrac9BitAllocation.calculateMask(block, channel)
            Atrac9BitAllocation.calculatePrecisions(block, channel)
            chooseBooks(block, channel)
            try readSpectrum(&reader, block, channel)
            readFineSpectrum(&reader, channel)
        }
        block.previousUnitCount = block.hasExtension ? block.extensionUnit : block.unitCount
    }

    private static func readBands(_ reader: inout Atrac9BitReader, _ block: Atrac9Block) throws {
        let config = block.config
        let least = config.isHighSampleRate ? 1 : 3
        block.bandCount = reader.read(4) + least
        block.unitCount = Atrac9Tables.bandsToUnits[block.bandCount]
        if block.bandCount > Atrac9Tables.maxBandCount[config.sampleRateIndex] { return }
        if block.type == .stereo { block.stereoUnit = Atrac9Tables.bandsToUnits[reader.read(4) + least] }
        block.hasExtension = reader.readFlag()
        if !block.hasExtension {
            block.extensionUnit = block.unitCount
            return
        }
        let extensionBand = reader.read(4) + least
        if extensionBand < block.bandCount || extensionBand > (config.isHighSampleRate ? 16 : 18) { throw Atrac9Exception("The band extension is damaged.") }
        block.extensionUnit = Atrac9Tables.bandsToUnits[extensionBand]
    }

    private static func readGradient(_ reader: inout Atrac9BitReader, _ block: Atrac9Block) throws {
        block.gradientMode = reader.read(2)
        if block.gradientMode > 0 {
            block.gradientEndUnit = 31
            block.gradientEndValue = 31
            block.gradientStartUnit = reader.read(5)
            block.gradientStartValue = reader.read(5)
        } else {
            block.gradientStartUnit = reader.read(6)
            block.gradientEndUnit = reader.read(6) + 1
            block.gradientStartValue = reader.read(5)
            block.gradientEndValue = reader.read(5)
        }
        block.gradientBoundary = reader.read(4)
        let hasUnits = block.gradientStartUnit >= 1 && block.gradientStartUnit <= block.gradientEndUnit && block.gradientEndUnit <= 47
        if !hasUnits || block.gradientBoundary > block.unitCount { throw Atrac9Exception("The gradient is damaged.") }
    }

    private static func readStereo(_ reader: inout Atrac9BitReader, _ block: Atrac9Block) {
        if block.type != .stereo { return }
        block.primaryChannel = reader.read(1)
        if reader.readFlag() {
            for i in stride(from: block.stereoUnit, to: block.unitCount, by: 1) { block.invertsUnit[i] = reader.readFlag() }
        } else {
            for i in block.invertsUnit.indices { block.invertsUnit[i] = false }
        }
    }

    private static func readExtension(_ reader: inout Atrac9BitReader, _ block: Atrac9Block) throws {
        let bands = block.hasExtension ? try Atrac9BandExtension.bandCount(block.unitCount) : 0
        if block.hasExtension {
            if block.type == .stereo { readExtensionMode(&reader, block.channels[1], bands) } else { reader.position += 1 }
        }
        block.hasExtensionData = reader.readFlag()
        if !block.hasExtensionData { return }
        if !block.hasExtension {
            // The data of an extension that is not used: a mode and a length.
            reader.position += 2
            let length = reader.read(5)
            reader.position += length
            return
        }
        readExtensionMode(&reader, block.channels[0], bands)
        let length = reader.read(5)
        if length == 0 { return }
        let end = reader.position + length
        for channel in block.channels {
            for i in 0..<channel.extensionValueCount { channel.extensionValues[i] = reader.read(Atrac9BandExtension.valueBits(channel.extensionMode, bands, i)) }
        }
        if reader.position > end { throw Atrac9Exception("The band extension is too long.") }
    }

    private static func readExtensionMode(_ reader: inout Atrac9BitReader, _ channel: Atrac9Channel, _ bands: Int) {
        let mode = reader.read(2)
        channel.extensionMode = bands > 2 ? mode : 4
        channel.extensionValueCount = Atrac9BandExtension.valueCount(channel.extensionMode, bands)
    }

    /// Units that are louder than their neighbours use the second set of code books.
    private static func chooseBooks(_ block: Atrac9Block, _ channel: Atrac9Channel) {
        let units = channel.codedUnits
        let books = channel.books
        let factors = channel.scaleFactors
        books.update(repeating: 0, count: Atrac9Channel.units)
        if units <= 1 || block.config.isHighSampleRate { return }

        // With a copy behind it the last unit needs no special case.
        let behind = factors[units]
        factors[units] = factors[units - 1]
        var average = 0
        if units > 12 {
            for i in 0..<12 { average += factors[i] }
            average = (average + 6) / 12
        }
        for i in stride(from: 8, to: units, by: 1) {
            let (before, factor, after) = (factors[i - 1], factors[i], factors[i + 1])
            if factor - min(before, after) >= 3 || 2 * factor - before - after >= 3 {
                books[i] = 1
            } else if i >= 12 && factor - min(before, after) >= 2 && factor >= average - (Atrac9Tables.range(i).count == 16 ? 1 : 0) {
                books[i] = 1
            }
        }
        factors[units] = behind
    }

    private static func readSpectrum(_ reader: inout Atrac9BitReader, _ block: Atrac9Block, _ channel: Atrac9Channel) throws {
        channel.quantized.update(repeating: 0, count: Atrac9Channel.frequencies)
        let mostWithBook = block.config.isHighSampleRate ? 1 : 7
        for unit in 0..<channel.codedUnits {
            let bits = channel.precisions[unit] + 1
            if bits > mostWithBook {
                reader.readSigned(bits, channel.quantized, Atrac9Tables.range(unit))
            } else {
                guard let book = Atrac9HuffmanTables.spectrum(channel.books[unit], bits, Atrac9Tables.book(unit)) else {
                    throw Atrac9Exception("There is no code book for this unit.")
                }
                book.readValues(&reader, channel.quantized, Atrac9Tables.range(unit))
            }
        }
    }

    private static func readFineSpectrum(_ reader: inout Atrac9BitReader, _ channel: Atrac9Channel) {
        channel.quantizedFine.update(repeating: 0, count: Atrac9Channel.frequencies)
        for unit in 0..<channel.codedUnits where channel.finePrecisions[unit] > 0 {
            reader.readSigned(channel.finePrecisions[unit] + 1, channel.quantizedFine, Atrac9Tables.range(unit))
        }
    }

    private static func readLowFrequencyBlock(_ reader: inout Atrac9BitReader, _ block: Atrac9Block) {
        let channel = block.channels[0]
        let units = 2
        block.unitCount = units
        channel.codedUnits = units
        channel.scaleFactors.update(repeating: 0, count: Atrac9Channel.units + 1)
        for unit in 0..<units {
            channel.scaleFactors[unit] = reader.read(5)
            channel.precisions[unit] = block.reusesBands ? 8 : 4
            channel.finePrecisions[unit] = 0
        }
        channel.quantized.update(repeating: 0, count: Atrac9Channel.frequencies)
        for unit in 0..<units { reader.readSigned(channel.precisions[0] + 1, channel.quantized, Atrac9Tables.range(unit)) }
    }
}
