package com.psmultitools.app.tools.media

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.media.AudioAttributes
import android.media.AudioFocusRequest
import android.media.AudioFormat
import android.media.AudioManager
import android.media.AudioTrack
import android.media.MediaPlayer
import android.net.Uri
import android.os.Handler
import android.os.Looper
import android.os.Process
import android.view.Surface
import androidx.core.content.ContextCompat
import com.psmultitools.app.AppHost
import com.psmultitools.app.AppLog
import com.psmultitools.app.jobs.Main
import com.psmultitools.core.io.UserException
import com.psmultitools.core.sound.PcmReader
import com.psmultitools.core.sound.SampleRange
import com.psmultitools.core.sound.SoundInfo
import com.psmultitools.core.text.t
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import java.io.Closeable
import java.io.IOException
import java.util.concurrent.LinkedBlockingQueue
import kotlin.concurrent.thread

/** Plays one sound or video. The main thread calls it, and its events arrive there. */
internal interface PlayerEngine {
    /** The place that is heard now, in milliseconds. */
    val position: Long

    fun play()

    fun pause()

    fun seek(position: Long)

    fun repeat(isOn: Boolean)

    /** Ends the sound and closes the file. */
    fun close()
}

internal interface PlayerEvents {
    /** @param duration Length in milliseconds, 0 when it is not known. */
    fun onReady(engine: PlayerEngine, duration: Long, info: SoundInfo?)

    fun onVideoSize(engine: PlayerEngine, width: Int, height: Int)

    /** The device cannot decode the picture of a video, only its sound. */
    fun onNoPicture(engine: PlayerEngine)

    fun onEnd(engine: PlayerEngine)

    fun onFailure(engine: PlayerEngine, error: Throwable)
}

/** Plays AT9 and WAV sounds. A thread of its own reads the samples and hands them to the loudspeaker. */
internal class SampleEngine(name: String, open: () -> PcmReader, start: Long, repeats: Boolean, private val events: PlayerEvents) : PlayerEngine {
    private val commands = LinkedBlockingQueue<(SampleFeeder) -> Unit>()

    @Volatile private var isClosed = false

    @Volatile override var position = start
        private set

    init {
        thread(name = "Sound") {
            try {
                Process.setThreadPriority(Process.THREAD_PRIORITY_AUDIO)
                open().use { reader -> SampleFeeder(reader, name, start, repeats).use { feed(reader.info, it) } }
            } catch (error: Throwable) {
                // Damaged files, a drive that is gone and too little memory all end here. The page shows the reason.
                Main.post { if (!isClosed) events.onFailure(this, error) }
            }
        }
    }

    private fun feed(info: SoundInfo, feeder: SampleFeeder) {
        Main.post { if (!isClosed) events.onReady(this, info.duration, info) }
        while (!isClosed) {
            val command = if (feeder.isPlaying) commands.poll() else commands.take()
            if (command != null) command(feeder) else if (feeder.step()) Main.post { if (!isClosed) events.onEnd(this) }
            // A jump that waits knows the place better.
            if (commands.isEmpty()) position = feeder.position
        }
    }

    override fun play() {
        commands += SampleFeeder::play
    }

    override fun pause() {
        commands += SampleFeeder::pause
    }

    override fun seek(position: Long) {
        commands += { it.seek(position) }
        this.position = position
    }

    override fun repeat(isOn: Boolean) {
        commands += { it.repeat(isOn) }
    }

    override fun close() {
        isClosed = true
        // Wakes up a thread that waits for the next command.
        commands += SampleFeeder::pause
    }
}

/** Writes samples to the loudspeaker and knows which one is heard. Only one thread may use it. */
private class SampleFeeder(private val reader: PcmReader, private val name: String, start: Long, repeats: Boolean) : Closeable {
    /** From [frame] on, the loudspeaker got the samples from [sample] on with the jumps of [loop]. */
    private class Part(val frame: Long, val sample: Long, val loop: SampleRange?)

    private val parts = ArrayDeque<Part>()
    private val block = ShortArray(maxOf(1, reader.sampleRate / BLOCKS_PER_SECOND) * reader.channels)
    private val silence = ShortArray(block.size)
    private var output: SampleOutput? = null
    private var failures = 0

    /** Frames since the last jump. */
    private var written = 0L

    /** The frame behind the last sample of the sound, -1 as long as there is more to read. */
    private var end = -1L

