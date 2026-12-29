package com.psmultitools.core.discs

import com.psmultitools.core.io.Operation
import java.util.concurrent.ExecutionException
import java.util.concurrent.Executors
import java.util.concurrent.Future

/** Calculates with several threads while the calling thread reads and writes. The pieces are written in the order in which they were read. */
internal object OrderedWork {
    private const val MOST_THREADS = 4

    /** Pieces that are ready to work on while others are written. */
    private const val SPARE_PIECES = 2

    /**
     * @param create Makes an empty piece with its buffers. Pieces are used again and again.
     * @param read Fills a piece on the calling thread. False when there is nothing left.
     * @param work Runs on the other threads.
     * @param write Takes a finished piece on the calling thread.
     */
    fun <T : Any> process(operation: Operation, create: () -> T, read: (T) -> Boolean, work: (T) -> Unit, write: (T) -> Unit) {
        val threads = Runtime.getRuntime().availableProcessors().coerceIn(1, MOST_THREADS)
        val pool = Executors.newFixedThreadPool(threads) { Thread(it, "disc-work").apply { isDaemon = true } }
        val waiting = ArrayDeque<Pair<T, Future<*>>>()
        val free = ArrayDeque<T>()
        var isAtEnd = false
        try {
            while (true) {
                while (!isAtEnd && waiting.size < threads + SPARE_PIECES) {
                    operation.throwIfCancelled()
                    val piece = free.removeLastOrNull() ?: create()
                    if (read(piece)) waiting += piece to pool.submit { work(piece) } else isAtEnd = true
                }
                val (piece, result) = waiting.removeFirstOrNull() ?: return
                try {
                    result.get()
                } catch (error: ExecutionException) {
                    throw error.cause ?: error
                }
                operation.throwIfCancelled()
                write(piece)
                free += piece
            }
        } finally {
            pool.shutdownNow()
        }
    }
}
