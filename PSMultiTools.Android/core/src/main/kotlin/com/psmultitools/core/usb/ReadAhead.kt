package com.psmultitools.core.usb

import com.psmultitools.core.io.RandomSource
import com.psmultitools.core.io.readFully
import java.io.Closeable
import java.util.concurrent.ArrayBlockingQueue
import kotlin.concurrent.thread

/** Reads a file from start to end in an own thread, some pieces ahead. So a transfer takes as long as the slower one of file and drive, and not as long as both together. */
internal class ReadAhead(private val source: RandomSource, private val pieceSize: Int) : Closeable {
    /** A part of the file. [data] can be longer than [count]. */
    class Piece(val data: ByteArray) {
        var position = 0L
        var count = 0
    }

    private val free = ArrayBlockingQueue<Piece>(PIECES)
    private val filled = ArrayBlockingQueue<Any>(PIECES + 1)

    @Volatile
    private var isClosed = false

    init {
        repeat(PIECES) { free.put(Piece(ByteArray(pieceSize))) }
        thread(isDaemon = true, name = "read-ahead", block = ::fill)
    }

    private fun fill() {
        try {
            val size = source.size
            var position = 0L
            while (position < size) {
                val piece = free.take()
                if (isClosed) return
                piece.position = position
                piece.count = minOf(pieceSize.toLong(), size - position).toInt()
                source.readFully(position, piece.data, 0, piece.count)
                position += piece.count
                filled.put(piece)
            }
            filled.put(END)
        } catch (error: Throwable) {
            filled.put(error)
        }
    }

    /** Hands over all pieces in their order. An error while reading appears here. */
    fun forEach(action: (Piece) -> Unit) {
        while (true) {
            when (val next = filled.take()) {
                is Piece -> {
                    action(next)
                    free.put(next)
                }
                is Throwable -> throw next
                else -> return
            }
        }
    }

    override fun close() {
        isClosed = true
        // Wakes the thread when it waits for room.
        free.offer(Piece(NOTHING))
    }

    private companion object {
        const val PIECES = 4
        val END = Any()
        val NOTHING = ByteArray(0)
    }
}
