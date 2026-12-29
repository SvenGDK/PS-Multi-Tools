package com.psmultitools.core.media

import com.psmultitools.core.io.FormatException
import com.psmultitools.core.io.MemorySource
import com.psmultitools.core.io.PendingFile
import com.psmultitools.core.io.RandomSource
import com.psmultitools.core.io.RandomTarget
import com.psmultitools.core.io.StorageEntry
import com.psmultitools.core.io.StorageFile
import com.psmultitools.core.io.StorageFolder
import com.psmultitools.core.io.UserException
import com.psmultitools.core.io.readAll
import com.psmultitools.core.io.sha256
import com.psmultitools.core.io.toHex
import org.junit.Assert.fail
import java.io.FileNotFoundException
import java.util.Random

/** A file in memory. It is quicker than a real one and notices writes behind its end. */
internal class MemoryFile(override var name: String, var data: ByteArray, private val folder: MemoryFolder? = null) : StorageFile {
    override val size: Long get() = data.size.toLong()
    override val modified: Long get() = 0
    override val location: String get() = name

    /** Called before each change through [edit]. */
    var onWrite: () -> Unit = {}

    override fun open(): RandomSource = MemorySource(data)

    override fun edit(): RandomTarget = MemoryTarget({ data }, { data = it }, { onWrite() })

    override fun replace(data: ByteArray) {
        this.data = data
    }

    override fun rename(name: String): StorageFile {
        folder?.entries?.remove(this.name)
        this.name = name
        folder?.entries?.put(name, this)
        return this
    }

    override fun delete() {
        folder?.entries?.remove(name)
    }
}

internal class MemoryTarget(private val get: () -> ByteArray, private val set: (ByteArray) -> Unit, private val onWrite: () -> Unit = {}) : RandomTarget {
    override val size: Long get() = get().size.toLong()

    override fun read(position: Long, buffer: ByteArray, offset: Int, count: Int): Int = MemorySource(get()).read(position, buffer, offset, count)

    override fun write(position: Long, buffer: ByteArray, offset: Int, count: Int) {
        onWrite()
        val end = position.toInt() + count
        if (end > get().size) set(get().copyOf(end))
        System.arraycopy(buffer, offset, get(), position.toInt(), count)
    }

    override fun truncate(size: Long) = set(get().copyOf(size.toInt()))
}

/** A folder in memory. */
internal class MemoryFolder(override val name: String = "folder") : StorageFolder {
    val entries = LinkedHashMap<String, StorageEntry>()
    override val modified: Long get() = 0
    override val location: String get() = name
    override var free: Long? = null

    override fun list(): List<StorageEntry> = entries.values.toList()

    override fun folder(name: String): StorageFolder = entries.getOrPut(name) { MemoryFolder(name) } as StorageFolder

    override fun create(name: String): PendingFile = object : PendingFile {
        private var data = ByteArray(0)
        private var isDone = false
        override val target: RandomTarget = MemoryTarget({ data }, { data = it })

        init {
            entries["$name.part"] = MemoryFile("$name.part", data)
        }

        override fun commit(): StorageFile {
            close()
            return MemoryFile(name, data, this@MemoryFolder).also { entries[name] = it }
        }

        override fun close() {
            if (!isDone) entries.remove("$name.part")
            isDone = true
        }
    }

    override fun rename(name: String): StorageFolder = throw UnsupportedOperationException()

    override fun delete() = entries.clear()

    fun file(path: String): MemoryFile = path.split('/').fold(this as StorageEntry) { entry, part -> (entry as MemoryFolder).entries[part] ?: throw FileNotFoundException(path) } as MemoryFile

    fun put(name: String, data: ByteArray): MemoryFile = MemoryFile(name, data, this).also { entries[name] = it }
}

/** A file of the folder with the test files. */
internal fun resource(name: String): ByteArray =
    (object {}.javaClass.getResourceAsStream("/media/$name") ?: throw FileNotFoundException(name)).use { it.readBytes() }

/** A text file of this folder. Git gives text files the line ends of Windows there, so they are taken out again. */
internal fun textOf(name: String): String = String(resource(name), Charsets.UTF_8).replace("\r\n", "\n")

/** The lines of a text file, each split at "|". */
internal fun table(name: String): List<List<String>> = textOf(name).lines().filter { it.isNotEmpty() }.map { it.split('|') }

internal fun StorageFile.bytes(): ByteArray = open().use { it.readAll() }

/** The first half of the SHA-256, long enough to compare files. */
internal fun shortHash(data: ByteArray): String = sha256(data).toHex(0, 16)

/** Runs a reader on changed and cut copies of a file. Only errors for the user may come out. */
internal fun checkDamaged(data: ByteArray, rounds: Int = 300, seed: Long = 1, read: (ByteArray) -> Unit) {
    val random = Random(seed)
    repeat(rounds) { round ->
        val copy = if (round % 3 == 0) data.copyOf(random.nextInt(data.size + 1)) else data.clone()
        if (round % 3 != 0) {
            // Damage near the start hits the tables, damage elsewhere the content.
            val limit = if (round % 3 == 1) minOf(data.size, 512) else data.size
            repeat(1 + random.nextInt(8)) { copy[random.nextInt(limit)] = if (random.nextInt(3) == 0) -1 else random.nextInt().toByte() }
        }
        try {
            read(copy)
        } catch (_: UserException) {
            // The expected answer.
        } catch (_: java.io.EOFException) {
            // Also shown with a text of its own.
        } catch (error: Throwable) {
            throw AssertionError("Round $round ends with $error", error)
        }
    }
}

/** The text of the error that a block ends with. */
internal fun errorOf(block: () -> Unit): String {
    try {
        block()
    } catch (error: UserException) {
        return error.message.orEmpty()
    }
    fail("No error")
    return ""
}

internal fun isFormatError(block: () -> Unit): Boolean = try {
    block()
    false
} catch (_: FormatException) {
    true
}
