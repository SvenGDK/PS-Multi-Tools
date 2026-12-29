// Translation of the LZRC decoder of libkirk and sign_np (tlzrc.c), https://github.com/swarzesherz/sign_np.
// Copyright (C) 2013 tpu, 2015 Hykem. License: GPL-3.0
// The model for this file was its copy in pkg2zip (pkg2zip_psp.c), https://github.com/lusid1/pkg2zip.
package com.psmultitools.core.packages

import com.psmultitools.core.io.i32be
import com.psmultitools.core.io.u8

/**
 * Decompresses LZRC, the compression in the disc images of PSP games from the PlayStation Store. It is a relative of LZMA: a range coder with
 * probabilities of eight bits, and matches whose length and distance are numbers with a tree for their count of bits.
 * One object is for one thread and any number of blocks.
 */
internal class Lzrc {
    /** The data does not have the form of LZRC. */
    class DamagedDataException : Exception()

    private var input = ByteArray(0)
    private var inputEnd = 0
    private var next = 0
    private var range = 0
    private var code = 0

    private val literals = ByteArray(8 * 256)
    private val matches = ByteArray(8 * 8)
    private val lengths = ByteArray(8 * LENGTH_ROW)
    private val distanceBits = ByteArray(9 * DISTANCE_ROW)
    private val distances = ByteArray(18 * 8)

    /** Decompresses a block and returns its size. */
    fun decode(data: ByteArray, count: Int, output: ByteArray): Int {
        if (count < 5 || count > data.size) throw DamagedDataException()
        val shift = data.u8(0)
        if (shift and 0x80 != 0) {
            // The block has no compression, only its size in front.
            val size = data.i32be(1)
            if (size < 0 || size > count - 5 || size > output.size) throw DamagedDataException()
            data.copyInto(output, 0, 5, 5 + size)
            return size
        }
        input = data
        inputEnd = count
        next = 5
        range = -1
        code = data.i32be(1)
        for (model in arrayOf(literals, matches, lengths, distanceBits, distances)) model.fill(HALF)

        var size = 0
        var state = 0
        var last = 0
        while (true) {
            if (bit(matches, state * 8) == 0) {
                if (state > 0) state--
                if (size == output.size) throw DamagedDataException()
                last = tree(literals, (last ushr shift and 7) * 256, 256) - 256
                output[size++] = last.toByte()
                continue
            }

            var lengthBits = 0
            while (lengthBits < 7 && bit(matches, state * 8 + 1 + lengthBits) == 1) lengthBits++
            val length = if (lengthBits == 0) 1 else number(lengths, state * LENGTH_ROW + (lengthBits - 1) * 4 + (size shl (lengthBits - 1) and 3), lengthBits)
            if (length == END) return size

            // Short matches are only useful with a short distance, so they have a small tree of their own.
            val isLong = length > 2
            val limit = if (isLong) 44 else 8
            val bits = tree(distanceBits, lengthBits * DISTANCE_ROW + (if (isLong) 7 else 0), limit) - limit
            if (bits > 17) throw DamagedDataException()
            val distance = if (bits == 0) 1 else number(distances, bits * 8, bits)
            if (distance > size || size + length + 1 > output.size) throw DamagedDataException()
            // Source and target may overlap, then the match repeats its start.
            for (i in 0..length) {
                output[size] = output[size - distance]
                size++
            }
            last = output.u8(size - 1)
            state = 6 + (size + 1 and 1)
        }
    }

    private fun refill() {
        if (range ushr 24 != 0) return
        // The last numbers can need more bytes than there are. What is in them does not matter then.
        if (next > inputEnd + 4) throw DamagedDataException()
        range = range shl 8
        code = code shl 8 or (if (next < inputEnd) input.u8(next) else 0)
        next++
    }

    private fun bit(model: ByteArray, index: Int): Int {
        refill()
        val chance = model.u8(index)
        val bound = (range ushr 8) * chance
        // Both numbers have no sign.
        if (code xor Int.MIN_VALUE < bound xor Int.MIN_VALUE) {
            range = bound
            model[index] = (chance - (chance shr 3) + 31).toByte()
            return 1
        }
        code -= bound
        range -= bound
        model[index] = (chance - (chance shr 3)).toByte()
        return 0
    }

    private fun tree(model: ByteArray, start: Int, limit: Int): Int {
        var number = 1
        while (number < limit) number = number * 2 + bit(model, start + number)
        return number
    }

    /** A number with a known highest bit. [bits] more bits follow: up to two with an own chance, then even ones, then three with own chances. */
    private fun number(model: ByteArray, start: Int, bits: Int): Int {
        var number = 1
        for (i in 0 until minOf(bits - 3, 2)) number = number * 2 + bit(model, start + 3)
        if (bits > 5) {
            refill()
            repeat(bits - 5) {
                range = range ushr 1
                number *= 2
                if (code xor Int.MIN_VALUE < range xor Int.MIN_VALUE) number++ else code -= range
            }
        }
        for (i in 0 until minOf(bits, 3)) number = number * 2 + bit(model, start + i)
        return number
    }

    private companion object {
        const val HALF: Byte = -0x80
        const val LENGTH_ROW = 31
        const val DISTANCE_ROW = 39

        /** This length marks the end of the data. */
        const val END = 255
    }
}
