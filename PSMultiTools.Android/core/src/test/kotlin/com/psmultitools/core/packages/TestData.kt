package com.psmultitools.core.packages

import com.psmultitools.core.io.MemorySource
import com.psmultitools.core.io.Operation
import com.psmultitools.core.io.PendingFile
import com.psmultitools.core.io.RandomSource
import com.psmultitools.core.io.RandomTarget
import com.psmultitools.core.io.StorageEntry
import com.psmultitools.core.io.StorageFile
import com.psmultitools.core.io.StorageFolder
import com.psmultitools.core.io.UserException
import com.psmultitools.core.io.describe
import com.psmultitools.core.io.parseHex
import com.psmultitools.core.io.sha256
import com.psmultitools.core.io.toHex
import java.io.IOException
import java.util.zip.GZIPInputStream

/** The test files. The desktop version has written them. They are packed, because packages are mostly empty. */
internal object TestData {
    private val files = HashMap<String, ByteArray>()

    /** The content of a test file. Callers must not change it. */
    @Synchronized
    fun read(name: String): ByteArray = files.getOrPut(name) {
        GZIPInputStream(checkNotNull(javaClass.getResourceAsStream("/packages/$name.gz")) { "The test file $name is missing." }).use { it.readBytes() }
    }

    fun text(name: String): String = String(read(name), Charsets.UTF_8)

    /** The parts of a text whose titles have the form "== title". */
    fun sections(name: String): Map<String, String> = text(name).split(Regex("(?m)^== ")).drop(1).associate { it.substringBefore('\n') to it.substringAfter('\n') }

    /** The same bytes as the class Noise of the desktop program gives. */
    fun noise(seed: Int, count: Int): ByteArray {
        var state = seed
        return ByteArray(count) {
            state = state * 1664525 + 1013904223
            (state ushr 24).toByte()
        }
    }

    /**
     * A changed copy of a file: "part:FROM+COUNT" keeps a part, "cut:SIZE" sets its size, "OFFSET=BYTES" overwrites bytes.
     * All numbers are hexadecimal, a comma is between the changes.
     */
    fun change(data: ByteArray, changes: String): ByteArray {
        var result = data
        for (change in changes.split(',').filter { it.isNotEmpty() }) {
            when {
                change.startsWith("cut:") -> result = result.copyOf(change.drop(4).toInt(16))
                change.startsWith("part:") -> {
                    val (start, count) = change.drop(5).split('+').map { it.toInt(16) }
                    result = result.copyOfRange(start, minOf(result.size, start + count))
                }
                else -> {
                    val bytes = checkNotNull(parseHex(change.substringAfter('=')))
                    result = result.copyOf().also { bytes.copyInto(it, change.substringBefore('=').toInt(16)) }
                }
            }
        }
        return result
    }
}

/** Writes what a class reads as text, like the class Dump of the desktop program. */
internal object Dump {
    fun hash(data: ByteArray?): String = if (data == null) "none" else "${data.size} ${sha256(data).toHex().take(16).uppercase()}"

    fun of(info: PackageInfo): String = buildString {
        fun line(name: String, value: Any?) = append(name).append(" = ").append(value ?: "null").append('\n')
        line("console", info.consoleName)
        line("title", info.title)
        line("titleId", info.titleId)
        line("contentId", info.contentId)
        line("kind", info.kind)
        line("format", info.format)
        line("region", info.region)
        line("size", info.size)
        line("json", hash(info.json?.toByteArray()))
        line("problem", info.filesProblem)
        line("warning", info.warning)
        line("canSave", if (info.canSaveFiles) "yes" else "no")
        for (row in info.details) line("  " + row.label, row.value)
        for (file in info.files) line("file " + file.name, "${file.size}${if (file.isFolder) " folder" else ""}${if (file.isEncrypted) " encrypted" else ""} ${hash(info.readFile(file.name))}")
        line("icon", hash(info.readIcon()))
        line("background", hash(info.readBackground()))
        line("cover", info.coverUrl)
        line("pictures", info.pictures().joinToString(", ") { it.name })
        line("sound", info.sound()?.name)
        line("checksum", if (info.canVerify) info.verify(Operation())?.toString()?.replaceFirstChar { it.uppercase() } ?: "none" else "no")
        for (set in info.readTrophies()) append(of(set))
        for (note in info.readChanges()) line("version " + note.version, note.text.replace("\r", "").replace("\n", "|"))
    }

    fun of(set: TrophySet): String = buildString {
        append("trophies = ${set.id}|${set.title}|${set.version}|${set.problem.orEmpty()}|${hash(set.icon)}\n")
        for (trophy in set.trophies) append("  ${trophy.id}|${trophy.name}|${trophy.detail}|${trophy.grade}|${if (trophy.isHidden) "hidden" else ""}|${hash(trophy.picture)}\n")
    }

    fun of(report: CheckReport): String = "${report.state}: ${report.summary}\n" + report.lines.joinToString("") { "  ${it.state} | ${it.name} | ${it.text}\n" }

    /** The result of a block, or the text that the user would see. All other errors are bugs. */
    fun attempt(block: () -> String): String = try {
        block()
    } catch (error: UserException) {
        "error = ${describe(error)}\n"
    } catch (error: IOException) {
        "error = ${describe(error)}\n"
    }
}

/** Counts what is read, because every read of a package on a web server is a request. */
internal class CountingSource(private val source: RandomSource) : RandomSource by source {
    var reads = 0
        private set

    var bytes = 0L
        private set

    var isClosed = false
        private set

    @Synchronized
    override fun read(position: Long, buffer: ByteArray, offset: Int, count: Int): Int {
        reads++
        return source.read(position, buffer, offset, count).also { bytes += maxOf(0, it) }
    }

    override fun close() {
        isClosed = true
        source.close()
    }
}

/** A folder that only counts what is written into it. */
internal open class CountingFolder(override val name: String = "") : StorageFolder {
    var bytes = 0L

    override val modified: Long get() = 0
    override val location: String get() = name
    override val free: Long? get() = null

    override fun list(): List<StorageEntry> = emptyList()

    override fun folder(name: String): StorageFolder = this

    override fun create(name: String): PendingFile = object : PendingFile {
        override val target = object : RandomTarget {
            override val size: Long get() = 0

            override fun read(position: Long, buffer: ByteArray, offset: Int, count: Int): Int = -1

            override fun write(position: Long, buffer: ByteArray, offset: Int, count: Int) {
                bytes += count
            }

            override fun truncate(size: Long) {}
        }

        override fun commit(): StorageFile = MemoryFile(name, ByteArray(0))

        override fun close() {}
    }

    override fun rename(name: String): StorageEntry = this

    override fun delete() {}
}

/** A file that is only in memory. */
internal class MemoryFile(override val name: String, private var data: ByteArray) : StorageFile {
    override val size: Long get() = data.size.toLong()
    override val modified: Long get() = 0
    override val location: String get() = name

    override fun open(): RandomSource = MemorySource(data)

    override fun edit(): RandomTarget = throw UnsupportedOperationException()

    override fun replace(data: ByteArray) {
        this.data = data
    }

    override fun rename(name: String): StorageEntry = MemoryFile(name, data)

    override fun delete() {}
}
