// Part of LibAtrac9 by Alex Barney (MIT License, see LICENSE.txt), https://github.com/Thealexbarney/LibAtrac9
package com.psmultitools.core.sound.atrac9

/** Decodes an ATRAC9 stream. The superframes have to come one after the other, because each one overlaps with the one before. */
internal class Atrac9Decoder(val config: Atrac9Config) {
    private val blocks = config.blockTypes.map { Block(config, it) }.toTypedArray()
    private val reader = BitReader(config.superframeBytes)

    /** Decodes one superframe. [pcm] has an array for each channel. The samples are not rounded and have the range of 16-bit numbers. */
    fun decode(data: ByteArray, pcm: Array<DoubleArray>) {
        reader.load(data)
        try {
            for (frame in 0 until config.framesPerSuperframe) {
                for (block in blocks) FrameReader.read(reader, block, frame == 0)
                var next = 0
                for (block in blocks) {
                    fillSpectra(block)
                    BandExtension.apply(block)
                    for (channel in block.channels) channel.mdct.inverse(channel.spectrum, pcm[next++], frame * config.frameSamples)
                }
            }
        } catch (error: IndexOutOfBoundsException) {
            throw Atrac9Exception("The frame is damaged.", error)
        }
    }

    /** Forgets the last superframe, to continue at another place of the stream. */
    fun reset() {
        for (block in blocks) for (channel in block.channels) channel.mdct.reset()
    }

    private fun fillSpectra(block: Block) {
        for (channel in block.channels) {
            channel.spectrum.fill(0.0)
            for (unit in 0 until channel.codedUnits) {
                val step = Tables.stepSize[channel.precisions[unit]]
                val fineStep = Tables.fineStepSize[channel.finePrecisions[unit]]
                for (i in Tables.unitStart[unit] until Tables.unitStart[unit + 1]) channel.spectrum[i] = channel.quantized[i] * step + channel.quantizedFine[i] * fineStep
            }
        }
        if (block.type == BlockType.Stereo) copyPrimarySpectrum(block)
        for (channel in block.channels) {
            for (unit in 0 until block.unitCount) {
                val scale = Tables.spectrumScale[channel.scaleFactors[unit]]
                for (i in Tables.unitStart[unit] until Tables.unitStart[unit + 1]) channel.spectrum[i] *= scale
            }
        }
    }

    private fun copyPrimarySpectrum(block: Block) {
        val source = block.channels[block.primaryChannel].spectrum
        val target = block.channels[1 - block.primaryChannel].spectrum
        for (unit in block.stereoUnit until block.unitCount) {
            val sign = if (block.invertsUnit[unit]) -1.0 else 1.0
            for (i in Tables.unitStart[unit] until Tables.unitStart[unit + 1]) target[i] = source[i] * sign
        }
    }
}
