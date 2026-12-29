package com.psmultitools.core.builder

import java.io.Closeable
import java.util.concurrent.Callable
import java.util.concurrent.ExecutionException
import java.util.concurrent.Executors
import java.util.concurrent.Future
import java.util.concurrent.TimeUnit

/** Threads that calculate while the calling thread writes the results in their order. */
internal class Workers(val threads: Int) : Closeable {
    private val pool = Executors.newFixedThreadPool(threads) { Thread(it, "package-builder").apply { isDaemon = true } }

    fun <T> start(work: () -> T): Future<T> = pool.submit(Callable(work))

    /** Stops all work and waits for the end of it, so nothing reads a file any more. */
    override fun close() {
        pool.shutdownNow()
        try {
            pool.awaitTermination(30, TimeUnit.SECONDS)
        } catch (_: InterruptedException) {
            Thread.currentThread().interrupt()
        }
    }

    companion object {
        /** More threads than this are hardly faster. */
        private const val MOST_THREADS = 16

        /**
         * Number of threads for work that needs [memory] bytes in each of them. All of them together use at most half of the memory of the app, and less when the
         * caller itself needs very much.
         */
        fun countFor(memory: Long, memoryOfCaller: Long = 0): Int {
            val all = Runtime.getRuntime().maxMemory()
            val byMemory = (minOf(all / 2, all / 4 * 3 - memoryOfCaller) / memory).coerceIn(1, MOST_THREADS.toLong()).toInt()
            return Runtime.getRuntime().availableProcessors().coerceIn(1, byMemory)
        }
    }
}

/** Waits for the result. An error of the work is thrown as it is. */
internal fun <T> Future<T>.await(): T = try {
    get()
} catch (error: ExecutionException) {
    throw error.cause ?: error
}
