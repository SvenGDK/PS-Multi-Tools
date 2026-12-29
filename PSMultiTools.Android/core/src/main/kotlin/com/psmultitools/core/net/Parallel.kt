package com.psmultitools.core.net

import com.psmultitools.core.io.Operation
import java.util.concurrent.ExecutionException
import java.util.concurrent.Executors

/** Runs a block for all items at the same time, with at most [threads] threads, and keeps the order. For requests that mostly wait. */
fun <T, R> List<T>.mapParallel(operation: Operation, threads: Int = 32, block: (T) -> R): List<R> {
    if (size <= 1) return map(block)
    val workers = Executors.newFixedThreadPool(minOf(threads, size)) { Thread(it, "Network").apply { isDaemon = true } }
    try {
        val results = map { item ->
            workers.submit<R> {
                operation.throwIfCancelled()
                block(item)
            }
        }
        return results.map {
            try {
                it.get()
            } catch (error: ExecutionException) {
                throw error.cause ?: error
            }
        }
    } finally {
        workers.shutdownNow()
    }
}
