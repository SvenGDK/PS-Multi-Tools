// Part of LibAtrac9 by Alex Barney (MIT License, see LICENSE.txt), https://github.com/Thealexbarney/LibAtrac9
package com.psmultitools.core.sound.atrac9

import java.io.IOException

/** The data breaks the rules of ATRAC9. */
internal class Atrac9Exception(message: String, cause: Throwable? = null) : IOException(message, cause)

/** Kinds of the substreams that a stream is made of. */
internal enum class BlockType(val channels: Int) {
    Mono(1),
    Stereo(2),
    LowFrequency(1),
}

/** Settings of a stream, read from the four bytes that the header of the file has for the decoder. */
internal class Atrac9Config(data: ByteArray) {
    val sampleRateIndex: Int
    val blockTypes: List<BlockType>

    /** Average size of a frame. */
    val frameBytes: Int
    val framesPerSuperframe: Int

    init {
        if (data.size != CONFIG_SIZE) throw Atrac9Exception("The settings need four bytes.")
        val reader = BitReader(CONFIG_SIZE)
        reader.load(data)
        val start = reader.read(8)
        sampleRateIndex = reader.read(4)
        val layout = reader.read(3)
        val reserved = reader.read(1)
        frameBytes = reader.read(11) + 1
        framesPerSuperframe = 1 shl reader.read(2)
        if (start != 0xFE || reserved != 0) throw Atrac9Exception("The settings are damaged.")
        blockTypes = layouts.getOrNull(layout) ?: throw Atrac9Exception("Unknown channel layout $layout.")
    }

    val channelCount: Int = blockTypes.sumOf { it.channels }
    val sampleRate: Int = Tables.sampleRates[sampleRateIndex]

    /** Streams with these rates have other limits for the bands. */
    val isHighSampleRate: Boolean = sampleRateIndex > 7

    /** Samples of a frame as power of two. */
    val frameSamplesPower: Int = Tables.frameSamplesPower[sampleRateIndex]
    val frameSamples: Int = 1 shl frameSamplesPower
    val superframeBytes: Int = frameBytes * framesPerSuperframe
    val superframeSamples: Int = frameSamples * framesPerSuperframe

    companion object {
        const val CONFIG_SIZE = 4

        /** Mono, two times mono, stereo, 5.1, 7.1 and two times stereo. */
        private val layouts = listOf(
            listOf(BlockType.Mono),
            listOf(BlockType.Mono, BlockType.Mono),
            listOf(BlockType.Stereo),
            listOf(BlockType.Stereo, BlockType.Mono, BlockType.LowFrequency, BlockType.Stereo),
            listOf(BlockType.Stereo, BlockType.Mono, BlockType.LowFrequency, BlockType.Stereo, BlockType.Stereo),
            listOf(BlockType.Stereo, BlockType.Stereo),
        )
    }
}
