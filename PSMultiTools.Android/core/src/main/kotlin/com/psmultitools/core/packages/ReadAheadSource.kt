package com.psmultitools.core.packages

import com.psmultitools.core.io.RandomSource
import com.psmultitools.core.io.readFully

/**
 * Keeps the last blocks of a source, because the headers of a package are read in many small pieces. Without it a package on a web server would need
 * a request for each of them. Large pieces go directly to the source.
 */
internal class ReadAheadSource private constructor(private val source: RandomSource) : RandomSource {
    private val blocks = object : LinkedHashMap<Long, ByteArray>(MOST_BLOCKS * 2, 0.75f, true) {
        override fun removeEldestEntry(eldest: Map.Entry<Long, ByteArray>): Boolean = size > MOST_BLOCKS
    }

    override val size: Long = source.size

    override fun read(position: Long, buffer: ByteArray, offset: Int, count: Int): Int {
        if (position >= size) return -1
        if (count >= BLOCK) return source.read(position, buffer, offset, count)
        val number = position / BLOCK
        val inside = (position % BLOCK).toInt()
        val block = synchronized(blocks) {
            blocks[number] ?: ByteArray(minOf(BLOCK.toLong(), size - number * BLOCK).toInt()).also {
                source.readFully(number * BLOCK, it)
                blocks[number] = it
            }
        }
        val part = minOf(count, block.size - inside)
        block.copyInto(buffer, offset, inside, inside + part)
        return part
    }

    override fun close() = source.close()

    companion object {
        private const val BLOCK = 1 shl 16
        private const val MOST_BLOCKS = 16

        /** A source that keeps its blocks already stays as it is. */
        fun of(source: RandomSource): ReadAheadSource = source as? ReadAheadSource ?: ReadAheadSource(source)
    }
}
