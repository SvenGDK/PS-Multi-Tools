package com.psmultitools.app

import android.content.Context
import android.os.Build
import android.util.Log
import com.psmultitools.core.text.Texts
import java.io.File
import java.io.IOException
import java.time.LocalDateTime
import java.time.format.DateTimeFormatter
import java.util.Locale
import java.util.concurrent.Executors

/** The log files of the app, one for each day. They stay on the device until the user shares one with a report. Their texts are in English. */
object AppLog {
    private const val KEPT = 10
    private val day = DateTimeFormatter.ofPattern("yyyyMMdd", Locale.ROOT)
    private val clock = DateTimeFormatter.ofPattern("HH:mm:ss.SSS", Locale.ROOT)
    private val worker = Executors.newSingleThreadExecutor { Thread(it, "log").apply { isDaemon = true } }

    @Volatile
    private var folder: File? = null

    /** The newest file, null before the first entry. */
    val newest: File? get() = files().firstOrNull()

    fun start(context: Context) {
        folder = File(context.filesDir, "logs")
        val usual = Thread.getDefaultUncaughtExceptionHandler()
        Thread.setDefaultUncaughtExceptionHandler { thread, error ->
            // The process ends right after this, so the entry cannot wait for the other thread.
            write(LocalDateTime.now(), "CRASH", "app", "The app has ended with an error", error)
            usual?.uncaughtException(thread, error)
        }
        info("app", "PS Multi Tools ${BuildConfig.VERSION_NAME} on Android ${Build.VERSION.RELEASE}, ${Build.MANUFACTURER} ${Build.MODEL}")
        worker.execute { files().drop(KEPT).forEach { it.delete() } }
    }

    fun info(tag: String, message: String, error: Throwable? = null) {
        Log.i(tag, message, error)
        add("INFO", tag, message, error)
    }

    fun warn(tag: String, message: String, error: Throwable? = null) {
        Log.w(tag, message, error)
        add("WARNING", tag, message, error)
    }

    fun error(tag: String, message: String, error: Throwable? = null) {
        Log.e(tag, message, error)
        add("ERROR", tag, message, error)
    }

    private fun add(level: String, tag: String, message: String, error: Throwable?) {
        val time = LocalDateTime.now()
        // The English words are only known for a short time.
        val english = message.lines().joinToString("\n", transform = Texts::inEnglish)
        worker.execute { write(time, level, tag, english, error) }
    }

    @Synchronized
    private fun write(time: LocalDateTime, level: String, tag: String, message: String, error: Throwable?) {
        val folder = folder ?: return
        val text = StringBuilder("${time.format(clock)} $level $tag: $message\n")
        if (error != null) {
            text.append(error.stackTraceToString())
            val own = error.message.orEmpty()
            if (Texts.inEnglish(own) != own) text.append("In English: ${Texts.inEnglish(own)}\n")
        }
        try {
            folder.mkdirs()
            File(folder, "psmt-${time.format(day)}.log").appendText(text.toString())
        } catch (_: IOException) {
            // Without space for the log, the app still has to work.
        }
    }

    private fun files(): List<File> = folder?.listFiles().orEmpty().filter { it.name.startsWith("psmt-") }.sortedByDescending { it.name }
}
