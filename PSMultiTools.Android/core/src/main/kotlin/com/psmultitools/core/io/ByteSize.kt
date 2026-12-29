package com.psmultitools.core.io

import com.psmultitools.core.text.Texts
import com.psmultitools.core.text.t
import java.util.Locale

/** Readable texts for sizes, speeds and times. */
object ByteSize {
    /** 1536 becomes "1.50 KB". Units are based on 1024, as in the desktop program. */
    fun format(bytes: Long): String {
        if (bytes < 0) return "-" + format(-bytes)
        var value = bytes.toDouble()
        var unit = 0
        while (value >= 1024 && unit < 4) {
            value /= 1024
            unit++
        }
        val digits = if (unit == 0 || value >= 100) 0 else if (value >= 10) 1 else 2
        val locale = if (Texts.current.isRightToLeft) Locale.US else Texts.current.locale
        val number = String.format(locale, "%.${digits}f", value)
        return when (unit) {
            0 -> t("{0} B", number)
            1 -> t("{0} KB", number)
            2 -> t("{0} MB", number)
            3 -> t("{0} GB", number)
            else -> t("{0} TB", number)
        }
    }

    fun formatSpeed(bytesPerSecond: Double): String = t("{0}/s", format(bytesPerSecond.toLong()))

    /** Remaining time as "12 s", "3 min 05 s" or "1 h 20 min". */
    fun formatTime(seconds: Long): String = when {
        seconds < 60 -> t("{0} s", maxOf(1, seconds))
        seconds < 3600 -> t("{0} min {1} s", seconds / 60, (seconds % 60).toString().padStart(2, '0'))
        else -> t("{0} h {1} min", seconds / 3600, (seconds / 60 % 60).toString().padStart(2, '0'))
    }
}

/** Numbers with their word, to stand alone or in a list: "5 files, 2 folders". */
object Counts {
    fun files(count: Int): String = t(count, "{0} file", "{0} files", count)

    fun folders(count: Int): String = t(count, "{0} folder", "{0} folders", count)

    fun bytes(count: Long): String = t(count, "{0} byte", "{0} bytes", count)

    fun entries(count: Int): String = t(count, "{0} entry", "{0} entries", count)
}