    var isPlaying = false
        private set

    val position: Long get() = heard() * 1000 / reader.sampleRate

    init {
        reader.loop = loopFor(repeats)
        seek(start)
    }

    fun play() {
        if (isPlaying) return
        isPlaying = true
        (output ?: SampleOutput.open(reader, name).also { output = it }).track.play()
    }

    fun pause() {
        isPlaying = false
        output?.track?.pause()
    }

    fun seek(position: Long) = jump(position * reader.sampleRate / 1000)

    fun repeat(isOn: Boolean) {
        val heard = heard()
        val waiting = (if (end < 0) written else end) - head()
        reader.loop = loopFor(isOn)
        // The samples that wait in the buffer belong to the old setting. Most times they are the right ones.
        if (end < 0 && placeAfter(heard, waiting, reader.loop) == reader.position) parts += Part(written, reader.position, reader.loop) else jump(heard)
    }

    /** Writes the next samples and waits until there is room for them. True at the end of the sound. */
    fun step(): Boolean {
        if (end < 0) {
            val count = reader.read(block)
            if (count > 0) {
                write(block, count)
                return false
            }
            end = written
        }
        // The last samples are still in the buffer. Silence keeps it running until they are heard.
        if (head() < end) {
            write(silence, silence.size)
            return false
        }
        pause()
        jump(0)
        return true
    }

    /** The loop of the file, or the whole sound when it has none. */
    private fun loopFor(repeats: Boolean): SampleRange? {
        if (!repeats) return null
        val whole = SampleRange(0, reader.length - 1)
        return reader.info.loop?.takeIf { it.first in 0..it.last && it.last <= whole.last } ?: whole
    }

    private fun jump(sample: Long) {
        reader.seek(sample)
        parts.clear()
        parts += Part(0, reader.position, reader.loop)
        written = 0
        end = -1
        output?.track?.run {
            pause()
            flush()
            if (this@SampleFeeder.isPlaying) play()
        }
    }

    private fun write(samples: ShortArray, count: Int) {
        val output = output ?: return
        if (output.write(samples, count)) {
            written += count / reader.channels
            return
        }
        // The sound output of the system has gone away, for example after a restart of its service.
        if (++failures > MOST_FAILURES) throw UserException(t("{0} could not be played.", name))
        val heard = heard()
        output.track.release()
        this.output = null
        isPlaying = false
        jump(heard)
        play()
    }

    /** Frames that were heard since the last jump. The system counts with 32 bits only. */
    private fun head(): Long {
        val track = output?.track ?: return 0
        return written - ((written - track.playbackHeadPosition) and 0xFFFFFFFFL)
    }

    private fun heard(): Long {
        val frame = if (end < 0) head() else minOf(head(), end)
        while (parts.size > 1 && parts[1].frame <= frame) parts.removeFirst()
        return parts.first().let { placeAfter(it.sample, frame - it.frame, it.loop) }
    }

    /** The place [count] samples later, with the same jumps as in the reader. */
    private fun placeAfter(sample: Long, count: Long, loop: SampleRange?): Long {
        val next = sample + count
        if (loop == null) return minOf(next, reader.length)
        val border = if (sample <= loop.last) loop.last + 1 else reader.length
        return if (next < border) next else loop.first + (next - border) % (loop.last - loop.first + 1)
    }

    override fun close() {
        output?.track?.run {
            pause()
            flush()
            release()
        }
        output = null
    }

    private companion object {
        const val BLOCKS_PER_SECOND = 50
        const val MOST_FAILURES = 3
    }
}

/** The loudspeaker for one sound. Phones take one, two, four, six or eight channels, this mixes all others to two. */
private class SampleOutput private constructor(val track: AudioTrack, private val mix: StereoMix?) {
    /** False when the system has closed the output. */
    fun write(samples: ShortArray, count: Int): Boolean {
        val shown = mix?.of(samples, count) ?: samples
        val size = if (mix == null) count else count / mix.channels * 2
        var done = 0
        while (done < size) {
            val written = track.write(shown, done, size - done)
            if (written <= 0) return false
            done += written
        }
        return true
    }

