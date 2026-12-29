// Part of LibAtrac9 by Alex Barney (MIT License, see LICENSE.txt), https://github.com/Thealexbarney/LibAtrac9
package com.psmultitools.core.sound.atrac9

/** Reads the numbers of a frame from the stream. */
internal object FrameReader {
    fun read(reader: BitReader, block: Block, isFirstFrame: Boolean) {
        block.isFirstInSuperframe = !reader.readFlag()
        block.reusesBands = reader.readFlag()
        if (block.isFirstInSuperframe != isFirstFrame) throw Atrac9Exception("The frame is at the wrong place.")
        if (block.type == BlockType.LowFrequency) {
            readLowFrequencyBlock(reader, block)
        } else {
            if (isFirstFrame && block.reusesBands) throw Atrac9Exception("The first frame has no bands.")
            readBlock(reader, block)
        }
        reader.align()
    }

    private fun readBlock(reader: BitReader, block: Block) {
        if (!block.reusesBands) readBands(reader, block)
        readGradient(reader, block)
        BitAllocation.createGradient(block)
        readStereo(reader, block)
        readExtension(reader, block)
        for (channel in block.channels) {
            channel.codedUnits = if (block.primaryChannel == channel.index) block.unitCount else block.stereoUnit
            ScaleFactors.read(reader, channel)
            BitAllocation.calculateMask(channel)
            BitAllocation.calculatePrecisions(channel)
            chooseBooks(channel)
            readSpectrum(reader, channel)
            readFineSpectrum(reader, channel)
        }
        block.previousUnitCount = if (block.hasExtension) block.extensionUnit else block.unitCount
    }

    private fun readBands(reader: BitReader, block: Block) {
        val config = block.config
        val least = if (config.isHighSampleRate) 1 else 3
        block.bandCount = reader.read(4) + least
        block.unitCount = Tables.bandsToUnits[block.bandCount]
        if (block.bandCount > Tables.maxBandCount[config.sampleRateIndex]) return
        if (block.type == BlockType.Stereo) block.stereoUnit = Tables.bandsToUnits[reader.read(4) + least]
        block.hasExtension = reader.readFlag()
        if (!block.hasExtension) {
            block.extensionUnit = block.unitCount
            return
        }
        val extensionBand = reader.read(4) + least
        if (extensionBand < block.bandCount || extensionBand > (if (config.isHighSampleRate) 16 else 18)) throw Atrac9Exception("The band extension is damaged.")
        block.extensionUnit = Tables.bandsToUnits[extensionBand]
    }

    private fun readGradient(reader: BitReader, block: Block) {
        block.gradientMode = reader.read(2)
        if (block.gradientMode > 0) {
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
        val isValid = block.gradientBoundary <= block.unitCount && block.gradientStartUnit in 1..47 && block.gradientEndUnit in block.gradientStartUnit..47
        if (!isValid) throw Atrac9Exception("The gradient is damaged.")
    }

    private fun readStereo(reader: BitReader, block: Block) {
        if (block.type != BlockType.Stereo) return
        block.primaryChannel = reader.read(1)
        if (reader.readFlag()) {
            for (i in block.stereoUnit until block.unitCount) block.invertsUnit[i] = reader.readFlag()
        } else {
            block.invertsUnit.fill(false)
        }
    }

    private fun readExtension(reader: BitReader, block: Block) {
        val bands = if (block.hasExtension) BandExtension.bandCount(block.unitCount) else 0
        if (block.hasExtension) {
            if (block.type == BlockType.Stereo) readExtensionMode(reader, block.channels[1], bands) else reader.position++
        }
        block.hasExtensionData = reader.readFlag()
        if (!block.hasExtensionData) return
        if (!block.hasExtension) {
            // The data of an extension that is not used: a mode and a length.
            reader.position += 2
            val length = reader.read(5)
            reader.position += length
            return
        }
        readExtensionMode(reader, block.channels[0], bands)
        val length = reader.read(5)
        if (length == 0) return
        val end = reader.position + length
        for (channel in block.channels) {
            for (i in 0 until channel.extensionValueCount) channel.extensionValues[i] = reader.read(BandExtension.valueBits(channel.extensionMode, bands, i))
        }
        if (reader.position > end) throw Atrac9Exception("The band extension is too long.")
    }

    private fun readExtensionMode(reader: BitReader, channel: Channel, bands: Int) {
        val mode = reader.read(2)
        channel.extensionMode = if (bands > 2) mode else 4
        channel.extensionValueCount = BandExtension.valueCount(channel.extensionMode, bands)
    }

    /** Units that are louder than their neighbours use the second set of code books. */
    private fun chooseBooks(channel: Channel) {
        val books = channel.books
        val factors = channel.scaleFactors
        val units = channel.codedUnits
        books.fill(0)
        if (units <= 1 || channel.block.config.isHighSampleRate) return

        // With a copy behind it the last unit needs no special case.
        val behind = factors[units]
        factors[units] = factors[units - 1]
        var average = 0
        if (units > 12) {
            for (i in 0 until 12) average += factors[i]
            average = (average + 6) / 12
        }
        for (i in 8 until units) {
            val before = factors[i - 1]
            val after = factors[i + 1]
            if (factors[i] - minOf(before, after) >= 3 || factors[i] - before + factors[i] - after >= 3) books[i] = 1
        }
        for (i in 12 until units) {
            if (books[i] != 0) continue
            if (factors[i] - minOf(factors[i - 1], factors[i + 1]) >= 2 && factors[i] >= average - (if (Tables.unitSize[i] == 16) 1 else 0)) books[i] = 1
        }
        factors[units] = behind
    }

    private fun readSpectrum(reader: BitReader, channel: Channel) {
        val quantized = channel.quantized
        quantized.fill(0)
        val mostWithBook = if (channel.block.config.isHighSampleRate) 1 else 7
        for (unit in 0 until channel.codedUnits) {
            val start = Tables.unitStart[unit]
            val bits = channel.precisions[unit] + 1
            if (bits <= mostWithBook) {
                val book = HuffmanTables.spectra[channel.books[unit]][bits][Tables.unitBook[unit]] ?: throw Atrac9Exception("There is no code book for this unit.")
                book.readValues(reader, quantized, start, Tables.unitSize[unit])
            } else {
                for (i in start until Tables.unitStart[unit + 1]) quantized[i] = reader.readSigned(bits)
            }
        }
    }

    private fun readFineSpectrum(reader: BitReader, channel: Channel) {
        val quantized = channel.quantizedFine
        quantized.fill(0)
        for (unit in 0 until channel.codedUnits) {
            val precision = channel.finePrecisions[unit]
            if (precision == 0) continue
            if (precision >= Tables.fineStepSize.size) throw Atrac9Exception("A unit has too many bits.")
            for (i in Tables.unitStart[unit] until Tables.unitStart[unit + 1]) quantized[i] = reader.readSigned(precision + 1)
        }
    }

    private fun readLowFrequencyBlock(reader: BitReader, block: Block) {
        val channel = block.channels[0]
        val units = 2
        block.unitCount = units
        channel.codedUnits = units
        channel.scaleFactors.fill(0)
        for (unit in 0 until units) {
            channel.scaleFactors[unit] = reader.read(5)
            channel.precisions[unit] = if (block.reusesBands) 8 else 4
            channel.finePrecisions[unit] = 0
        }
        channel.quantized.fill(0)
        for (i in 0 until Tables.unitStart[units]) channel.quantized[i] = reader.readSigned(channel.precisions[0] + 1)
    }
}
