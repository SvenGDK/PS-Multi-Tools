package com.psmultitools.core.text

import org.junit.Assert.assertEquals
import org.junit.Test
import java.time.Instant
import java.time.LocalDateTime
import java.time.ZoneId

class DatesTest {
    private val time = LocalDateTime.of(2026, 12, 29, 15, 14)

    @Test
    fun `all forms of a time lead to the same text`() {
        val moment = time.atZone(ZoneId.systemDefault()).toInstant()
        assertEquals("12/29/26, 3:14 PM", Dates.dateTime(time).replace('\u202F', ' '))
        assertEquals(Dates.dateTime(time), Dates.dateTime(moment))
        assertEquals(Dates.dateTime(time), Dates.dateTime(moment.toEpochMilli()))
        assertEquals("3:14 PM", Dates.time(moment).replace('\u202F', ' '))
    }

    @Test
    fun `the app can use the clock of the system`() {
        val usual = Dates.format
        try {
            Dates.format = { time, hasDate -> "$time $hasDate" }
            assertEquals("1970-01-01T00:00:00Z true", Dates.dateTime(0L))
            assertEquals("1970-01-01T00:00:00Z false", Dates.time(Instant.EPOCH))
        } finally {
            Dates.format = usual
        }
    }
}
