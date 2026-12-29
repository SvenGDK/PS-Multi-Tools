package com.psmultitools.app.tools.media

import android.net.Uri
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableLongStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.ui.unit.IntSize
import com.psmultitools.app.AppHost
import com.psmultitools.app.AppLog
import com.psmultitools.core.io.describe
import com.psmultitools.core.sound.PcmReader
import com.psmultitools.core.sound.SoundInfo
import com.psmultitools.core.text.t
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.currentCoroutineContext
import kotlinx.coroutines.delay
import kotlinx.coroutines.ensureActive
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import kotlin.math.abs
import kotlin.math.sqrt

/**
 * A sound or video that a [Player] can open.
 * @param key Tells sounds with the same name apart.
 * @param samples Opens an AT9 or WAV sound. Null for everything that Android plays itself.
 * @param address The file for Android, null when it is part of another file.
 */
internal class Playable(val key: String, val name: String, val isVideo: Boolean, val samples: (() -> PcmReader)?, val address: () -> Uri?)

/**
 * Plays one sound or video at a time. It belongs to a tool and not to its page, so nothing stops when the user folds or turns the device.
 * Everything happens on the main thread.
 * @param onEnd Runs at the end of a sound without repetition.
 * @param hasWave False for a page that does not show [wave].
 * @param onFailed Runs when the app cannot play a file. [error] has the reason.
 */
internal class Player(private val onEnd: () -> Unit = {}, private val hasWave: Boolean = true, private val onFailed: () -> Unit = {}) : PlayerEvents {
    private val focus = SoundFocus(::interrupt, ::play)
    private var engine: PlayerEngine? = null
    private var clock: Job? = null
    private var painter: Job? = null
    private var isReady = false

    /** Why the own reader could not open the sound. Android gets the file then. */
    private var firstError: Throwable? = null

    var item by mutableStateOf<Playable?>(null)
        private set

    /** Format of an AT9 or WAV sound, null for all others. */
    var info by mutableStateOf<SoundInfo?>(null)
        private set

    /** Loudness of equal parts of the sound from 0 to 1, null when it is not known. */
    var wave by mutableStateOf<FloatArray?>(null)
        private set
    var isPlaying by mutableStateOf(false)
        private set

    /** The place that is heard, in milliseconds. */
    var position by mutableLongStateOf(0)
        private set

    /** Length in milliseconds, 0 until it is known. */
    var duration by mutableLongStateOf(0)
        private set
    var error by mutableStateOf<String?>(null)
        private set

    /** True plays the loop of the file, or the whole sound, over and over. */
    var repeats by mutableStateOf(false)
        private set
    var videoSize by mutableStateOf<IntSize?>(null)
        private set

    /** True when this device plays only the sound of a video. */
    var isWithoutPicture by mutableStateOf(false)
        private set

    /** The place for videos. After a move it has to draw the same picture again. */
    val screen = VideoScreen(::start) { if (!isPlaying) engine?.seek(position) }

    /** Opens a file and closes the one before. */
    fun open(value: Playable, plays: Boolean = false) {
        close()
        item = value
        if (plays) play() else start()
        val samples = value.samples ?: return
        if (!hasWave) return
        painter = AppHost.scope.launch {
            wave = withContext(Dispatchers.IO) {
                try {
                    samples().use { waveOf(it) }
                } catch (error: CancellationException) {
                    throw error
                } catch (error: Exception) {
                    // The player itself tells the user what is wrong with the file.
                    AppLog.warn("Player", "No wave for ${value.name}", error)
                    null
                }
            }
        }
    }

    fun close() {
        release()
        painter?.cancel()
        screen.clear()
        item = null
        info = null
        wave = null
        position = 0
        duration = 0
        error = null
        videoSize = null
        isWithoutPicture = false
    }

    fun toggle() = if (isPlaying) pause() else play()

    fun play() {
        if (item == null || isPlaying) return
        if (!focus.take()) {
            error = t("Another app uses the loudspeaker. Try again when it has finished.")
            return
        }
        error = null
        isPlaying = true
        start()
        clock = AppHost.scope.launch {
            while (true) {
                engine?.let { position = it.position }
                delay(40)
            }
        }
    }