    companion object {
        /** Milliseconds that wait in the buffer. */
        private const val BUFFER = 300

        fun open(reader: PcmReader, name: String): SampleOutput {
            val places = when (reader.channels) {
                1 -> AudioFormat.CHANNEL_OUT_MONO
                2 -> AudioFormat.CHANNEL_OUT_STEREO
                4 -> AudioFormat.CHANNEL_OUT_QUAD
                6 -> AudioFormat.CHANNEL_OUT_5POINT1
                8 -> AudioFormat.CHANNEL_OUT_7POINT1_SURROUND
                else -> null
            }
            places?.let { create(reader.sampleRate, it) }?.let { return SampleOutput(it, null) }
            val track = create(reader.sampleRate, AudioFormat.CHANNEL_OUT_STEREO) ?: throw UserException(t("{0} could not be played.", name))
            return SampleOutput(track, StereoMix(reader.channels))
        }

        /** Null when the device does not support this rate or number of channels. */
        private fun create(sampleRate: Int, places: Int): AudioTrack? = try {
            val format = AudioFormat.Builder().setEncoding(AudioFormat.ENCODING_PCM_16BIT).setSampleRate(sampleRate).setChannelMask(places).build()
            val smallest = AudioTrack.getMinBufferSize(sampleRate, places, AudioFormat.ENCODING_PCM_16BIT)
            val size = (sampleRate.toLong() * BUFFER / 1000 * format.channelCount * 2).toInt()
            val track = AudioTrack.Builder().setAudioAttributes(SoundFocus.attributes).setAudioFormat(format).setBufferSizeInBytes(maxOf(size, smallest)).build()
            if (track.state == AudioTrack.STATE_INITIALIZED) {
                track
            } else {
                track.release()
                null
            }
        } catch (_: IllegalArgumentException) {
            null
        } catch (_: UnsupportedOperationException) {
            null
        }
    }
}

/** Mixes any number of channels to left and right. The order is the one of WAV files: left, right, center, bass, then pairs. */
private class StereoMix(val channels: Int) {
    private val left = FloatArray(channels)
    private val right = FloatArray(channels)
    private var mixed = ShortArray(0)

    init {
        for (channel in 0 until channels) {
            val isCenter = channel == 2 && channels != 4
            val isBass = channel == 3 && channels >= 6
            val volume = if (channels == 1 || channel < 2) 1f else if (isBass) 0f else 0.7f
            if (channels == 1 || isCenter || channel % 2 == 0) left[channel] = volume
            if (channels == 1 || isCenter || channel % 2 == 1) right[channel] = volume
        }
        // Loud sounds must not become louder than the format allows.
        for (side in listOf(left, right)) side.sum().let { sum -> for (i in side.indices) side[i] /= maxOf(1f, sum) }
    }

    fun of(samples: ShortArray, count: Int): ShortArray {
        val frames = count / channels
        if (mixed.size < frames * 2) mixed = ShortArray(frames * 2)
        for (frame in 0 until frames) {
            var l = 0f
            var r = 0f
            for (channel in 0 until channels) {
                val sample = samples[frame * channels + channel]
                l += sample * left[channel]
                r += sample * right[channel]
            }
            mixed[frame * 2] = l.toInt().toShort()
            mixed[frame * 2 + 1] = r.toInt().toShort()
        }
        return mixed
    }
}

/** Plays everything that Android itself knows: videos, and sounds in other formats. */
internal class SystemEngine(private val name: String, address: Uri, start: Long, repeats: Boolean, surface: Surface?, private val events: PlayerEvents) : PlayerEngine {
    private val player = MediaPlayer()

    /** Opening and closing can take long, so another thread does it, one after the other. */
    private val work = Dispatchers.IO.limitedParallelism(1)
    private var isReady = false
    private var isPlaying = false
    private var isClosed = false

    /** Where a jump goes that has not ended yet, or -1. */
    private var target = start

    override val position: Long get() = if (target >= 0 || !isReady) maxOf(0, target) else player.currentPosition.toLong()

    init {
        player.setAudioAttributes(SoundFocus.attributes)
        player.isLooping = repeats
        player.setSurface(surface)
        player.setOnPreparedListener { onReady() }
        player.setOnSeekCompleteListener { target = -1 }
        player.setOnVideoSizeChangedListener { _, width, height -> if (!isClosed && width > 0 && height > 0) events.onVideoSize(this, width, height) }
        player.setOnCompletionListener {
            isPlaying = false
            if (!isClosed) events.onEnd(this)
        }
        player.setOnInfoListener { _, what, _ ->
            if (what == MediaPlayer.MEDIA_INFO_VIDEO_NOT_PLAYING && !isClosed) events.onNoPicture(this)
            true
        }
        player.setOnErrorListener { _, what, extra ->
            AppLog.warn("Player", "$name: error $what, $extra")
            fail(null)
            true
        }
        AppHost.scope.launch(work) {
            try {
                player.setDataSource(AppHost.context, address)
                player.prepareAsync()
            } catch (error: Exception) {
                Main.post { fail(error) }
            }
        }
    }

