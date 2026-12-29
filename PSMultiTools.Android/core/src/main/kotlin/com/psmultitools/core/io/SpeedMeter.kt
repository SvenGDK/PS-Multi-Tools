package com.psmultitools.core.io

import com.psmultitools.core.text.Texts
import com.psmultitools.core.text.t

/** Amount, speed and remaining time of a job, measured over the last seconds. */
class SpeedMeter {
    private class Point(val time: Long, val moved: Long, val fraction: Double)

    private val points = ArrayDeque<Point>()
    private var last = 0L
    private var moved = 0L

    /**
     * The text for the user, for example "1.20 GB of 4.35 GB, 38.1 MB/s, 1 min 24 s left". It gets better when the calls come about once per second.
     * The text is empty for jobs that count files and for small amounts. A job that measures these values itself keeps its own text.
     * @param now The time in milliseconds.
     */
    fun describe(progress: JobProgress, now: Long = System.nanoTime() / 1_000_000): String {
        val fraction = progress.fraction ?: return ""
        if (progress.amount != null) return progress.amount
        if (progress.total < SMALLEST) return ""
        // The next part of a job counts from zero again.
        if (points.isNotEmpty()) moved += if (progress.done < last) progress.done else progress.done - last
        last = progress.done
        points += Point(now, moved, fraction)
        while (points.size > 2 && now - points.first().time > WINDOW) points.removeFirst()
        val first = points.first()
        val seconds = (now - first.time) / 1000.0
        val speed = if (seconds < 1) 0.0 else (moved - first.moved) / seconds
        val left = if (seconds < 3 || fraction <= first.fraction || fraction >= 1) null else (1 - fraction) / (fraction - first.fraction) * seconds
        return Texts.listOf(
            listOf(
                t("{0} of {1}", ByteSize.format(progress.done), ByteSize.format(progress.total)),
                if (speed >= 1) ByteSize.formatSpeed(speed) else null,
                left?.let { t("{0} left", ByteSize.formatTime(it.toLong())) },
            ),
        )
    }

    private companion object {
        const val SMALLEST = 1L shl 20
        const val WINDOW = 10_000
    }
}
