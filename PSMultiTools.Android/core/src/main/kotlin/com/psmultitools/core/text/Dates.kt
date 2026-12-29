package com.psmultitools.core.text

import java.time.Instant
import java.time.LocalDateTime
import java.time.ZoneId
import java.time.format.DateTimeFormatter
import java.time.format.FormatStyle

/** Dates and times for the user, in the language of the app. */
object Dates {
    /** Formats a time with or without its date. The app replaces this function, because only the system knows the clock and the calendar of the user. */
    @Volatile
    var format: (time: Instant, hasDate: Boolean) -> String = { time, hasDate ->
        val form = if (hasDate) DateTimeFormatter.ofLocalizedDateTime(FormatStyle.SHORT) else DateTimeFormatter.ofLocalizedTime(FormatStyle.SHORT)
        time.atZone(ZoneId.systemDefault()).format(form.withLocale(Texts.current.locale))
    }

    /** "29/12/2026, 15:14" */
    fun dateTime(time: Instant): String = format(time, true)

    fun dateTime(time: LocalDateTime): String = dateTime(time.atZone(ZoneId.systemDefault()).toInstant())

    /** @param time Milliseconds since 1970. */
    fun dateTime(time: Long): String = dateTime(Instant.ofEpochMilli(time))

    /** "15:14" */
    fun time(time: Instant = Instant.now()): String = format(time, false)
}
