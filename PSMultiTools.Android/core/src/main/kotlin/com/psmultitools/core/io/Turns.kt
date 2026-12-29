package com.psmultitools.core.io

import com.psmultitools.core.text.t
import java.io.Closeable
import java.util.concurrent.CountDownLatch

/** Lets a few jobs work at the same time. The others wait in the order of their start. */
class Turns(private val most: Int) {
    private val waiting = ArrayDeque<CountDownLatch>()
    private var running = 0

    /** Runs the work as soon as it is its turn. Cancelling also works while the job waits. */
    fun <T> take(operation: Operation, work: () -> T): T {
        val turn = CountDownLatch(1)
        val hasToWait = synchronized(waiting) { (running >= most).also { if (it) waiting += turn else running++ } }
        if (hasToWait) {
            try {
                operation.begin(t("Waiting"))
                operation.watch(Closeable(turn::countDown)) {
                    turn.await()
                    operation.throwIfCancelled()
                }
            } catch (error: Throwable) {
                // It can have been its turn at the same moment. Then the next job gets it.
                synchronized(waiting) { if (!waiting.remove(turn)) next() }
                throw error
            }
        }
        try {
            return work()
        } finally {
            synchronized(waiting) { next() }
        }
    }

    private fun next() {
        val turn = waiting.removeFirstOrNull()
        if (turn == null) running-- else turn.countDown()
    }
}
