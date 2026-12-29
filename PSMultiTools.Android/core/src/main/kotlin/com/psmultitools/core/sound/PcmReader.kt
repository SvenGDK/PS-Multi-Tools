package com.psmultitools.core.sound

import com.psmultitools.core.io.RandomSource
import com.psmultitools.core.io.StorageFile
import com.psmultitools.core.io.UserException
import com.psmultitools.core.io.i32le
import com.psmultitools.core.io.i64le
import com.psmultitools.core.io.readFully
import com.psmultitools.core.io.u16le
import com.psmultitools.core.io.u8
import com.psmultitools.core.text.t
import java.io.Closeable

/**
 * Sound as 16-bit samples, piece by piece, for example for the AudioTrack of Android. The channels take turns: left, right, left, right.
 * Only one thread at a time may use it.
 */
abstract class PcmReader internal constructor(private val source: RandomSource, val info: SoundInfo) : Closeable {
    val channels: Int get() = info.channels
    val sampleRate: Int get() = info.sampleRate

    /** Number of samples of each channel. */
    val length: Long get() = info.samples

    /** The sample that [read] continues with. */
    @Volatile var position = 0L
        private set

    /** The part that is repeated, for example the one of [info] or the whole sound. Null plays to the end. A part outside of the sound is ignored. */
    @Volatile var loop: SampleRange? = null
        set(value) {
            field = value?.takeIf { it.first in 0..it.last && it.last < length }
        }

    fun seek(sample: Long) {
        position = sample.coerceIn(0, length)
    }

    /** Fills the buffer and returns the number of values, or -1 at the end. The number is always a multiple of the channels. */
    fun read(buffer: ShortArray, offset: Int = 0, count: Int = buffer.size - offset): Int {
        val wanted = count / channels
        var done = 0
        while (done < wanted) {
            val loop = loop?.takeIf { position <= it.last }
            val end = if (loop != null) loop.last + 1 else length
            if (position >= end) {
                position = this.loop?.first ?: break
                continue
            }
            val part = decode(position, buffer, offset + done * channels, minOf((wanted - done).toLong(), end - position).toInt())
            position += part
            done += part
            if (loop != null && position == end) position = loop.first
        }
        return if (done == 0 && wanted > 0) -1 else done * channels
    }

    /** Writes up to [samples] samples of all channels to the target and returns how many there were, at least one. */
    protected abstract fun decode(sample: Long, target: ShortArray, offset: Int, samples: Int): Int

    override fun close() = source.close()

    companion object {
        /** Opens an AT9 or WAV file. */
        fun open(file: StorageFile): PcmReader = open(file.open(), file.name)

        /** Opens a sound that is not a file of its own, for example one in a resource file. The reader closes the source. */
        fun open(source: RandomSource, name: String): PcmReader {
            try {
                val parts = RiffFile.read(source, name)
                val info = SoundInfo.read(parts, name)
                return if (info.isAtrac9) Atrac9PcmReader(source, Atrac9Stream(source, name)) else WavePcmReader(source, info, parts, name)
            } catch (error: Exception) {
                source.close()
                throw error
            }
        }
    }
}

private class Atrac9PcmReader(source: RandomSource, private val stream: Atrac9Stream) : PcmReader(source, stream.info) {
    override fun decode(sample: Long, target: ShortArray, offset: Int, samples: Int): Int {
        stream.load(sample)
        val from = stream.indexOf(sample)
        val count = minOf(samples, stream.samples - from)
        for ((index, pcm) in stream.pcm.withIndex()) {
            var at = offset + index
            for (i in from until from + count) {
                target[at] = Atrac9File.rounded(pcm[i], 32768.0).toShort()
                at += channels
            }
        }
        return count
    }
}

/** Whole numbers with 8 to 32 bits and fractions with 32 or 64 bits. */
private class WavePcmReader(private val source: RandomSource, info: SoundInfo, private val parts: RiffFile, name: String) : PcmReader(source, info) {
    private val isFloat = SoundInfo.codecOf(parts.format) == SoundInfo.FLOAT
    private val frame = parts.format.u16le(12)
    private val bytes = frame / info.channels
    private val buffer: ByteArray

    init {
        val isKnown = if (isFloat) bytes == 4 || bytes == 8 else SoundInfo.codecOf(parts.format) == SoundInfo.PCM && bytes in 1..4
        if (!isKnown || frame != bytes * info.channels) throw UserException(t("{0} could not be played.", name))
        buffer = ByteArray(maxOf(1, (1 shl 16) / frame) * frame)
    }

    override fun decode(sample: Long, target: ShortArray, offset: Int, samples: Int): Int {
        val count = minOf(samples, buffer.size / frame)
        source.readFully(parts.dataStart + sample * frame, buffer, 0, count * frame)
        for (i in 0 until count * channels) target[offset + i] = value(i * bytes).toShort()
        return count
    }

    private fun value(at: Int): Int = when {
        isFloat && bytes == 4 -> Atrac9File.rounded(java.lang.Float.intBitsToFloat(buffer.i32le(at)) * 32768.0, 32768.0)
        isFloat -> Atrac9File.rounded(java.lang.Double.longBitsToDouble(buffer.i64le(at)) * 32768.0, 32768.0)
        bytes == 1 -> (buffer.u8(at) - 128) shl 8
        // The highest bytes are the last ones.
        else -> buffer.u16le(at + bytes - 2)
    }
}
