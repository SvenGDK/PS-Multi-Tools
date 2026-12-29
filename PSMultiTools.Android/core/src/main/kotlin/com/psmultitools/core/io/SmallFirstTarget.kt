package com.psmultitools.core.io

import java.io.File

/**
 * The content of a new file, in memory as long as it is small. Packages have thousands of small files, and creating and renaming
 * a temporary file takes as long as everything else on Android.
 * @param file Gets the content when it grows. Until then it does not exist.
 */
internal class SmallFirstTarget(private val file: File) : RandomTarget {
    private var memory = ByteArray(0)
    private var used = 0
    private var disk: FileTarget? = null

    override val size: Long @Synchronized get() = disk?.size ?: used.toLong()

    override fun read(position: Long, buffer: ByteArray, offset: Int, count: Int): Int {
        val disk = synchronized(this) { disk ?: return readMemory(position, buffer, offset, count) }
        return disk.read(position, buffer, offset, count)
    }

    private fun readMemory(position: Long, buffer: ByteArray, offset: Int, count: Int): Int {
        if (count == 0) return 0
        if (position >= used) return -1
        val from = position.toInt()
        val read = minOf(count, used - from)
        memory.copyInto(buffer, offset, from, from + read)
        return read
    }

    override fun write(position: Long, buffer: ByteArray, offset: Int, count: Int) {
        if (count == 0) return
        val disk = synchronized(this) {
            if (disk == null && position + count <= LIMIT) {
                val end = position.toInt() + count
                resize(maxOf(used, end))
                buffer.copyInto(memory, position.toInt(), offset, offset + count)
                return
            }
            toDisk()
        }
        disk.write(position, buffer, offset, count)
    }

    override fun truncate(size: Long) {
        val disk = synchronized(this) {
            if (disk == null && size <= LIMIT) return resize(size.toInt())
            toDisk()
        }
        disk.truncate(size)
    }

    /** New bytes are zero, as in a file. */
    private fun resize(size: Int) {
        if (size < used) memory.fill(0, size, used)
        if (size > memory.size) memory = memory.copyOf(maxOf(size, minOf(memory.size * 2, LIMIT)))
        used = size
    }

    private fun toDisk(): FileTarget = disk ?: FileTarget(file, writable = true).also {
        disk = it
        it.write(0, memory, 0, used)
        memory = ByteArray(0)
    }

    /** Writes the content to another file when it is still in memory. Otherwise the result is false, and the content is in the file of this target. */
    @Synchronized
    fun saveTo(target: File): Boolean {
        if (disk != null) return false
        target.outputStream().use { it.write(memory, 0, used) }
        return true
    }

    /** Moves the content from the memory to the file of this target. */
    @Synchronized
    fun saveToFile() {
        toDisk()
    }

    @Synchronized
    override fun close() {
        disk?.close()
    }

    private companion object {
        const val LIMIT = 1 shl 20
    }
}
