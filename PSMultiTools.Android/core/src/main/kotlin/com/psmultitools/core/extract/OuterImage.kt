// Ported from LibProsperoPkg - A library for building and inspecting PS5 packages.
// Copyright (C) 2026 SvenGDK. License: GPL-3.0
package com.psmultitools.core.extract

import com.psmultitools.core.io.RandomSource
import com.psmultitools.core.io.readFully
import com.psmultitools.core.text.mark
import com.psmultitools.core.text.t

/**
 * The outer image of a PS5 package without its encryption. Its superblock is behind the files. The sector of a block is its number, and all blocks
 * except the ones of the packed inner image have an additional bit in it. The image of a fake-signed package is not encrypted.
 * Several threads can read at the same time.
 * @param source The image as it is in the package.
 * @property size Size of the image, whole blocks.
 * @param superblock Number of the superblock. It is never encrypted.
 * @param keys The keys for the data and for the tweak, null for an image without encryption.
 * @param digests A digest with 32 bytes for each block, null when the package has none.
 */
internal class OuterImage(
    private val source: RandomSource, override val size: Long, private val superblock: Long, private val keys: Pair<ByteArray, ByteArray>?, private val digests: RandomSource?,
) : RandomSource {
    private class Work(keys: Pair<ByteArray, ByteArray>?) {
        val cipher = keys?.let { SectorCipher(it.first, it.second) }
        val input = if (keys == null) null else ByteArray(BLOCKS_AT_ONCE * BLOCK_SIZE)
        val hasher = Sha3()
        val digest = ByteArray(Sha3.SIZE)
        val expected = ByteArray(BLOCKS_AT_ONCE * Sha3.SIZE)
    }

    private val works = Pool { Work(keys) }
    private val cache = BlockCache(CACHED_BLOCKS, BLOCK_SIZE) { number, target -> readBlocks(number, 1, target, 0) }

    /** The blocks of the packed inner image. The file system tells where they are, and it can be read before they are known. */
    @Volatile var innerBlocks: LongRange = LongRange.EMPTY
        set(value) {
            field = value
            cache.clear()
        }

    override fun read(position: Long, buffer: ByteArray, offset: Int, count: Int): Int {
        if (position < 0 || position >= size) throw DamagedImageException(t(mark("LibProsperoPkg", "Block {0} is outside of the image."), position / BLOCK_SIZE))
        val wanted = minOf(count.toLong(), size - position).toInt()
        if (keys == null && digests == null) {
            source.readFully(position, buffer, offset, wanted)
            return wanted
        }
        var done = 0
        while (done < wanted) {
            val number = (position + done) / BLOCK_SIZE
            val inside = ((position + done) % BLOCK_SIZE).toInt()
            val part: Int
            if (inside == 0 && wanted - done >= BLOCK_SIZE) {
                val blocks = minOf((wanted - done) / BLOCK_SIZE, BLOCKS_AT_ONCE)
                part = blocks * BLOCK_SIZE
                readBlocks(number, blocks, buffer, offset + done)
            } else {
                part = minOf(BLOCK_SIZE - inside, wanted - done)
                cache.copy(number, inside, buffer, offset + done, part)
            }
            done += part
        }
        return wanted
    }

    private fun readBlocks(first: Long, count: Int, target: ByteArray, offset: Int) = works.use { work ->
        val input = work.input ?: target
        val start = if (work.input == null) offset else 0
        source.readFully(first * BLOCK_SIZE, input, start, count * BLOCK_SIZE)
        if (work.cipher != null) {
            for (i in 0 until count) {
                val number = first + i
                val at = i * BLOCK_SIZE
                if (number == superblock) System.arraycopy(input, at, target, offset + at, BLOCK_SIZE)
                else work.cipher.decrypt(if (number in innerBlocks) number else number or OUTSIDE, BLOCK_SIZE, input, at, BLOCK_SIZE, target, offset + at)
            }
        }
        if (digests != null) {
            digests.readFully(first * Sha3.SIZE, work.expected, 0, count * Sha3.SIZE)
            for (i in 0 until count) {
                work.hasher.hash(target, offset + i * BLOCK_SIZE, BLOCK_SIZE, work.digest)
                if (!isDigest(work.digest, work.expected, i)) throw DamagedImageException(t(mark("LibProsperoPkg", "Block {0} of the image is damaged."), first + i))
            }
        }
    }

    companion object {
        const val BLOCK_SIZE = 0x10000

        /** This bit is in the sector numbers of all blocks outside of the packed inner image. */
        private const val OUTSIDE = 0x800000000000L
        private const val BLOCKS_AT_ONCE = 8

        /** Packed blocks do not start at the start of a block here, so two of them often share one. */
        private const val CACHED_BLOCKS = 32

        /** The digests are stored with their last byte first. */
        fun isDigest(digest: ByteArray, stored: ByteArray, number: Int): Boolean = digest.indices.all { digest[it] == stored[(number + 1) * Sha3.SIZE - 1 - it] }
    }
}
