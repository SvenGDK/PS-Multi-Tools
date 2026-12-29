package com.psmultitools.core.ps3

import com.psmultitools.core.discs.FakeFile
import com.psmultitools.core.discs.FakeFolder
import com.psmultitools.core.discs.Samples
import com.psmultitools.core.discs.Samples.with
import com.psmultitools.core.discs.ZeroSource
import com.psmultitools.core.io.DiskFolder
import com.psmultitools.core.io.MemorySource
import com.psmultitools.core.io.parseHex
import java.io.File

/** Game folders for the tests. The list of their files was written by the desktop program. */
internal object Ps3Samples {
    private val games by lazy { Samples.lines("ps3/games.txt.gz").map { it.split('|') }.groupBy { it[0] } }

    /** Creates the files of a game with their dates. */
    fun writeGame(name: String, root: File): DiskFolder {
        val entries = games.getValue(name)
        for ((_, path, _, source) in entries) if (source.isEmpty()) File(root, path).mkdirs() else root.with(path, make(source))
        // The dates of folders change with their content, so they are set at the end.
        for ((_, path, time, _) in entries) check(File(root, path).setLastModified(time.toLong() * 1000))
        return DiskFolder(root)
    }

    /** The same files, but only in memory. Files with "size" consist of zeros. */
    fun fakeGame(name: String): FakeFolder {
        val entries = games.getValue(name)
        val root = FakeFolder(name, entries.single { it[1] == "." }[2].toLong() * 1000)
        for ((_, path, time, source) in entries.filter { it[1] != "." }.sortedBy { it[1].count { c -> c == '/' } }) {
            val parent = path.split('/').dropLast(1).fold(root) { folder, part -> folder.folder(part) }
            val last = path.substringAfterLast('/')
            val modified = time.toLong() * 1000
            parent.entries[last] = when {
                source.isEmpty() -> FakeFolder(last, modified)
                source.startsWith("size ") -> FakeFile(last, modified) { ZeroSource(source.substring(5).toLong()) }
                else -> FakeFile(last, modified) { MemorySource(make(source)) }
            }
        }
        return root
    }

    private fun make(source: String): ByteArray {
        val parts = source.split(' ')
        if (parts[0] == "file") return Samples.resource("ps3/" + parts[1])
        return parseHex(parts.getOrElse(3) { "" })!! + Samples.noise(parts[1].toInt(), parts[2].toInt())
    }

    /** Size and checksum of an image without the random bytes and the date of its creation. */
    fun masked(image: ByteArray): String {
        val copy = image.copyOf()
        copy.fill(0, 0x840, 0xA00)
        for (sector in 16..17) copy.fill(0, sector * 2048 + 813, sector * 2048 + 829)
        return "${copy.size} ${Samples.sha1(copy)}"
    }
}
