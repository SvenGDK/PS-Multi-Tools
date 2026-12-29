package com.psmultitools.core.sound

import com.psmultitools.core.io.RandomSource
import com.psmultitools.core.io.UserException
import com.psmultitools.core.io.hasAt
import com.psmultitools.core.io.i32be
import com.psmultitools.core.io.readAt
import com.psmultitools.core.io.readUpTo
import com.psmultitools.core.io.u32le
import com.psmultitools.core.text.t

/**
 * The parts of a WAV or AT9 file. Both are RIFF files.
 * @param format Content of the "fmt " part.
 * @param samples Number of samples from the "fact" part, -1 when there is none.
 * @param delay Samples at the start that belong to the encoder, only in AT9 files.
 * @param loop First and last sample of the first loop as stored, or null.
 */
internal class RiffFile(val format: ByteArray, val samples: Long, val delay: Int, val loop: SampleRange?, val dataStart: Long, val dataSize: Long) {
    companion object {
        private const val FORMAT = 0x666D7420
        private const val FACT = 0x66616374
        private const val SAMPLER = 0x736D706C
        private const val DATA = 0x64617461

        /** Real files have less than ten parts. The limit ends files that are full of zeros. */
        private const val MAX_PARTS = 10_000

        fun read(source: RandomSource, name: String): RiffFile {
            val head = source.readUpTo(0, 12)
            if (!head.hasAt(0, "RIFF") || !head.hasAt(8, "WAVE")) throw UserException(t("{0} is not a WAV or AT9 file.", name))

            var format = ByteArray(0)
            var samples = -1L
            var dataStart = 0L
            var dataSize = -1L
            var delay = 0
            var loop: SampleRange? = null
            var position = 12L
            var parts = 0
            while (position + 8 <= source.size && parts++ < MAX_PARTS) {
                val part = source.readAt(position, 8)
                val id = part.i32be(0)
                val size = part.u32le(4)
                position += 8
                val content = if (id == FORMAT || id == FACT || id == SAMPLER) source.readUpTo(position, minOf(size, 256).toInt()) else ByteArray(0)
                when {
                    id == FORMAT -> format = content
                    id == FACT && content.size >= 4 -> {
                        samples = content.u32le(0)
                        delay = if (content.size >= 12) minOf(content.u32le(8), 1L shl 16).toInt() else 0
                    }
                    id == SAMPLER && content.size >= 60 && content.u32le(28) > 0 -> loop = SampleRange(content.u32le(44), content.u32le(48))
                    // Recording programs write 0 or the maximum when they are stopped too early.
                    id == DATA -> {
                        dataStart = position
                        dataSize = minOf(size, source.size - position)
                    }
                }
                position += size + (size and 1)
            }
            if (format.size < 16 || dataSize < 0) throw UserException(t("{0} has no sound data.", name))
            return RiffFile(format, samples, delay, loop, dataStart, dataSize)
        }
    }
}
