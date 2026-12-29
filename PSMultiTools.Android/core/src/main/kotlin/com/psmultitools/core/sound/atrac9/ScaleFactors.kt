// Part of LibAtrac9 by Alex Barney (MIT License, see LICENSE.txt), https://github.com/Thealexbarney/LibAtrac9
package com.psmultitools.core.sound.atrac9

/** Reads the loudness of each unit. The stream can store it in four ways for each channel. */
internal object ScaleFactors {
    fun read(reader: BitReader, channel: Channel) {
        val block = channel.block
        val factors = channel.scaleFactors
        factors.fill(0)
        val mode = reader.read(2)
        if (channel.index == 0) {
            when (mode) {
                0 -> readDeltas(reader, channel)
                1 -> readPlain(reader, channel)
                2 -> readDistances(reader, channel, ofLastFrame(channel), block.previousUnitCount)
                else -> readDeltasFrom(reader, channel, ofLastFrame(channel), block.previousUnitCount)
            }
        } else {
            val first = block.channels[0].scaleFactors
            when (mode) {
                0 -> readDeltas(reader, channel)
                1 -> readDistances(reader, channel, first, block.extensionUnit)
                2 -> readDeltasFrom(reader, channel, first, block.extensionUnit)
                else -> readDistances(reader, channel, ofLastFrame(channel), block.previousUnitCount)
            }
        }
        for (i in 0 until block.extensionUnit) if (factors[i] !in 0..31) throw Atrac9Exception("A scale factor is out of range.")
        System.arraycopy(factors, 0, channel.previousScaleFactors, 0, factors.size)
    }

    private fun ofLastFrame(channel: Channel): IntArray {
        if (channel.block.isFirstInSuperframe) throw Atrac9Exception("The first frame has no frame before it.")
        return channel.previousScaleFactors
    }

    private fun readPlain(reader: BitReader, channel: Channel) {
        val factors = channel.scaleFactors
        val bits = reader.read(2) + 2
        val base = if (bits < 5) reader.read(5) else 0
        for (i in 0 until channel.block.extensionUnit) factors[i] = reader.read(bits) + base
    }

    private fun readDeltas(reader: BitReader, channel: Channel) {
        val factors = channel.scaleFactors
        val units = channel.block.extensionUnit
        val weights = weights[reader.read(3)]
        val base = reader.read(5)
        readChain(reader, factors, reader.read(2) + 3, units)
        for (i in 0 until units) factors[i] += base - weights[i]
    }

    private fun readDistances(reader: BitReader, channel: Channel, baseline: IntArray, baselineUnits: Int) {
        val factors = channel.scaleFactors
        val book = HuffmanTables.signedScaleFactors[reader.read(2) + 2]!!
        val units = minOf(channel.block.extensionUnit, baselineUnits)
        for (i in 0 until units) factors[i] = (baseline[i] + BitReader.signed(book.read(reader), book.valueBits)) and 31
        for (i in units until channel.block.extensionUnit) factors[i] = reader.read(5)
    }

    private fun readDeltasFrom(reader: BitReader, channel: Channel, baseline: IntArray, baselineUnits: Int) {
        val factors = channel.scaleFactors
        val base = reader.read(5) - 16
        val bits = reader.read(2) + 1
        val units = minOf(channel.block.extensionUnit, baselineUnits)
        readChain(reader, factors, bits, units)
        for (i in 0 until units) factors[i] += base + baseline[i]
        for (i in units until channel.block.extensionUnit) factors[i] = reader.read(5)
    }

    /** The first number is stored as it is, each other one as distance to the one before. */
    private fun readChain(reader: BitReader, factors: IntArray, bits: Int, units: Int) {
        val book = HuffmanTables.unsignedScaleFactors[bits]!!
        val mask = (1 shl bits) - 1
        factors[0] = reader.read(bits)
        for (i in 1 until units) factors[i] = (factors[i - 1] + book.read(reader)) and mask
    }

    private val weights = arrayOf(
        intArrayOf(0, 0, 0, 1, 1, 2, 2, 2, 2, 2, 2, 3, 2, 3, 3, 4, 4, 4, 4, 4, 4, 5, 5, 6, 6, 7, 7, 8, 10, 12, 12, 12),
        intArrayOf(3, 2, 2, 1, 1, 1, 1, 1, 0, 1, 1, 1, 0, 0, 0, 1, 0, 1, 1, 1, 1, 1, 1, 2, 3, 3, 4, 5, 7, 10, 10, 10),
        intArrayOf(0, 2, 4, 5, 6, 6, 6, 6, 6, 6, 6, 6, 6, 6, 6, 6, 6, 6, 6, 6, 6, 6, 6, 7, 7, 7, 7, 8, 9, 12, 12, 12),
        intArrayOf(0, 1, 1, 2, 2, 2, 3, 3, 3, 3, 3, 4, 4, 4, 5, 5, 5, 6, 6, 6, 6, 7, 8, 8, 10, 11, 11, 12, 13, 13, 13, 13),
        intArrayOf(0, 2, 2, 3, 3, 4, 4, 5, 4, 5, 5, 5, 5, 6, 7, 8, 8, 8, 8, 9, 9, 9, 10, 10, 11, 12, 12, 13, 13, 14, 14, 14),
        intArrayOf(1, 1, 0, 0, 0, 0, 1, 0, 0, 1, 1, 1, 1, 1, 2, 2, 2, 2, 2, 3, 3, 3, 4, 4, 5, 6, 7, 7, 9, 11, 11, 11),
        intArrayOf(0, 5, 8, 10, 11, 11, 12, 12, 12, 13, 13, 13, 13, 13, 13, 13, 13, 13, 13, 13, 13, 13, 13, 13, 12, 12, 12, 12, 13, 15, 15, 15),
        intArrayOf(0, 2, 3, 4, 5, 6, 6, 7, 7, 8, 8, 8, 9, 9, 10, 10, 10, 11, 11, 11, 11, 11, 11, 12, 12, 12, 12, 13, 13, 15, 15, 15),
    )
}
