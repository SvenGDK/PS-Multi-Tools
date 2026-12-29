package com.psmultitools.core.io

import java.io.Closeable
import java.io.EOFException
import java.io.File
import java.io.InputStream
import java.io.OutputStream
import java.io.RandomAccessFile
import java.nio.ByteBuffer

private const val COPY_BUFFER = 1 shl 20

/** Bytes that can be read at any position, also from several threads at the same time. */
interface RandomSource : Closeable {
    val size: Long

    /** Reads up to [count] bytes at a position and returns how many there were, or -1 at the end. */
    fun read(position: Long, buffer: ByteArray, offset: Int = 0, count: Int = buffer.size - offset): Int

    override fun close() {}
}

/** Bytes that can also be written at any position. */
interface RandomTarget : RandomSource {
    fun write(position: Long, buffer: ByteArray, offset: Int = 0, count: Int = buffer.size - offset)

    fun truncate(size: Long)
}

/** Fills a part of the buffer. Fails at the end of the file. */
fun RandomSource.readFully(position: Long, buffer: ByteArray, offset: Int = 0, count: Int = buffer.size - offset) {
    var done = 0
    while (done < count) {
        val read = read(position + done, buffer, offset + done, count - done)
        if (read <= 0) throw EOFException()
        done += read
    }
}

/** Reads exactly [count] bytes at a position. */
fun RandomSource.readAt(position: Long, count: Int): ByteArray {
    if (count < 0 || position < 0 || position + count > size) throw EOFException()
    return ByteArray(count).also { readFully(position, it) }
}

/** Reads as many bytes as available, up to [count]. */
fun RandomSource.readUpTo(position: Long, count: Int): ByteArray =
    if (position < 0 || position >= size) ByteArray(0) else readAt(position, minOf(count.toLong(), size - position).toInt())

/** Reads everything. For small files such as pictures and tables. */
fun RandomSource.readAll(maxSize: Int = 256 shl 20): ByteArray {
    if (size > maxSize) throw UserException(com.psmultitools.core.text.t("The file is too large."))
    return readAt(0, size.toInt())
}

/** A part of the source. Closing it does not close the source. */
fun RandomSource.slice(position: Long, length: Long): RandomSource = SliceSource(this, position, length)

private class SliceSource(private val source: RandomSource, private val start: Long, override val size: Long) : RandomSource {
    init {
        if (start < 0 || size < 0 || start + size > source.size) throw EOFException()
    }

    override fun read(position: Long, buffer: ByteArray, offset: Int, count: Int): Int {
        if (position >= size) return -1
        return source.read(start + position, buffer, offset, minOf(count.toLong(), size - position).toInt())
    }
}

/** Data in memory. */
class MemorySource(private val data: ByteArray) : RandomSource {
    override val size: Long get() = data.size.toLong()

    override fun read(position: Long, buffer: ByteArray, offset: Int, count: Int): Int {
        if (position >= data.size) return -1
        val part = minOf(count.toLong(), data.size - position).toInt()
        System.arraycopy(data, position.toInt(), buffer, offset, part)
        return part
    }
}

/** Several sources one after the other, for example the parts of a split file. */
class JoinedSource(private val parts: List<RandomSource>) : RandomSource {
    private val starts = LongArray(parts.size + 1)

    init {
        parts.forEachIndexed { i, part -> starts[i + 1] = starts[i] + part.size }
    }

    override val size: Long get() = starts.last()

    override fun read(position: Long, buffer: ByteArray, offset: Int, count: Int): Int {
        if (position >= size) return -1
        var index = starts.binarySearch(position)
        if (index < 0) index = -index - 2
        // Empty parts have the same start as the next one.
        while (parts[index].size == 0L) index++
        val inside = position - starts[index]
        return parts[index].read(inside, buffer, offset, minOf(count.toLong(), parts[index].size - inside).toInt())
    }

    override fun close() = parts.forEach { it.close() }
}

