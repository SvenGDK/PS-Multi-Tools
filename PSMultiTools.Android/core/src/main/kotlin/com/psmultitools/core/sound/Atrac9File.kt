package com.psmultitools.core.sound

import com.psmultitools.core.io.Operation
import com.psmultitools.core.io.RandomSource
import com.psmultitools.core.io.StorageFile
import com.psmultitools.core.io.StorageFolder
import com.psmultitools.core.io.UserException
import com.psmultitools.core.io.putI32le
import com.psmultitools.core.io.readFully
import com.psmultitools.core.io.requireSpace
import com.psmultitools.core.io.write
import com.psmultitools.core.sound.atrac9.Atrac9Config
import com.psmultitools.core.sound.atrac9.Atrac9Decoder
import com.psmultitools.core.sound.atrac9.Atrac9Exception
import com.psmultitools.core.text.mark
import com.psmultitools.core.text.t

/** Sample format of a WAV file. */
enum class WaveFormat(private val text: String, internal val bytes: Int) {
    Pcm16(mark("16-bit"), 2),
    Pcm24(mark("24-bit"), 3),
    Float32(mark("32-bit float"), 4),
    ;

    val label: String get() = t(text)
}

/** ATRAC9 sound (.at9), for example the home screen music snd0.at9 of PS4 and PS5. */
class Atrac9File private constructor(private val file: StorageFile, val info: SoundInfo) {
    /** Writes a WAV file. Loop points are kept. */
    fun saveWave(folder: StorageFolder, name: String, format: WaveFormat, operation: Operation): StorageFile = file.open().use { source ->
        val stream = Atrac9Stream(source, file.name)
        val length = stream.info.samples
        if (length == 0L) throw UserException(t("{0} has no sound data.", file.name))
        val size = length * stream.info.channels * format.bytes
        if (size > MAX_WAVE) throw UserException(t("The sound is too long for a WAV file."))
        folder.requireSpace(size)
        folder.write(name) { output ->
            output.write(waveHeader(stream.info, format, size))
            val frame = stream.info.channels * format.bytes
            val block = ByteArray(stream.samples * frame)
            var position = 0L
            while (position < length) {
                stream.load(position)
                val from = stream.indexOf(position)
                val count = minOf(stream.samples - from.toLong(), length - position).toInt()
                output.write(block, 0, encode(stream.pcm, from, count, format, block))
                position += count
                operation.report(position * frame, size)
            }
            if (size % 2 != 0L) output.write(0)
        }
    }

    private fun waveHeader(info: SoundInfo, format: WaveFormat, size: Long): ByteArray {
        val loop = info.loop
        val header = ByteArray(if (loop == null) 44 else 112)
        var at = 0

        fun text(value: String) {
            value.forEach { header[at++] = it.code.toByte() }
        }

        fun numbers(vararg values: Long) {
            for (value in values) {
                header.putI32le(at, value.toInt())
                at += 4
            }
        }

        fun pair(low: Int, high: Int) = numbers(low.toLong() or (high.toLong() shl 16))

        val frame = info.channels * format.bytes
        text("RIFF")
        numbers(header.size - 8 + size + size % 2)
        text("WAVEfmt ")
        numbers(16)
        pair(if (format == WaveFormat.Float32) 3 else 1, info.channels)
        numbers(info.sampleRate.toLong(), info.sampleRate.toLong() * frame)
        pair(frame, format.bytes * 8)
        if (loop != null) {
            // Sampler part with one loop: nine numbers, then id, type, first and last sample, fraction and count.
            text("smpl")
            numbers(60, 0, 0, 1_000_000_000L / info.sampleRate, 60, 0, 0, 0, 1, 0, 0, 0, loop.first, loop.last, 0, 0)
        }
        text("data")
        numbers(size)
        return header
    }

