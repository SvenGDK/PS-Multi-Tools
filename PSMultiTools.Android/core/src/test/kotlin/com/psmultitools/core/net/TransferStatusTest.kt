package com.psmultitools.core.net

import com.psmultitools.core.io.Operation
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

class TransferStatusTest {
    @Test
    fun `the text changes twice per second`() {
        val speed = TransferSpeed(100L shl 20, 0)
        assertNull(speed.add(1L shl 20, 100))
        assertNull(speed.add(1L shl 20, 499))
        assertEquals("5.00 MB of 100 MB, 10.0 MB/s, 9 s left", speed.add(3L shl 20, 500))
        assertNull(speed.add(1L shl 20, 900))
        assertEquals("10.0 MB of 100 MB, 10.0 MB/s, 9 s left", speed.add(4L shl 20, 1000))
        assertEquals("100 MB of 100 MB, 61.0 MB/s", speed.add(90L shl 20, 1500))
    }

    @Test
    fun `complete files do not change the speed`() {
        val speed = TransferSpeed(1000L shl 20, 0)
        speed.skip(900L shl 20)
        assertEquals("905 MB of 1000 MB, 10.0 MB/s, 9 s left", speed.add(5L shl 20, 500))
    }

    @Test
    fun `more bytes than expected stay at the total`() {
        // Some servers send other sizes than their list names.
        assertEquals("2.00 MB of 2.00 MB, 6.00 MB/s", TransferSpeed(2L shl 20, 0).add(3L shl 20, 500))
    }

    @Test
    fun `the name and the amount are separate`() {
        val operation = Operation()
        val status = TransferStatus(operation, 100L shl 20)
        operation.report(0, 100L shl 20, "Downloading game.pkg")
        status.add(1L shl 20, "game.pkg")
        assertEquals("Downloading game.pkg", operation.progress.value.status)
        assertNull(operation.progress.value.amount)
        Thread.sleep(510)
        status.add(1L shl 20, "game.pkg")
        val progress = operation.progress.value
        assertEquals("game.pkg", progress.status)
        assertEquals("2.00 MB of 100 MB", progress.amount?.substringBefore(','))
        assertEquals(0.02, progress.fraction!!, 1e-9)
        status.skip(48L shl 20)
        assertEquals(progress.amount, operation.progress.value.amount)
        assertEquals(0.5, operation.progress.value.fraction!!, 1e-9)
    }
}