    private fun onReady() {
        if (isClosed) return
        // This also shows the first picture of a video.
        player.seekTo(position, MediaPlayer.SEEK_CLOSEST)
        isReady = true
        if (isPlaying) player.start()
        events.onReady(this, maxOf(0, player.duration).toLong(), null)
    }

    private fun fail(error: Exception?) {
        if (isClosed) return
        isReady = false
        events.onFailure(this, if (error is SecurityException || error is IOException) error else UserException(t("{0} could not be played.", name)))
    }

    /** Videos need a surface. It can change while the video plays. */
    fun show(surface: Surface?) {
        if (!isClosed) player.setSurface(surface)
    }

    override fun play() {
        isPlaying = true
        if (isReady) player.start()
    }

    override fun pause() {
        isPlaying = false
        if (isReady && player.isPlaying) player.pause()
    }

    override fun seek(position: Long) {
        target = position
        if (isReady) player.seekTo(position, MediaPlayer.SEEK_CLOSEST)
    }

    override fun repeat(isOn: Boolean) {
        if (!isClosed) player.isLooping = isOn
    }

    override fun close() {
        if (isClosed) return
        isClosed = true
        if (isReady) player.setVolume(0f, 0f)
        AppHost.scope.launch(work) { player.release() }
    }
}

/** The right to use the loudspeaker. Another app that plays, a call and unplugged headphones stop the sound. */
internal class SoundFocus(private val onPause: () -> Unit, private val onContinue: () -> Unit) {
    private val manager = AppHost.context.getSystemService(AudioManager::class.java)
    private val request = AudioFocusRequest.Builder(AudioManager.AUDIOFOCUS_GAIN).setAudioAttributes(attributes).setOnAudioFocusChangeListener(::onChange, Handler(Looper.getMainLooper())).build()
    private var isHeld = false

    /** True while a call or a short sound of another app interrupts this one. */
    private var isInterrupted = false

    private val unplugged = object : BroadcastReceiver() {
        override fun onReceive(context: Context, intent: Intent) {
            onPause()
            // After a call, the sound must not go on through the loudspeaker.
            giveUp()
        }
    }

    /** False when another app does not give the loudspeaker away, for example during a call. */
    fun take(): Boolean {
        if (isHeld && !isInterrupted) return true
        if (manager.requestAudioFocus(request) != AudioManager.AUDIOFOCUS_REQUEST_GRANTED) return false
        isInterrupted = false
        if (!isHeld) ContextCompat.registerReceiver(AppHost.context, unplugged, IntentFilter(AudioManager.ACTION_AUDIO_BECOMING_NOISY), ContextCompat.RECEIVER_NOT_EXPORTED)
        isHeld = true
        return true
    }

    fun give() {
        // The sound goes on after an interruption, so the request has to stay.
        if (!isHeld || isInterrupted) return
        isHeld = false
        AppHost.context.unregisterReceiver(unplugged)
        manager.abandonAudioFocusRequest(request)
    }

    /** Also ends an interruption, because the user has stopped the sound or left the page. */
    fun giveUp() {
        isInterrupted = false
        give()
    }

    private fun onChange(change: Int) {
        when (change) {
            AudioManager.AUDIOFOCUS_GAIN -> if (isInterrupted) {
                isInterrupted = false
                onContinue()
            }
            AudioManager.AUDIOFOCUS_LOSS_TRANSIENT -> {
                isInterrupted = true
                onPause()
            }
            AudioManager.AUDIOFOCUS_LOSS -> {
                isInterrupted = false
                onPause()
                give()
            }
            // For AUDIOFOCUS_LOSS_TRANSIENT_CAN_DUCK the system itself makes the sound quieter for a moment.
        }
    }

    companion object {
        val attributes: AudioAttributes = AudioAttributes.Builder().setUsage(AudioAttributes.USAGE_MEDIA).setContentType(AudioAttributes.CONTENT_TYPE_MUSIC).build()
    }
}
