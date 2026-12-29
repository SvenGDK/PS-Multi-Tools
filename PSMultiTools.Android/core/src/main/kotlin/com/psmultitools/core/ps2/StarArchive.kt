package com.psmultitools.core.ps2

import com.psmultitools.core.discs.CachedSource
import com.psmultitools.core.discs.compareCapitals
import com.psmultitools.core.discs.isSameFile
import com.psmultitools.core.discs.wouldReplace
import com.psmultitools.core.io.FileNames
import com.psmultitools.core.io.FolderWriter
import com.psmultitools.core.io.Operation
import com.psmultitools.core.io.RandomSource
import com.psmultitools.core.io.StorageFile
import com.psmultitools.core.io.StorageFolder
import com.psmultitools.core.io.UserException
import com.psmultitools.core.io.putI32le
import com.psmultitools.core.io.readAt
import com.psmultitools.core.io.readFully
import com.psmultitools.core.io.readUpTo
import com.psmultitools.core.io.requireSpace
import com.psmultitools.core.io.toHex
import com.psmultitools.core.io.u32le
import com.psmultitools.core.io.u8
import com.psmultitools.core.io.walk
import com.psmultitools.core.io.write
import com.psmultitools.core.text.t
import java.io.OutputStream
import java.security.MessageDigest

/** A file in a STAR package. */
class StarEntry internal constructor(val path: String, val offset: Long, val size: Long, val sha1: String)

/** STAR packages of the package manager of the PSX (PackmanJr). */
object StarArchive {
    private const val HEADER_SIZE = 8
    private const val HASH_SIZE = 20
    private const val MAX_ENTRIES = 100_000
    private const val BUFFER_SIZE = 1 shl 18

    // The package manager reads these two files last.
    private val lastFiles = listOf("metadata.xml", "install.txt")

    /** Lists the files without checking their content. */
    fun read(file: StorageFile): List<StarEntry> = file.open().use { read(CachedSource(it), file.name) }

    /** Paths of the extracted files below the target folder, in the order of the entries. Names that would leave the target folder are refused. */
    fun targets(entries: List<StarEntry>): List<String> = entries.map { entry ->
        FileNames.partsInside(entry.path).joinToString("/").ifEmpty { throw UserException(t("The entry \"{0}\" points outside of the target folder.", entry.path)) }
    }

    /**
     * Extracts files and checks each of them.
     * @param folder Folder for the files.
     * @param selection Positions of the entries to extract. Null means all.
     * @return Number of files.
     */
    fun extract(file: StorageFile, folder: StorageFolder, operation: Operation, selection: Set<Int>? = null): Int = file.open().use { opened ->
        val source = CachedSource(opened)
        val entries = read(source, file.name).filterIndexed { i, _ -> selection == null || i in selection }
        val targets = targets(entries)
        if (targets.any { '/' !in it && folder.wouldReplace(it, listOf(file)) }) throw PakArchive.sameNames()
        val total = maxOf(1, entries.sumOf { it.size })
        var done = 0L
        folder.requireSpace(total)
        val writer = FolderWriter(folder)
        entries.forEachIndexed { i, entry ->
            operation.report(done, total, t("Extracting {0}", targets[i].substringAfterLast('/')))
            writer.write(targets[i]) { output ->
                if (copy(source, entry.offset, entry.size, output, operation, done, total).toHex() != entry.sha1) {
                    throw UserException(
                        t(
                            i, "{0} is damaged: the checksum of {1} is wrong. {2} of {3} files was extracted.",
                            "{0} is damaged: the checksum of {1} is wrong. {2} of {3} files were extracted.", file.name, entry.path, i, entries.size,
                        ),
                    )
                }
            }
            done += entry.size
            operation.log(describe(entry.size, entry.path))
        }
        operation.report(1, 1)
        entries.size
    }

