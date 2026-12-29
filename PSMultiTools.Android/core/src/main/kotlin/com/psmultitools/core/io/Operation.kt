package com.psmultitools.core.io

import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import java.io.Closeable
import java.util.concurrent.CancellationException
import java.util.concurrent.ConcurrentHashMap

/**
 * State of a running job.
 * @property fraction Null while the total amount is unknown.
 * @property done Finished bytes, or the number of files when a job only works on names. The next part of a job counts from zero again.
 * @property amount Amount and speed of a job that measures them itself, or an empty text when [status] contains them. For null, [SpeedMeter] measures them.
 */
data class JobProgress(val fraction: Double? = null, val status: String = "", val done: Long = 0, val total: Long = 0, val amount: String? = null)

/** Progress, log and cancellation of one job. Every long running function takes one. The functions block, so they belong on a worker thread. */
class Operation private constructor(private val shared: Shared, private val from: Double, private val to: Double) {
    private class Shared(val onLog: ((String) -> Unit)?, val progress: MutableStateFlow<JobProgress> = MutableStateFlow(JobProgress())) {
        val open: MutableSet<Closeable> = ConcurrentHashMap.newKeySet()

        @Volatile var isCancelled = false
        @Volatile var status = ""
        @Volatile var amount: String? = null
        @Volatile var lastFraction = -1.0
        @Volatile var lastTime = 0L
    }

    constructor(onLog: ((String) -> Unit)? = null) : this(Shared(onLog), 0.0, 1.0)

    val progress: StateFlow<JobProgress> get() = shared.progress.asStateFlow()

    val isCancelled: Boolean get() = shared.isCancelled

    /** Ends the job. Connections that wait for data are closed, so the job notices it at once. */
    fun cancel() {
        shared.isCancelled = true
        shared.open.forEach { quietly { it.close() } }
    }

    fun throwIfCancelled() {
        if (shared.isCancelled) throw CancellationException()
    }

    /** Runs a block with something that [cancel] closes, and closes it at the end. An error that comes from cancelling becomes a [CancellationException]. */
    fun <C : Closeable, R> guard(resource: C, block: (C) -> R): R = try {
        watch(resource, block)
    } finally {
        quietly { resource.close() }
    }

    /** Like [guard], but the resource stays open for the next job. */
    fun <C : Closeable, R> watch(resource: C, block: (C) -> R): R {
        shared.open.add(resource)
        try {
            throwIfCancelled()
            return block(resource)
        } catch (error: Exception) {
            throwIfCancelled()
            throw error
        } finally {
            shared.open.remove(resource)
        }
    }

    /** Runs a block with an operation that can be cancelled on its own. Progress and log are the same, and the end of this job ends the block, too. */
    fun <R> branch(block: (Operation) -> R): R {
        val own = Operation(Shared(shared.onLog, shared.progress), from, to)
        return watch(Closeable { own.cancel() }) { block(own) }
    }

    /** Adds a line to the log of the page. */
    fun log(line: String) {
        shared.onLog?.invoke(line)
    }

    /** Shows a step without known amount of work. */
    fun begin(text: String) {
        throwIfCancelled()
        shared.status = text
        shared.amount = null
        shared.lastFraction = -1.0
        shared.progress.value = JobProgress(null, text)
    }

    /**
     * Reports finished work. Calls are cheap: only visible changes are passed on.
     * @param done Bytes, or the number of files.
     * @param text The new status. Null keeps the last one and its amount.
     * @param amount Belongs to the new status, see [JobProgress.amount].
     */
    fun report(done: Long, total: Long, text: String? = null, amount: String? = null) {
        throwIfCancelled()
        if (text != null) {
            shared.status = text
            shared.amount = amount
        }
        val part = if (total <= 0) 0.0 else (done.toDouble() / total).coerceIn(0.0, 1.0)
        val fraction = from + (to - from) * part
        val now = System.nanoTime() / 1_000_000
        if (text == null && done < total && now - shared.lastTime < 60 && Math.abs(fraction - shared.lastFraction) < 0.01) return
        shared.lastTime = now
        shared.lastFraction = fraction
        shared.progress.value = JobProgress(fraction, shared.status, done, total, shared.amount)
    }

    /** A step that covers only a part of the progress bar, from 0 to 1. */
    fun part(start: Double, end: Double): Operation = Operation(shared, from + (to - from) * start, from + (to - from) * end)

    /** Waits, but notices when the job is cancelled. */
    fun sleep(milliseconds: Long) {
        val end = System.nanoTime() + milliseconds * 1_000_000
        while (true) {
            throwIfCancelled()
            val left = (end - System.nanoTime()) / 1_000_000
            if (left <= 0) return
            Thread.sleep(minOf(left, 100))
        }
    }
}