    /** Writes samples into the block, the channels take turns. Returns the number of bytes. */
    private fun encode(pcm: Array<DoubleArray>, from: Int, count: Int, format: WaveFormat, block: ByteArray): Int {
        val step = pcm.size * format.bytes
        for ((index, channel) in pcm.withIndex()) {
            var at = index * format.bytes
            for (i in from until from + count) {
                val sample = channel[i]
                when (format) {
                    WaveFormat.Pcm16 -> {
                        val value = rounded(sample, 32768.0)
                        block[at] = value.toByte()
                        block[at + 1] = (value shr 8).toByte()
                    }
                    WaveFormat.Pcm24 -> {
                        val value = rounded(sample * 256, 8388608.0)
                        block[at] = value.toByte()
                        block[at + 1] = (value shr 8).toByte()
                        block[at + 2] = (value shr 16).toByte()
                    }
                    WaveFormat.Float32 -> block.putI32le(at, java.lang.Float.floatToRawIntBits((sample / 32768).toFloat()))
                }
                at += step
            }
        }
        return count * step
    }

    companion object {
        /** The sizes in a WAV file have 32 bits. */
        private const val MAX_WAVE = 0xFFFFFFFFL - 1024

        fun open(file: StorageFile): Atrac9File = file.open().use { source ->
            val parts = RiffFile.read(source, file.name)
            val info = SoundInfo.read(parts, file.name)
            settings(parts, info, file.name)
            Atrac9File(file, info)
        }

        /** Four bytes for the decoder. They follow the version at the end of the format. */
        internal fun settings(parts: RiffFile, info: SoundInfo, name: String): ByteArray {
            if (!info.isAtrac9 || parts.format.size < 48) throw UserException(t("{0} is not an AT9 file.", name))
            return parts.format.copyOfRange(44, 48)
        }

        /** The nearest whole number, at most [limit] - 1 and at least -[limit]. */
        internal fun rounded(sample: Double, limit: Double): Int = Math.floor(sample + 0.5).coerceIn(-limit, limit - 1).toInt()
    }
}

/** Decodes the superframe that has a certain sample. The samples are counted without the delay at the start of the file. */
internal class Atrac9Stream(private val source: RandomSource, private val name: String) {
    private val parts = RiffFile.read(source, name)
    private val header = SoundInfo.read(parts, name)
    private val config = guarded { Atrac9Config(Atrac9File.settings(parts, header, name)) }
    private val decoder = Atrac9Decoder(config)
    private val frames = parts.dataSize / config.superframeBytes

    /** Samples in a superframe. */
    val samples: Int = config.superframeSamples

    /** The format as the decoder has it. The header of the file can say something else. */
    val info: SoundInfo = header.copy(channels = config.channelCount, sampleRate = config.sampleRate, samples = minOf(header.samples, maxOf(0, frames * samples - parts.delay)))

    /** The decoded samples of each channel. */
    val pcm: Array<DoubleArray> = Array(config.channelCount) { DoubleArray(samples) }

    private val frame = ByteArray(config.superframeBytes)
    private var current = -1L

    // Many short reads are slow, so several superframes are read together.
    private val framesPerRead = maxOf(1, READ_SIZE / frame.size)
    private val buffer = ByteArray(framesPerRead * frame.size)
    private var firstBuffered = 0L
    private var buffered = 0

    /** Place of a sample in [pcm]. */
    fun indexOf(sample: Long): Int = ((sample + parts.delay) % samples).toInt()

    fun load(sample: Long) {
        val wanted = (sample + parts.delay) / samples
        if (wanted == current) return
        val isNext = wanted == current + 1
        current = -1
        if (!isNext) {
            // Superframes overlap: after a jump the one before the wanted one is decoded, too.
            decoder.reset()
            if (wanted > 0) decode(wanted - 1)
        }
        decode(wanted)
        current = wanted
    }

    private fun decode(index: Long) {
        if (index !in firstBuffered until firstBuffered + buffered) {
            val count = minOf(framesPerRead.toLong(), frames - index).toInt()
            buffered = 0
            source.readFully(parts.dataStart + index * frame.size, buffer, 0, count * frame.size)
            firstBuffered = index
            buffered = count
        }
        System.arraycopy(buffer, (index - firstBuffered).toInt() * frame.size, frame, 0, frame.size)
        guarded { decoder.decode(frame, pcm) }
    }

    private inline fun <R> guarded(block: () -> R): R = try {
        block()
    } catch (error: Atrac9Exception) {
        throw UserException(t("{0} is damaged and cannot be decoded.", name), error)
    }

    private companion object {
        const val READ_SIZE = 1 shl 17
    }
}