    /**
     * Writes a folder into a package in the order of the package manager: files before folders, both by name, the two information files at the end.
     * @param source Folder with the files.
     * @param name Name of the new package. An existing file is replaced.
     * @return The package and the number of files in it.
     */
    fun create(source: StorageFolder, folder: StorageFolder, name: String, operation: Operation): Pair<StorageFile, Int> {
        operation.begin(t("Reading the file list"))
        // An older package in the folder is not put into the new one.
        val old = folder.find(name) as? StorageFile
        val files = source.walk(operation).mapNotNull { (path, entry) -> (entry as? StorageFile)?.let { path to it } }.filterNot { (_, file) -> old != null && isSameFile(file, old) }.toList()
        if (files.isEmpty()) throw UserException(t("The folder {0} is empty.", source.location))
        val sorted = files.sortedWith { a, b -> compare(a.first, b.first) }
        val total = maxOf(1, sorted.sumOf { it.second.size })
        folder.requireSpace(total)
        var done = 0L
        val target = folder.write(name) { output ->
            for ((path, file) in sorted) {
                val stored = path.toByteArray()
                if (stored.size > 255 - HEADER_SIZE) throw UserException(t("The path {0} is too long for a STAR package.", path))
                operation.report(done, total, t("Adding {0}", path))
                file.open().use { input ->
                    if (input.size > Int.MAX_VALUE) throw UserException(t("{0} is too large for a STAR package.", path))
                    val header = ByteArray(HEADER_SIZE)
                    header[0] = (HEADER_SIZE + stored.size).toByte()
                    header.putI32le(2, input.size.toInt())
                    header[6] = stored.size.toByte()
                    output.write(header)
                    output.write(stored)
                    output.write(copy(input, 0, input.size, output, operation, done, total))
                    done += input.size
                    operation.log(describe(input.size, path))
                }
            }
        }
        return target to sorted.size
    }

    /** Copies a file and returns its checksum, so every file is only read once. */
    private fun copy(source: RandomSource, position: Long, size: Long, output: OutputStream, operation: Operation, doneBefore: Long, total: Long): ByteArray {
        val hash = MessageDigest.getInstance("SHA-1")
        val buffer = ByteArray(minOf(BUFFER_SIZE.toLong(), size).toInt())
        var done = 0L
        while (done < size) {
            val count = minOf(buffer.size.toLong(), size - done).toInt()
            source.readFully(position + done, buffer, 0, count)
            hash.update(buffer, 0, count)
            output.write(buffer, 0, count)
            done += count
            operation.report(doneBefore + done, total)
        }
        return hash.digest()
    }

    private fun describe(size: Long, path: String): String = "${size.toString().padStart(10)}  $path"

    private fun read(data: RandomSource, name: String): List<StarEntry> {
        val entries = ArrayList<StarEntry>()
        var position = 0L
        while (position < data.size) {
            val header = data.readUpTo(position, HEADER_SIZE)
            if (header.size < HEADER_SIZE || header[6] == 0.toByte() || header.u8(0) != HEADER_SIZE + header.u8(6) || entries.size == MAX_ENTRIES) {
                throw UserException(if (entries.isEmpty()) t("{0} is not a STAR package.", name) else t("{0} is damaged after the file {1}.", name, entries.last().path))
            }
            val size = header.u32le(2)
            val start = position + HEADER_SIZE + header.u8(6)
            if (start + size + HASH_SIZE > data.size) throw UserException(t("{0} is incomplete.", name))
            entries += StarEntry(String(data.readAt(position + HEADER_SIZE, header.u8(6))), start, size, data.readAt(start + size, HASH_SIZE).toHex())
            position = start + size + HASH_SIZE
        }
        return entries.ifEmpty { throw UserException(t("{0} is empty.", name)) }
    }

    /** The order of the package manager. */
    private fun compare(a: String, b: String): Int {
        val last = lastFiles.indexOf(a).compareTo(lastFiles.indexOf(b))
        if (last != 0) return last
        val partsA = a.split('/')
        val partsB = b.split('/')
        for (i in 0 until minOf(partsA.size, partsB.size)) {
            val isFileA = i == partsA.size - 1
            val isFileB = i == partsB.size - 1
            if (isFileA != isFileB) return if (isFileA) -1 else 1
            val order = compareCapitals(partsA[i], partsB[i]).let { if (it == 0) partsA[i].compareTo(partsB[i]) else it }
            if (order != 0) return order
        }
        return partsA.size - partsB.size
    }
}
