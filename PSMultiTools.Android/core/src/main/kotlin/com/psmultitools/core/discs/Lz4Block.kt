package com.psmultitools.core.discs

import com.psmultitools.core.io.FormatException
import com.psmultitools.core.io.i32le
import com.psmultitools.core.io.putU16le
import com.psmultitools.core.io.u16le
import com.psmultitools.core.io.u8
import com.psmultitools.core.text.t

/** LZ4 blocks without frame, as used in ZSO files and in version 2 of CSO. */
object Lz4Block {
    /**
     * Decompresses a block. Stops when the target is full, because padding may follow the block.
     * @return Number of bytes written.
     */
    fun decompress(source: ByteArray, sourceOffset: Int, sourceCount: Int, target: ByteArray, targetOffset: Int, targetCount: Int): Int {
        val sourceEnd = sourceOffset + sourceCount
        val targetEnd = targetOffset + targetCount
        var from = sourceOffset
        var to = targetOffset
        while (from < sourceEnd && to < targetEnd) {
            val token = source.u8(from++)
            var literals = token ushr 4
            if (literals == 15) {
                while (true) {
                    if (from >= sourceEnd) throw damaged()
                    val more = source.u8(from++)
                    literals += more
                    if (more != 255) break
                }
            }
            if (literals > sourceEnd - from) throw damaged()
            val copy = minOf(literals, targetEnd - to)
            System.arraycopy(source, from, target, to, copy)
            from += literals
            to += copy
            if (from >= sourceEnd || to == targetEnd) break

            if (from + 2 > sourceEnd) throw damaged()
            val distance = source.u16le(from)
            from += 2
            if (distance == 0 || distance > to - targetOffset) throw damaged()
            var length = token and 15
            if (length == 15) {
                while (true) {
                    if (from >= sourceEnd) throw damaged()
                    val more = source.u8(from++)
                    length += more
                    if (more != 255) break
                }
            }
            length = minOf(length + Lz4Encoder.MIN_MATCH, targetEnd - to)
            // The copied part may overlap itself, that repeats a short pattern.
            var done = 0
            while (done < length) {
                val part = minOf(distance + done, length - done)
                System.arraycopy(target, to - distance, target, to + done, part)
                done += part
            }
            to += length
        }
        return to - targetOffset
    }

    /**
     * Compresses a block of up to 256 KB.
     * @param level 1 (fast) to 9 (small).
     * @return Size of the compressed block, or 0 when it does not fit into the target.
     */
    fun compress(source: ByteArray, target: ByteArray, level: Int = 9): Int = Lz4Encoder(source.size, level).compress(source, 0, source.size, target, 0, target.size)

    private fun damaged() = FormatException(t("The compressed block is damaged."))
}

/** Compresses many blocks with the same tables. Not for use from several threads. */
internal class Lz4Encoder(maxBlock: Int, level: Int) {
    private val heads = IntArray(1 shl HASH_BITS)
    private val chain = IntArray(maxOf(1, maxBlock))
    private val depth = 1 shl level.coerceIn(1, 12)
    private var inserted = 0

    private var source = ByteArray(0)
    private var start = 0
    private var size = 0

    /** Place of the match that [findMatch] found last. */
    private var match = -1

    private var target = ByteArray(0)
    private var targetEnd = 0
    private var to = 0

    /** Size of the compressed block, or 0 when it does not fit into the space of the target. */
    fun compress(source: ByteArray, sourceOffset: Int, count: Int, target: ByteArray, targetOffset: Int, space: Int): Int {
        require(count <= chain.size) { "The block is larger than announced." }
        this.source = source
        start = sourceOffset
        size = count
        this.target = target
        to = targetOffset
        targetEnd = targetOffset + space
        heads.fill(-1)
        inserted = 0
        var anchor = 0
        var position = 0
        while (position < size - LAST_MATCH) {
            var length = findMatch(position)
            if (length < MIN_MATCH) {
                position++
                continue
            }
            var from = match
            // A longer match one byte later is usually the better choice.
            while (position + 1 < size - LAST_MATCH) {
                val better = findMatch(position + 1)
                if (better <= length) break
                position++
                length = better
                from = match
            }
            if (!write(anchor, position - anchor, position - from, length)) return 0
            position += length
            anchor = position
        }
        return if (write(anchor, size - anchor, 0, 0)) to - targetOffset else 0
    }

    private fun findMatch(position: Int): Int {
        val source = source
        val start = start
        while (inserted <= position) {
            val slot = (source.i32le(start + inserted) * HASH_FACTOR) ushr (32 - HASH_BITS)
            chain[inserted] = heads[slot]
            heads[slot] = inserted++
        }

        var best = 0
        var tries = depth
        val limit = size - LAST_LITERALS - position
        val here = start + position
        match = -1
        var candidate = chain[position]
        while (candidate >= 0 && position - candidate <= MAX_DISTANCE && tries-- > 0) {
            val there = start + candidate
            if (best == 0 || (best < limit && source[there + best] == source[here + best])) {
                var length = 0
                while (length < limit && source[there + length] == source[here + length]) length++
                if (length > best) {
                    best = length
                    match = candidate
                }
            }
            candidate = chain[candidate]
        }
        return best
    }

    /** Writes literals and a match. A length of 0 writes the end of the block. False when the target is full. */
    private fun write(literalStart: Int, literals: Int, distance: Int, length: Int): Boolean {
        val extra = length - MIN_MATCH
        if (to + 1 + extraBytes(literals) + literals + (if (length > 0) 2 + extraBytes(extra) else 0) > targetEnd) return false
        val token = to++
        target[token] = (minOf(literals, 15) shl 4).toByte()
        writeLength(literals)
        System.arraycopy(source, start + literalStart, target, to, literals)
        to += literals
        if (length == 0) return true
        target.putU16le(to, distance)
        to += 2
        target[token] = (target.u8(token) or minOf(extra, 15)).toByte()
        writeLength(extra)
        return true
    }

    private fun extraBytes(length: Int): Int = if (length < 15) 0 else (length - 15) / 255 + 1

    private fun writeLength(length: Int) {
        if (length < 15) return
        var left = length - 15
        while (left >= 255) {
            target[to++] = -1
            left -= 255
        }
        target[to++] = left.toByte()
    }

    companion object {
        const val MIN_MATCH = 4
        private const val HASH_BITS = 14
        private const val HASH_FACTOR = -1640531535
        private const val MAX_DISTANCE = 65535

        // Rules of the format: the last five bytes are literals and the last match starts at least twelve bytes before the end.
        private const val LAST_LITERALS = 5
        private const val LAST_MATCH = 12
    }
}
