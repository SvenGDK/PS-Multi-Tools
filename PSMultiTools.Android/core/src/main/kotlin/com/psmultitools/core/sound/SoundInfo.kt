package com.psmultitools.core.sound

import com.psmultitools.core.io.StorageFile
import com.psmultitools.core.io.UserException
import com.psmultitools.core.io.u16le
import com.psmultitools.core.io.u32le
import com.psmultitools.core.text.Texts
import com.psmultitools.core.text.t

/** First and last sample of a part that is repeated. */
data class SampleRange(val first: Long, val last: Long)

/**
 * Format of a WAV or AT9 file.
 * @param bits Bits of a sample, 0 for ATRAC9.
 * @param samples Number of samples of each channel.
 * @param loop The part that is repeated, or null.
 */
data class SoundInfo(val codec: String, val channels: Int, val sampleRate: Int, val bits: Int, val samples: Long, val loop: SampleRange? = null) {
    val isAtrac9: Boolean get() = codec == ATRAC9

    /** Length in milliseconds. */
    val duration: Long get() = if (sampleRate > 0) samples * 1000 / sampleRate else 0

    /** Minutes and seconds up to a sample, for example "1:24". */
    fun clock(sample: Long): String {
        val seconds = if (sampleRate > 0) sample / sampleRate else 0
        return "${seconds / 60}:${(seconds % 60).toString().padStart(2, '0')}"
    }

    /** For example "ATRAC9, 2 channels, 48000 Hz, 1:24, loop from 0:03 to 1:20". */
    override fun toString(): String = Texts.listOf(
        listOf(
            codec, t(channels, "{0} channel", "{0} channels", channels), t("{0} Hz", sampleRate), clock(samples),
            loop?.let { t("loop from {0} to {1}", clock(it.first), clock(it.last + 1)) },
        ),
    )

    companion object {
        internal const val ATRAC9 = "ATRAC9"
        internal const val PCM = 1L
        internal const val FLOAT = 3L

        /** First four bytes of the long number that stands for ATRAC9. */
        private const val ATRAC9_CODEC = 0x47E142D2L

        fun read(file: StorageFile): SoundInfo = file.open().use { read(RiffFile.read(it, file.name), file.name) }

        /** 0xFFFE = the format is in the extension: 1 = PCM, 3 = fractions, 47E142D2 = ATRAC9. */
        internal fun codecOf(format: ByteArray): Long = format.u16le(0).let { tag -> if (tag == 0xFFFE && format.size >= 40) format.u32le(24) else tag.toLong() }

        internal fun read(file: RiffFile, name: String): SoundInfo {
            val format = file.format
            val channels = format.u16le(2)
            val rate = minOf(format.u32le(4), Int.MAX_VALUE.toLong()).toInt()
            val align = format.u16le(12)
            val bits = format.u16le(14)
            if (channels == 0 || rate == 0) throw UserException(t("{0} has an invalid sound format.", name))
            val codec = codecOf(format)
            if (codec == ATRAC9_CODEC) {
                val loop = file.loop?.takeIf { it.last >= it.first && it.first >= file.delay }?.let { SampleRange(it.first - file.delay, it.last - file.delay) }
                return SoundInfo(ATRAC9, channels, rate, 0, maxOf(0, file.samples), loop)
            }
            val label = when (codec) {
                PCM -> t("{0}-bit PCM", bits)
                FLOAT -> t("{0}-bit float", bits)
                else -> t("Format {0}", codec.toString(16).uppercase().padStart(4, '0'))
            }
            return SoundInfo(label, channels, rate, bits, if (align > 0) file.dataSize / align else 0, file.loop)
        }
    }
}
