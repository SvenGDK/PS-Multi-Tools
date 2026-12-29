package com.psmultitools.core.ps3

import com.psmultitools.core.discs.CachedSource
import com.psmultitools.core.discs.DiscEntry
import com.psmultitools.core.discs.Iso9660Files
import com.psmultitools.core.discs.Neighbours
import com.psmultitools.core.discs.openJoined
import com.psmultitools.core.formats.SfoFile
import com.psmultitools.core.io.FileNames
import com.psmultitools.core.io.FormatException
import com.psmultitools.core.io.RandomSource
import com.psmultitools.core.io.RandomTarget
import com.psmultitools.core.io.StorageFile
import com.psmultitools.core.io.UserException
import com.psmultitools.core.io.hasAt
import com.psmultitools.core.io.quietly
import com.psmultitools.core.text.t
import java.io.Closeable
import java.io.EOFException

/**
 * A disc image with 2048-byte sectors and its files, as one file or in parts (game.iso.0, game.iso.1 ...). The names come from the Joliet part,
 * because PS3 discs have only there the complete names in upper and lower case.
 */
class Ps3Iso private constructor(
    /** Name of the chosen file. */
    val name: String,
    /** The files of the image, one or more. Empty for a source without files. */
    val parts: List<StorageFile>,
    val data: RandomSource,
) : Closeable {
    private val tables = CachedSource(data)
    private val files = Iso9660Files.read(tables, preferJoliet = true) ?: throw UserException(t("{0} is not a readable disc image. It has no ISO 9660 file system.", name))

    /** Size the file system states. A smaller file is incomplete. */
    val expectedSize: Long get() = files.sectorCount * SECTOR_SIZE

    val isComplete: Boolean get() = data.size >= expectedSize

    val isPs3: Boolean get() = folderExists("PS3_GAME")

    /** True when the game files are encrypted with the key of the disc, false when they can be read. Null when the disc has no program that shows it. */
    val isEncrypted: Boolean? by lazy { checkEncryption() }

    fun find(path: String): DiscEntry? = files.list(path.substringBeforeLast('/', ""))?.firstOrNull { it.path.equals(path, ignoreCase = true) }

    fun folderExists(path: String): Boolean = find(path)?.isFolder == true

    /** All files and folders of the image. A folder comes before its content. */
    fun allEntries(): List<DiscEntry> {
        val found = ArrayList<DiscEntry>()
        val seen = HashSet<Long>()
        val open = ArrayDeque(listOf(files.list("").orEmpty().iterator()))
        while (open.isNotEmpty()) {
            val content = open.last()
            if (!content.hasNext()) {
                open.removeLast()
                continue
            }
            val entry = content.next()
            found += entry
            // A damaged image may contain a folder that is its own parent.
            if (entry.isFolder && seen.add(entry.firstSector)) open += files.list(entry.path).orEmpty().iterator()
        }
        return found
    }

    /** Opens a file of the image. Closing it does not close the image. */
    fun openFile(entry: DiscEntry): RandomSource = entry.openIn(data)

    /** A file in memory, or null when it does not exist or is larger than [maxSize]. */
    fun readFile(path: String, maxSize: Int = 16 shl 20): ByteArray? = find(path)?.takeIf { !it.isFolder && it.size <= maxSize }?.let { it.readFrom(tables, it.size.toInt()) }

    /** The parameters of the game, null for other discs and damaged files. */
    fun readSfo(): SfoFile? = readSfo("PS3_GAME/PARAM.SFO")

    /** Title of the game, "" when the disc has none. */
    fun readTitle(): String = Ps3GameFolder.titleOf(readSfo()) { readSfo(Ps3GameFolder.PACKAGE_FOLDER + "/PARAM.SFO") }

    /** The picture of the game, or null. */
    fun readIcon(maxSize: Int = 8 shl 20): ByteArray? = readFile("PS3_GAME/ICON0.PNG", maxSize) ?: readFile(Ps3GameFolder.PACKAGE_FOLDER + "/ICON0.PNG", maxSize)

    override fun close() = data.close()

    /** Changes bytes of an image that was opened for writing. */
    internal fun write(position: Long, bytes: ByteArray) {
        (data as RandomTarget).write(position, bytes)
        tables.clear()
    }

    private fun readSfo(path: String): SfoFile? = readFile(path)?.let { SfoFile.tryParse(it) }

    private fun checkEncryption(): Boolean? {
        // Discs that only install packages have no program.
        val program = find("PS3_GAME/USRDIR/EBOOT.BIN")
            ?: files.list("PS3_GAME/USRDIR")?.firstOrNull { !it.isFolder && FileNames.extension(it.name) in setOf(".self", ".sprx") }
            ?: files.list("PS3_GAME/PKGDIR")?.asSequence()?.filter { it.isFolder }?.flatMap { files.list(it.path).orEmpty() }?.firstOrNull { !it.isFolder && FileNames.extension(it.name) == ".pkg" }
        if (program == null || program.isFolder || program.size < 4) return null
        val head = try {
            program.readFrom(tables, 4)
        } catch (_: EOFException) {
            return null
        }
        // A signed program starts with "SCE", an unsigned one is an ELF file.
        return !(head.hasAt(0, "SCE\u0000") || head.hasAt(0, "\u007FELF") || head.hasAt(0, "\u007FPKG"))
    }

    companion object {
        const val SECTOR_SIZE = 2048

        /**
         * Opens an image, complete or in parts.
         * @param near The files next to it. Only a split image needs them.
         * @param writable True to change it with [Ps3IsoTools.patch].
         */
        fun open(file: StorageFile, near: Neighbours = Neighbours.None, writable: Boolean = false): Ps3Iso {
            val parts = SplitFiles.partsOf(file, near)
            return open(file.name, parts, if (writable) JoinedTarget.open(parts) else parts.openJoined())
        }

        /** Uses a source with 2048-byte sectors, for example a file on a server. The source is closed with the image. */
        fun open(name: String, data: RandomSource): Ps3Iso = open(name, emptyList(), data)

        private fun open(name: String, parts: List<StorageFile>, data: RandomSource): Ps3Iso = try {
            Ps3Iso(name, parts, data)
        } catch (error: Exception) {
            quietly { data.close() }
            throw if (error is FormatException || error is EOFException) UserException(t("{0} is not a readable disc image. The file is damaged or incomplete.", name), error) else error
        }
    }
}
