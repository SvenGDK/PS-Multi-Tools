package com.psmultitools.core.ps3

import com.psmultitools.core.discs.MissingFilesException
import com.psmultitools.core.discs.Neighbours
import com.psmultitools.core.discs.openJoined
import com.psmultitools.core.discs.two
import com.psmultitools.core.discs.unseenText
import com.psmultitools.core.discs.wouldReplace
import com.psmultitools.core.io.ByteSize
import com.psmultitools.core.io.Operation
import com.psmultitools.core.io.PendingFile
import com.psmultitools.core.io.RandomTarget
import com.psmultitools.core.io.StorageFile
import com.psmultitools.core.io.StorageFolder
import com.psmultitools.core.io.TargetStream
import com.psmultitools.core.io.UserException
import com.psmultitools.core.io.copyTo
import com.psmultitools.core.io.quietly
import com.psmultitools.core.io.requireSpace
import com.psmultitools.core.io.write
import com.psmultitools.core.text.t
import java.io.EOFException
import java.io.OutputStream

/**
 * Large files in parts for FAT32 drives: "game.iso.0", "game.iso.1" ... for disc images and "file.66600", "file.66601" ... for files of a game folder.
 */
object SplitFiles {
    /** Size of the parts of a disc image: 4 GB less 64 KB, a multiple of the sector size. */
    const val ISO_PART_SIZE = 0xFFFF0000L

    /** Size of the parts of a file in a game folder. */
    const val GAME_FILE_PART_SIZE = 0x40000000L

    /** Files from this size on do not fit on a FAT32 drive. */
    const val GAME_FILE_LIMIT = 0xFFFF0001L

    /** Most parts that belong to one file. */
    internal const val MAX_PARTS = 100

    private val isoPart = Regex("(.+\\.iso)\\.([0-9]{1,2})", RegexOption.IGNORE_CASE)
    private val gamePart = Regex("(.+)\\.666([0-9]{2})", RegexOption.IGNORE_CASE)

    /** The name of a part: name of the complete file, how the parts are counted and the number of this one. */
    private class PartName(val whole: String, val isIso: Boolean, val number: Int) {
        fun nameOf(index: Int): String = if (isIso) "$whole.$index" else "$whole.666${two(index)}"
    }

    /** True for the first part and for all other parts. */
    fun isPart(name: String): Boolean = parse(name) != null

    /** True for "game.iso.1" or "file.66601", but not for the first part. */
    fun isLaterPart(name: String): Boolean = parse(name)?.let { it.number != 0 } == true

    /** All parts of a split file in their order. A file that is not split is returned alone. */
    fun partsOf(file: StorageFile, near: Neighbours = Neighbours.None): List<StorageFile> {
        val name = parse(file.name) ?: return listOf(file)
        // One part is of no use, and nothing tells how many there are.
        if (near.isUnknown) throw MissingFilesException(listOf(name.nameOf(if (name.number == 0) 1 else 0)), unseenText(file.name))
        val all = near.with(file)
        val parts = (0 until MAX_PARTS).asSequence().map { all.find(name.nameOf(it)) }.takeWhile { it != null }.filterNotNull().toList()
        return parts.ifEmpty { throw MissingFilesException(listOf(name.nameOf(0)), t("The first part of {0} is missing. All parts have to be in the same folder.", file.name)) }
    }

    /** The name of the complete file: "game.iso.0" becomes "game.iso". */
    fun joinedName(name: String): String = parse(name)?.whole ?: name

    /** Splits a disc image into parts. The original stays. */
    fun splitIso(iso: StorageFile, folder: StorageFolder, operation: Operation, partSize: Long = ISO_PART_SIZE): List<StorageFile> = iso.open().use { source ->
        if (source.size <= partSize) throw UserException(t("{0} is {1}. Only images over 4 GB have to be split.", iso.name, ByteSize.format(source.size)))
        SplitWriter(folder, iso.name, source.size, true, partSize).use { target ->
            source.copyTo(target, operation, status = t("Splitting {0}", iso.name))
            target.commit()
        }
    }

