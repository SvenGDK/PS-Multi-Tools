// Part of LibAtrac9 by Alex Barney (MIT License, see LICENSE.txt), https://github.com/Thealexbarney/LibAtrac9
package com.psmultitools.core.sound.atrac9

/** State of a substream. It is used again for every frame. */
internal class Block(val config: Atrac9Config, val type: BlockType) {
    val channels = Array(type.channels) { Channel(this, it) }

    var isFirstInSuperframe = false
    var reusesBands = false

    var bandCount = 0
    var unitCount = 0

    /** From this unit on both channels share the spectrum of the primary one. */
    var stereoUnit = 0

    /** First unit behind the ones that are made up from lower frequencies. */
    var extensionUnit = 0
    var previousUnitCount = 0

    val gradient = IntArray(31)
    var gradientMode = 0
    var gradientStartUnit = 0
    var gradientStartValue = 0
    var gradientEndUnit = 0
    var gradientEndValue = 0
    var gradientBoundary = 0

    var primaryChannel = 0
    val invertsUnit = BooleanArray(30)

    var hasExtension = false
    var hasExtensionData = false
}

/** State of a channel. */
internal class Channel(val block: Block, val index: Int) {
    val mdct = Mdct(block.config.frameSamplesPower)
    val spectrum = DoubleArray(256)

    /** Units that the stream has values for. */
    var codedUnits = 0
    val scaleFactors = IntArray(31)
    val previousScaleFactors = IntArray(31)

    val precisions = IntArray(30)
    val finePrecisions = IntArray(30)
    val precisionMask = IntArray(30)
    val books = IntArray(30)
    val quantized = IntArray(256)
    val quantizedFine = IntArray(256)

    var extensionMode = 0
    var extensionValueCount = 0
    val extensionValues = IntArray(4)
    val extensionScales = DoubleArray(6)
    var noise: NoiseGenerator? = null
}

/** The random numbers of the format, an Xorshift generator with four words of 16 bits. */
internal class NoiseGenerator(seed: Int) {
    private var a: Int
    private var b: Int
    private var c: Int
    private var d: Int

    init {
        val start = 0x4D93 * (seed xor (seed ushr 14))
        a = (3 - start) and 0xFFFF
        b = (2 - start) and 0xFFFF
        c = (1 - start) and 0xFFFF
        d = -start and 0xFFFF
    }

    fun next(): Int {
        val mixed = (d xor (d shl 5)) and 0xFFFF
        d = c
        c = b
        b = a
        a = (mixed xor a xor ((mixed xor (a ushr 5)) ushr 4)) and 0xFFFF
        return a
    }
}
