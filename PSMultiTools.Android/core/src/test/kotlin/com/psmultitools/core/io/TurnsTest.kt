package com.psmultitools.core.io

import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test
import java.util.concurrent.CancellationException
import java.util.concurrent.ConcurrentLinkedQueue
import java.util.concurrent.CountDownLatch
import java.util.concurrent.TimeUnit
import kotlin.concurrent.thread

class TurnsTest {
    private val turns = Turns(2)
    private val order = ConcurrentLinkedQueue<String>()

    /** Starts a job and waits until it works or has a place in the queue. */
    private fun start(name: String, end: CountDownLatch, operation: Operation = Operation()): Thread {
        val worker = thread {
            try {
                turns.take(operation) {
                    order += name
                    end.await()
                }
            } catch (_: CancellationException) {
                order += "$name cancelled"
            }
        }
        val limit = System.nanoTime() + 5_000_000_000
        while (name !in order && worker.state != Thread.State.WAITING && System.nanoTime() < limit) Thread.sleep(2)
        return worker
    }

    private fun waitFor(text: String) {
        val limit = System.nanoTime() + 5_000_000_000
        while (text !in order && System.nanoTime() < limit) Thread.sleep(2)
        assertTrue("$text is missing in $order", text in order)
    }

    @Test
    fun `jobs work in the order of their start`() {
        val ends = List(5) { CountDownLatch(1) }
        val workers = ends.mapIndexed { i, end -> start("job $i", end) }
        assertEquals(listOf("job 0", "job 1"), order.toList())
        ends[1].countDown()
        waitFor("job 2")
        ends[2].countDown()
        waitFor("job 3")
        ends[0].countDown()
        waitFor("job 4")
        ends[3].countDown()
        ends[4].countDown()
        workers.forEach { it.join(5000) }
        assertEquals(List(5) { "job $it" }, order.toList())
        assertEquals(1, turns.take(Operation()) { 1 })
    }

    @Test
    fun `a cancelled job leaves the queue`() {
        val end = CountDownLatch(1)
        val first = List(2) { start("job $it", end) }
        val cancelled = Operation()
        val waiting = start("waiting", end, cancelled)
        val last = start("last", end)
        cancelled.cancel()
        waitFor("waiting cancelled")
        end.countDown()
        (first + waiting + last).forEach { it.join(5000) }
        assertEquals(listOf("job 0", "job 1", "waiting cancelled", "last"), order.toList())
        // Both places are free again.
        val both = CountDownLatch(2)
        repeat(2) {
            thread {
                turns.take(Operation()) {
                    both.countDown()
                    assertTrue(both.await(5, TimeUnit.SECONDS))
                }
            }
        }
        assertTrue(both.await(5, TimeUnit.SECONDS))
    }

    @Test
    fun `an error gives the place back`() {
        repeat(3) {
            try {
                turns.take(Operation()) { error("problem") }
            } catch (error: IllegalStateException) {
                assertEquals("problem", error.message)
            }
        }
        assertEquals("fine", turns.take(Operation()) { "fine" })
    }
}