    /** Puts the parts of a split file together. The parts stay. */
    fun join(firstPart: StorageFile, near: Neighbours, folder: StorageFolder, name: String, operation: Operation): StorageFile {
        val parts = partsOf(firstPart, near)
        if (parts.size < 2) throw UserException(t("{0} has no second part. All parts have to be in the same folder.", firstPart.name))
        if (folder.wouldReplace(name, parts)) throw UserException(t("The new files would have the same names as the source files. Choose another name or folder."))
        return parts.openJoined().use { source ->
            folder.requireSpace(source.size)
            folder.write(name) { source.copyTo(it, operation, status = t(parts.size, "Joining {0} part", "Joining {0} parts", parts.size)) }
        }
    }

    private fun parse(name: String): PartName? {
        // Folders can have a hundred thousand files, and nearly all of them end with a letter.
        if (name.isEmpty() || name.last() !in '0'..'9') return null
        isoPart.matchEntire(name)?.let { return PartName(it.groupValues[1], true, it.groupValues[2].toInt()) }
        return gamePart.matchEntire(name)?.let { PartName(it.groupValues[1], false, it.groupValues[2].toInt()) }
    }
}

/** Several files one after the other for changes in place. The length stays. */
internal class JoinedTarget(private val parts: List<RandomTarget>) : RandomTarget {
    private val starts = LongArray(parts.size + 1)

    init {
        parts.forEachIndexed { i, part -> starts[i + 1] = starts[i] + part.size }
    }

    override val size: Long get() = starts.last()

    override fun read(position: Long, buffer: ByteArray, offset: Int, count: Int): Int {
        if (position >= size) return -1
        val index = partAt(position)
        return parts[index].read(position - starts[index], buffer, offset, minOf(count.toLong(), starts[index + 1] - position).toInt())
    }

    override fun write(position: Long, buffer: ByteArray, offset: Int, count: Int) {
        if (position + count > size) throw EOFException()
        var done = 0
        while (done < count) {
            val at = position + done
            val index = partAt(at)
            val length = minOf((count - done).toLong(), starts[index + 1] - at).toInt()
            parts[index].write(at - starts[index], buffer, offset + done, length)
            done += length
        }
    }

    override fun truncate(size: Long): Unit = throw UnsupportedOperationException("The size of the parts cannot change.")

    override fun close() = parts.forEach { it.close() }

    /** The part with a position. Empty parts have the same start as the next one. */
    private fun partAt(position: Long): Int = (parts.indices).last { starts[it] <= position && starts[it + 1] > position }

    companion object {
        /** Opens all files, or none when one of them cannot be opened. */
        fun open(files: List<StorageFile>): JoinedTarget {
            val open = mutableListOf<RandomTarget>()
            try {
                files.forEach { open += it.edit() }
                return JoinedTarget(open)
            } catch (error: Exception) {
                open.forEach { quietly { it.close() } }
                throw error
            }
        }
    }
}

/**
 * Writes one file, or several parts when it is too large. Nothing stays without [commit].
 * @param name Name of the complete file. The parts get ".0", ".1" ... behind it.
 * @param size Final size, which decides whether parts are needed.
 * @param split False writes one file in every case.
 */
internal class SplitWriter(private val folder: StorageFolder, private val name: String, size: Long, split: Boolean, private val partSize: Long = SplitFiles.ISO_PART_SIZE) : OutputStream() {
    private val isSplit = split && size > partSize
    private val parts = mutableListOf<PendingFile>()
    private var output: TargetStream
    private var written = 0L

    init {
        folder.requireSpace(size)
        output = addPart()
    }

    override fun write(value: Int) = write(byteArrayOf(value.toByte()), 0, 1)

    override fun write(data: ByteArray, offset: Int, count: Int) {
        var done = 0
        while (done < count) {
            if (isSplit && written == parts.size * partSize) {
                output.flush()
                output = addPart()
            }
            val length = if (isSplit) minOf((count - done).toLong(), parts.size * partSize - written).toInt() else count - done
            output.write(data, offset + done, length)
            written += length
            done += length
        }
    }

    /** Gives the files their names. Parts that are left over from a larger file with the same name are deleted, because they would be read with the new ones. */
    fun commit(): List<StorageFile> {
        output.flush()
        val files = parts.map { it.commit() }
        if (isSplit) for (i in parts.size until SplitFiles.MAX_PARTS) (folder.find("$name.$i") ?: break).delete()
        return files
    }

    override fun close() = parts.forEach { it.close() }

    private fun addPart(): TargetStream = TargetStream(folder.create(if (isSplit) "$name.${parts.size}" else name).also { parts += it }.target)
}