/** A file on a drive. */
class FileTarget(file: File, writable: Boolean = false) : RandomTarget {
    private val access = RandomAccessFile(file, if (writable) "rw" else "r")
    private val channel = access.channel

    override val size: Long get() = channel.size()

    override fun read(position: Long, buffer: ByteArray, offset: Int, count: Int): Int = channel.read(ByteBuffer.wrap(buffer, offset, count), position)

    override fun write(position: Long, buffer: ByteArray, offset: Int, count: Int) {
        val data = ByteBuffer.wrap(buffer, offset, count)
        var at = position
        while (data.hasRemaining()) at += channel.write(data, at)
    }

    override fun truncate(size: Long) {
        if (size < channel.size()) channel.truncate(size) else access.setLength(size)
    }

    override fun close() = access.close()
}

/** Reads a source from a position on. The stream has its own position, so several can read the same source. */
class SourceStream(private val source: RandomSource, private var position: Long = 0, private val end: Long = source.size) : InputStream() {
    private var marked = position

    override fun read(): Int {
        val one = ByteArray(1)
        return if (read(one, 0, 1) < 0) -1 else one[0].toInt() and 0xFF
    }

    override fun read(buffer: ByteArray, offset: Int, count: Int): Int {
        if (count == 0) return 0
        if (position >= end) return -1
        val read = source.read(position, buffer, offset, minOf(count.toLong(), end - position).toInt())
        if (read > 0) position += read
        return read
    }

    override fun skip(count: Long): Long {
        val skipped = count.coerceIn(0, end - position)
        position += skipped
        return skipped
    }

    override fun available(): Int = minOf(end - position, Int.MAX_VALUE.toLong()).toInt()

    override fun markSupported(): Boolean = true

    override fun mark(limit: Int) {
        marked = position
    }

    override fun reset() {
        position = marked
    }
}

fun RandomSource.asInputStream(position: Long = 0): InputStream = SourceStream(this, position)

/** Writes one byte after the other to a target. [position] is the place of the next byte. */
class TargetStream(private val target: RandomTarget, start: Long = 0) : OutputStream() {
    private val buffer = ByteArray(1 shl 18)
    private var filled = 0
    private var flushed = start

    val position: Long get() = flushed + filled

    override fun write(value: Int) {
        if (filled == buffer.size) flush()
        buffer[filled++] = value.toByte()
    }

    override fun write(data: ByteArray, offset: Int, count: Int) {
        if (count > buffer.size - filled) flush()
        if (count >= buffer.size) {
            target.write(flushed, data, offset, count)
            flushed += count
            return
        }
        System.arraycopy(data, offset, buffer, filled, count)
        filled += count
    }

    /** Continues at another place. */
    fun seek(position: Long) {
        flush()
        flushed = position
    }

    override fun flush() {
        if (filled == 0) return
        target.write(flushed, buffer, 0, filled)
        flushed += filled
        filled = 0
    }

    override fun close() = flush()
}

fun OutputStream.writeZeros(count: Long) {
    val zeros = ByteArray(minOf(count, 1L shl 16).toInt())
    var left = count
    while (left > 0) {
        val part = minOf(left, zeros.size.toLong()).toInt()
        write(zeros, 0, part)
        left -= part
    }
}

/** Copies a part of a source and reports each block. */
fun RandomSource.copyTo(output: OutputStream, operation: Operation, position: Long = 0, count: Long = size - position, doneBefore: Long = 0, total: Long = count, status: String? = null) {
    if (status != null) operation.report(doneBefore, total, status)
    val buffer = ByteArray(minOf(COPY_BUFFER.toLong(), maxOf(1, count)).toInt())
    var done = 0L
    while (done < count) {
        val read = read(position + done, buffer, 0, minOf(buffer.size.toLong(), count - done).toInt())
        if (read <= 0) throw EOFException()
        output.write(buffer, 0, read)
        done += read
        operation.report(doneBefore + done, total)
    }
}
