// Ported from LibProsperoPkg - A library for building and inspecting PS5 packages.
// Copyright (C) 2026 SvenGDK
// License: GNU General Public License, version 3
package com.psmultitools.core.builder

import com.psmultitools.core.extract.KrakenDecoder
import com.psmultitools.core.extract.KrakenResult

/** A block after packing. One object is used for many blocks. */
internal class PackedBlock {
    /** The packed bytes, or the block as it is. */
    val bytes = ByteArray(KrakenFormat.BLOCK_SIZE)
    var size = 0

    /** Packed size of the first half. */
    var firstSize = 0

    /** How both halves are stored, four bits for each one: 1 without the half in front, 2 literals are differences, 4 matches, 8 stored. */
    var kinds = 0

    private var streamSizes = IntArray(8)
    private var streamCount = 0

    /** Describes a block that is stored as it is. Its bytes are in [bytes] already. */
    fun store(size: Int) {
        this.size = size
        firstSize = minOf(size, KrakenFormat.HALF_SIZE)
        kinds = if (size > KrakenFormat.HALF_SIZE) STORED_HALF or (STORED_HALF shl 4) else STORED_HALF
        streamCount = 0
    }

    /** Takes the result of the encoder over. */
    fun take(encoder: KrakenEncoder, packed: ByteArray) {
        System.arraycopy(packed, 0, bytes, 0, encoder.size)
        size = encoder.size
        firstSize = encoder.firstSize
        kinds = kindOf(encoder.flags and 15) or (kindOf(encoder.flags shr 4) shl 4)
        streamCount = encoder.streamSizes.size
        if (streamSizes.size < streamCount) streamSizes = IntArray(streamCount)
        for (i in 0 until streamCount) streamSizes[i] = encoder.streamSizes[i]
    }

    /**
     * The two bytes of a stream size may not be on different pages. The publishing tools leave a byte free in front of a block when that would happen.
     * Returns the number of bytes to leave free for a block at [position] of the image, nearly always 0.
     */
    fun bytesInFront(position: Long): Int {
        var bytes = 0
        while ((0 until streamCount).any { (position + bytes + streamSizes[it]) % PAGE_SIZE == PAGE_SIZE - 1L }) bytes++
        return bytes
    }

    companion object {
        /** The console reads a package in pages of this size. */
        private const val PAGE_SIZE = 4096
        private const val STORED_HALF = 9

        /** The decoder has the same marks in another order. */
        private fun kindOf(flags: Int) = (flags and 3 shl 1) or (flags and KrakenDecoder.STARTS_NEW shr 2) or (flags and KrakenDecoder.STORED)
    }
}

/**
 * Packs single blocks of at most 256 KB, and stores the ones that do not get smaller. The packed form is only used when it gives the same bytes again.
 * One object belongs to one thread at a time. It needs about 28 MB.
 */
internal class BlockPacker {
    private val decoder = KrakenDecoder()
    private val encoder = KrakenEncoder(decoder.packed)
    private val again = ByteArray(KrakenFormat.BLOCK_SIZE)

    /** The block. The caller fills it before [pack]. */
    val data get() = encoder.data

    /** Packs the first [size] bytes of [data]. */
    fun pack(size: Int, result: PackedBlock) {
        if (size > SMALLEST_PACKED) {
            encoder.encode(size)
            if (isWorthwhile(size) && isRight(size)) {
                result.take(encoder, decoder.packed)
                return
            }
        }
        System.arraycopy(data, 0, result.bytes, 0, size)
        result.store(size)
    }

    /**
     * A packed block has to be at most 15/16 of its size. The size that counts is the one of the codec stream, which has five more bytes for the block and
     * three more for each half that is not a single coded array.
     */
    private fun isWorthwhile(size: Int): Boolean {
        val extra = 5 + (if (encoder.flags and NOT_AN_ARRAY != 0) 3 else 0) + (if (encoder.flags shr 4 and NOT_AN_ARRAY != 0) 3 else 0)
        return encoder.size + extra <= size * 15 shr 4
    }

    private fun isRight(size: Int): Boolean {
        if (decoder.decode(encoder.size, encoder.firstSize, encoder.flags, again, 0, size) != KrakenResult.Success) return false
        val data = data
        for (i in 0 until size) if (again[i] != data[i]) return false
        return true
    }

    private companion object {
        /** Blocks of at most this many bytes are never packed. */
        const val SMALLEST_PACKED = 256
        const val NOT_AN_ARRAY = KrakenDecoder.MATCHES or KrakenDecoder.STORED
    }
}
