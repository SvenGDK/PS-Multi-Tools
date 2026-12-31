package com.psmultitools.core.discs

import com.psmultitools.core.io.MemorySource
import com.psmultitools.core.io.PendingFile
import com.psmultitools.core.io.RandomSource
import com.psmultitools.core.io.RandomTarget
import com.psmultitools.core.io.StorageEntry
import com.psmultitools.core.io.StorageFile
import com.psmultitools.core.io.StorageFolder

/** Zeros that need no memory. */
internal class ZeroSource(override val size: Long) : RandomSource {
    override fun read(position: Long, buffer: ByteArray, offset: Int, count: Int): Int {
        if (position >= size) return -1
        val length = minOf(count.toLong(), size - position).toInt()
        buffer.fill(0, offset, offset + length)
        return length
    }
}

/** A file without a drive. Large ones consist of zeros. */
internal class FakeFile(override val name: String, override val modified: Long = 0, private val onDelete: (() -> Unit)? = null, private val open: () -> RandomSource) : StorageFile {
    constructor(name: String, data: ByteArray) : this(name, open = { MemorySource(data) })

    override val size: Long = open().size
    override val location: String get() = name

    override fun open(): RandomSource = open.invoke()

    override fun edit(): RandomTarget = throw UnsupportedOperationException()

    override fun replace(data: ByteArray) = throw UnsupportedOperationException()

    override fun rename(name: String): StorageEntry = throw UnsupportedOperationException()

    override fun delete() = onDelete?.invoke() ?: throw UnsupportedOperationException()
}

/** A folder without a drive. New files are only counted, their bytes are lost. */
internal class FakeFolder(override val name: String, override val modified: Long = 0) : StorageFolder {
    val entries = LinkedHashMap<String, StorageEntry>()

    override val location: String get() = name
    override val free: Long? get() = null

    override fun list(): List<StorageEntry> = entries.values.toList()

    override fun find(name: String): StorageEntry? = entries[name]

    override fun folder(name: String): FakeFolder = entries.getOrPut(name) { FakeFolder(name) } as FakeFolder

    override fun create(name: String): PendingFile = object : PendingFile {
        override val target = Counter()

        override fun commit(): StorageFile = FakeFile(name, 0) { ZeroSource(target.size) }.also { entries[name] = it }

        override fun close() {}
    }

    override fun rename(name: String): StorageEntry = throw UnsupportedOperationException()

    override fun delete() = throw UnsupportedOperationException()

    private class Counter : RandomTarget {
        override var size = 0L

        override fun read(position: Long, buffer: ByteArray, offset: Int, count: Int): Int = throw UnsupportedOperationException()

        override fun write(position: Long, buffer: ByteArray, offset: Int, count: Int) {
            check(position == size) { "The file is not written from the start to the end." }
            size += count
        }

        override fun truncate(size: Long) {
            this.size = size
        }
    }
}
