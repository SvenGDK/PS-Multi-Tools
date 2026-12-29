package com.psmultitools.core.extract

import com.psmultitools.core.io.RandomSource
import com.psmultitools.core.io.UserException
import com.psmultitools.core.io.i64le
import com.psmultitools.core.io.readFully
import java.io.EOFException
import java.util.concurrent.CancellationException
import java.util.concurrent.ConcurrentLinkedQueue

/** The data of an image does not fit its format. The message is written for the user. */
internal class DamagedImageException(message: String, cause: Throwable? = null) : UserException(message, cause)

/** Objects that are expensive to create and belong to one thread at a time, such as ciphers with their buffers. */
internal class Pool<T : Any>(private val create: () -> T) {
    private val free = ConcurrentLinkedQueue<T>()

    inline fun <R> use(block: (T) -> R): R {
        val one = take()
        try {
            return block(one)
        } finally {
            giveBack(one)
        }
    }

    fun take(): T = free.poll() ?: create()

    fun giveBack(one: T) {
        free.add(one)
    }

    /** Takes all objects out of the pool that nobody uses. */
    inline fun drain(release: (T) -> Unit) {
        while (true) release(poll() ?: return)
    }

    fun poll(): T? = free.poll()
}

/**
 * Keeps a few blocks in memory, because many small files can share one block that takes long to read. Every place has its own lock, so a
 * thread only waits when another one is reading the same block.
 */
internal class BlockCache(places: Int, private val blockSize: Int, private val load: (number: Long, target: ByteArray) -> Unit) {
    private class Place {
        var number = -1L
        var data = ByteArray(0)
    }

    private val places = Array(places) { Place() }

    fun copy(number: Long, inside: Int, target: ByteArray, offset: Int, count: Int) {
        val place = places[(number % places.size).toInt()]
        synchronized(place) {
            if (place.number != number) {
                if (place.data.isEmpty()) place.data = ByteArray(blockSize)
                // The block is only valid when it could be read completely.
                place.number = -1
                load(number, place.data)
                place.number = number
            }
            System.arraycopy(place.data, inside, target, offset, count)
        }
    }

    /** Forgets all blocks. */
    fun clear() = places.forEach { synchronized(it) { it.number = -1 } }
}

/** Fills a part of the buffer. Bytes behind the end of the source are zero, because images can leave out the end of their last block. */
internal fun RandomSource.readPadded(position: Long, buffer: ByteArray, offset: Int, count: Int) {
    if (position < 0 || position >= size) throw EOFException()
    val real = minOf(count.toLong(), size - position).toInt()
    readFully(position, buffer, offset, real)
    buffer.fill(0, offset + real, offset + count)
}

/** Reads a table of numbers with 64 bits. */
internal fun RandomSource.readNumbers(position: Long, count: Int): LongArray {
    if (position < 0 || count < 0 || count > (size - position) / 8) throw EOFException()
    val numbers = LongArray(count)
    val bytes = ByteArray(minOf(count.toLong() * 8, 1L shl 18).toInt())
    var done = 0
    while (done < count) {
        val part = minOf(count - done, bytes.size / 8)
        readFully(position + done * 8L, bytes, 0, part * 8)
        for (i in 0 until part) numbers[done + i] = bytes.i64le(i * 8)
        done += part
    }
    return numbers
}

/** A part of an image. Its place is only checked when it is read, so one damaged file does not hide the others. */
internal class ImageRange(private val image: RandomSource, private val start: Long, override val size: Long) : RandomSource {
    override fun read(position: Long, buffer: ByteArray, offset: Int, count: Int): Int {
        if (position >= size) return -1
        if (start < 0 || position < 0) throw EOFException()
        return image.read(start + position, buffer, offset, minOf(count.toLong(), size - position).toInt())
    }
}

/** A file whose blocks are spread over an image. */
internal class ImageBlocks(private val image: RandomSource, private val numbers: IntArray, private val blockSize: Int, override val size: Long) : RandomSource {
    override fun read(position: Long, buffer: ByteArray, offset: Int, count: Int): Int {
        if (position >= size) return -1
        val index = position / blockSize
        if (position < 0 || index >= numbers.size || numbers[index.toInt()] < 0) throw EOFException()
        val first = index.toInt()
        val inside = (position % blockSize).toInt()
        val wanted = minOf(count.toLong(), size - position)
        // Blocks that follow each other are read at once.
        var last = first
        while (last + 1 < numbers.size && numbers[last + 1] == numbers[last] + 1 && (last + 1L - first) * blockSize - inside < wanted) last++
        val available = (last + 1L - first) * blockSize - inside
        return image.read(numbers[first] * blockSize.toLong() + inside, buffer, offset, minOf(wanted, available).toInt())
    }
}

/** True for errors that damaged data or a wrong key can cause. All others, for example of the drive, have to reach the user as they are. */
internal fun isDamage(error: Exception): Boolean = error is DamagedImageException || error is EOFException || error is RuntimeException && error !is CancellationException