    fun pause() {
        focus.giveUp()
        interrupt()
    }

    fun seek(value: Long) {
        position = value.coerceIn(0, duration)
        engine?.seek(position)
    }

    fun repeat(isOn: Boolean) {
        repeats = isOn
        engine?.repeat(isOn)
    }

    /** Frees the loudspeaker and closes the file when the page is no longer visible. The place stays, so the user can go on later. */
    fun release() {
        if (isPlaying) engine?.let { position = it.position }
        pause()
        engine?.close()
        engine = null
        isReady = false
        screen.pause()
    }

    private fun interrupt() {
        if (!isPlaying) return
        isPlaying = false
        clock?.cancel()
        engine?.pause()
        focus.give()
    }

    /** Opens the file if necessary, and plays it if the user wants that. A video waits until there is a place for its picture. */
    private fun start() {
        val item = item ?: return
        val samples = item.samples
        val surface = screen.surface
        if (engine == null) {
            engine = when {
                samples != null -> SampleEngine(item.name, samples, position, repeats, this)
                item.isVideo && surface == null -> return
                else -> SystemEngine(item.name, item.address() ?: Uri.EMPTY, position, repeats, surface, this)
            }
        }
        if (isPlaying) engine?.play()
    }

    override fun onReady(engine: PlayerEngine, duration: Long, info: SoundInfo?) {
        if (engine !== this.engine) return
        isReady = true
        firstError = null
        this.duration = duration
        this.info = info
    }

    override fun onVideoSize(engine: PlayerEngine, width: Int, height: Int) {
        if (engine === this.engine) videoSize = IntSize(width, height)
    }

    override fun onNoPicture(engine: PlayerEngine) {
        if (engine === this.engine) isWithoutPicture = true
    }

    override fun onEnd(engine: PlayerEngine) {
        if (engine !== this.engine) return
        pause()
        position = 0
        // Android stays at the end of a file.
        if (engine is SystemEngine) engine.seek(0)
        onEnd()
    }

    override fun onFailure(engine: PlayerEngine, error: Throwable) {
        if (engine !== this.engine) return
        val item = item ?: return
        val address = item.address()
        if (engine is SampleEngine && !isReady && address != null) {
            // WAV files can contain formats that only Android knows.
            engine.close()
            firstError = error
            this.engine = SystemEngine(item.name, address, position, repeats, null, this).also { if (isPlaying) it.play() }
            return
        }
        AppLog.warn("Player", "${item.name} cannot be played", error)
        val reason = firstError ?: error
        firstError = null
        release()
        this.error = describe(reason)
        onFailed()
    }
}

/** Number of values in the picture of a sound. */
private const val WAVE_PARTS = 160

/** The loudest sample of equal parts of a sound. This reads only some parts of long sounds, so it takes less than a second. */
private suspend fun waveOf(reader: PcmReader): FloatArray? {
    if (reader.length == 0L) return null
    val samples = ShortArray(2048 * reader.channels)
    val wave = FloatArray(WAVE_PARTS)
    for (part in wave.indices) {
        currentCoroutineContext().ensureActive()
        val first = reader.length * part / WAVE_PARTS
        val count = (reader.length * (part + 1) / WAVE_PARTS - first).coerceIn(1, 2048).toInt()
        reader.seek(first)
        for (i in 0 until reader.read(samples, 0, count * reader.channels)) wave[part] = maxOf(wave[part], abs(samples[i].toInt()) / 32768f)
    }
    val loudest = wave.max()
    // The root keeps quiet parts visible.
    return if (loudest > 0) FloatArray(WAVE_PARTS) { sqrt(wave[it] / loudest) } else wave
}

/** Minutes and seconds, for example "1:24". Sounds of a few seconds also need tenths. */
internal fun clockText(time: Long, duration: Long): String {
    val seconds = time / 1000
    val end = (seconds % 60).toString().padStart(2, '0')
    val text = if (seconds >= 3600) "${seconds / 3600}:${(seconds / 60 % 60).toString().padStart(2, '0')}:$end" else "${seconds / 60}:$end"
    return if (duration in 1 until 10_000) "$text.${time % 1000 / 100}" else text
}
