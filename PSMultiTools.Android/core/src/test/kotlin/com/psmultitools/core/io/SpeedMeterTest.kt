package com.psmultitools.core.io

import org.junit.Assert.assertEquals
import org.junit.Test

class SpeedMeterTest {
    private val meter = SpeedMeter()

    /** A point of a job in MB. The part of the job covers the progress bar from [from] to [to]. */
    private fun at(done: Long, total: Long, from: Double = 0.0, to: Double = 1.0) = JobProgress(from + (to - from) * done / total, "", done shl 20, total shl 20)

    @Test
    fun `speed and time appear after some seconds`() {
        assertEquals("0 B of 100 MB", meter.describe(at(0, 100), 0))
        assertEquals("10.0 MB of 100 MB, 10.0 MB/s", meter.describe(at(10, 100), 1000))
        meter.describe(at(20, 100), 2000)
        assertEquals("30.0 MB of 100 MB, 10.0 MB/s, 7 s left", meter.describe(at(30, 100), 3000))
        assertEquals("100 MB of 100 MB, 25.0 MB/s", meter.describe(at(100, 100), 4000))
    }

    @Test
    fun `a job that continues does not count the old bytes`() {
        meter.describe(at(80, 100), 0)
        assertEquals("82.0 MB of 100 MB, 2.00 MB/s", meter.describe(at(82, 100), 1000))
    }

    @Test
    fun `the next part keeps speed and time`() {
        for (i in 0L..5L) meter.describe(at(i * 10, 50, 0.0, 0.5), i * 1000)
        assertEquals("10.0 MB of 50.0 MB, 10.0 MB/s, 4 s left", meter.describe(at(10, 50, 0.5, 1.0), 6000))
    }

    @Test
    fun `old values lose their weight`() {
        for (i in 0L..10L) meter.describe(at(i, 1000), i * 1000)
        var text = ""
        for (i in 1L..11L) text = meter.describe(at(10 + i * 40, 1000), 10_000 + i * 1000)
        assertEquals("450 MB of 1000 MB, 40.0 MB/s, 13 s left", text)
    }

    @Test
    fun `a job that stands still has no speed`() {
        for (i in 0L..3L) meter.describe(at(i * 10, 100), i * 1000)
        var text = ""
        for (i in 4L..14L) text = meter.describe(at(30, 100), i * 1000)
        assertEquals("30.0 MB of 100 MB", text)
    }

    @Test
    fun `jobs without bytes have no text`() {
        assertEquals("", meter.describe(JobProgress(null, "Reading"), 0))
        assertEquals("", meter.describe(JobProgress(0.5, "File 5", 5, 10), 1000))
    }

    @Test
    fun `a job can measure its speed itself`() {
        assertEquals("", meter.describe(at(10, 100).copy(amount = ""), 0))
        assertEquals("10.0 MB of 100 MB, 5.00 MB/s", meter.describe(at(10, 100).copy(amount = "10.0 MB of 100 MB, 5.00 MB/s"), 1000))
    }
}
