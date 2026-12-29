package com.psmultitools.core.discs

import com.psmultitools.core.io.RandomSource
import com.psmultitools.core.io.StorageFile
import com.psmultitools.core.io.UserException
import com.psmultitools.core.io.hasAt
import com.psmultitools.core.io.quietly
import com.psmultitools.core.io.readAt
import com.psmultitools.core.io.readUpTo
import com.psmultitools.core.text.t
import java.io.Closeable
import java.io.EOFException
import java.io.IOException

/** The data track of an image as 2048-byte sectors, and how the file stores it: ISO, BIN, CUE, VCD, CSO, ZSO or DAX. */
class DiscSectors(val data: RandomSource, val format: String)

/**
 * A disc image as 2048-byte sectors with its files. Opens ISO, BIN, IMG, MDF, CUE, CSO, ZSO, DAX and VCD (POPS).
 * The content decides, not the file extension.
 */
class DiscImage private constructor(
    /** The data as 2048-byte sectors. */
    val data: RandomSource,
    /** How the image is stored: ISO, BIN, CUE, VCD, CSO, ZSO or DAX. */
    val format: String,
    preferUdf: Boolean,
) : Closeable {
    private val content: DiscFiles

    init {
        val tables = CachedSource(data)
        var found: DiscFiles? = if (preferUdf) UdfFiles.read(tables) else null
        if (found == null) found = Iso9660Files.read(tables)
        // Some discs have an empty ISO 9660 part next to the real UDF file system.
        if (found?.list("").isNullOrEmpty()) found = UdfFiles.read(tables) ?: found
        content = found ?: throw UserException(t("It has no file system that PS Multi Tools can read (ISO 9660 or UDF)."))
    }

    val volumeLabel: String get() = content.volumeLabel

    fun fileExists(path: String): Boolean = find(path)?.isFolder == false

    fun folderExists(path: String): Boolean = content.list(normalize(path)) != null

    /** A file or folder by its path, or null. Upper and lower case and ";1" do not matter. */
    fun find(path: String): DiscEntry? {
        val wanted = normalize(path)
        return content.list(wanted.substringBeforeLast('/', ""))?.firstOrNull { it.path.equals(wanted, ignoreCase = true) }
    }

    /** Content of a file, or null when it does not exist. Longer files are cut at the maximum size. */
    fun readFile(path: String, maxSize: Int = 16 shl 20): ByteArray? = find(path)?.takeIf { !it.isFolder }?.let { it.readFrom(data, minOf(maxSize.toLong(), it.size).toInt()) }

    /** Opens a file for reading, or returns null when it does not exist. */
    fun openFile(path: String): RandomSource? = find(path)?.takeIf { !it.isFolder }?.openIn(data)

    /** Opens a file from [files]. */
    fun openFile(entry: DiscEntry): RandomSource = entry.openIn(data)

    /** Files and folders below a folder. "" is the root. */
    fun files(folder: String = "", recursive: Boolean = false): Sequence<DiscEntry> = sequence {
        val waiting = ArrayDeque(listOf(normalize(folder)))
        val seen = HashSet<Long>()
        while (waiting.isNotEmpty()) {
            for (entry in content.list(waiting.removeFirst()).orEmpty()) {
                yield(entry)
                // A damaged image may contain a folder that is its own parent.
                if (recursive && entry.isFolder && entry.parts.isNotEmpty() && seen.add(entry.parts[0].offset)) waiting += entry.path
            }
        }
    }

    override fun close() = data.close()

    companion object {
        const val SECTOR_SIZE = 2048

        /** Size of the header in front of the sectors of a VCD file for POPS. */
        internal const val POPS_HEADER_SIZE = 0x100000

        /** Raw sectors start with this pattern. */
        internal val SYNC = ByteArray(12) { i -> if (i == 0 || i == 11) 0 else 0xFF.toByte() }

        /**
         * Opens an image file or a CUE sheet.
         * @param near The files next to it. Only a CUE sheet needs them.
         * @param preferUdf True for images whose long file names are only in the UDF part. ISO 9660 may cut names to 8.3 characters.
         */
        fun open(file: StorageFile, near: Neighbours = Neighbours.None, preferUdf: Boolean = false): DiscImage {
            var data: RandomSource? = null
            try {
                val sectors = openSectors(file, near)
                data = sectors.data
                return DiscImage(sectors.data, sectors.format, preferUdf)
            } catch (error: Exception) {
                quietly { data?.close() }
                throw when {
                    // Errors of the sheet already name the file.
                    error is UserException && CueSheet.isSheet(file.name) && file.name in error.message.orEmpty() -> error
                    error is UserException -> UserException(t("{0} is not a readable disc image. {1}", file.name, error.message), error)
                    error is EOFException -> UserException(t("{0} is not a readable disc image. The file ends too early.", file.name), error)
                    else -> error
                }
            }
        }

        /** Uses a source with 2048-byte sectors. The source is closed with the image. */
        fun open(data: RandomSource): DiscImage = DiscImage(data, "ISO", preferUdf = false)

        /** Opens the image, or returns null when the file is not a disc image or cannot be read. */
        fun tryOpen(file: StorageFile, near: Neighbours = Neighbours.None): DiscImage? = try {
            open(file, near)
        } catch (_: UserException) {
            null
        } catch (_: IOException) {
            null
        } catch (_: SecurityException) {
            null
        }

        /** The data track of an image as 2048-byte sectors, without looking for a file system. */
        fun openSectors(file: StorageFile, near: Neighbours = Neighbours.None): DiscSectors {
            if (CueSheet.isSheet(file.name)) {
                val track = CueSheet.load(file, near).dataTrack ?: throw UserException(t("{0} has no data track. It is an audio CD.", file.name))
                return closingOnError(track.file.open()) { DiscSectors(openTrack(it, track), "CUE") }
            }
            return closingOnError(file.open()) { source ->
                val head = source.readUpTo(0, 0x404)
                when {
                    CompressedIsoSource.isCompressed(head) -> CompressedIsoSource(source).let { DiscSectors(it, it.format.label) }
                    isPops(head) -> DiscSectors(openRaw(source, POPS_HEADER_SIZE.toLong()) ?: throw UserException(t("The VCD file has no data track.")), "VCD")
                    // Mode 2 sectors without the first 16 bytes.
                    !hasSync(source, 0) && hasVolumeAt(source, 16L * 2336 + 8) && !hasVolumeAt(source, 16L * SECTOR_SIZE) ->
                        DiscSectors(SectorSource(source, 0, source.size / 2336, 2336, 8, ownsSource = true), "BIN")
                    else -> openRaw(source, 0)?.let { DiscSectors(it, "BIN") } ?: DiscSectors(source, "ISO")
                }
            }
        }

        /** True for a VCD file of POPS. */
        internal fun isPops(head: ByteArray): Boolean = head.size >= 0x404 && head[0] == 0x41.toByte() && head.hasAt(0x400, "kHn ")

        private inline fun closingOnError(source: RandomSource, block: (RandomSource) -> DiscSectors): DiscSectors = try {
            block(source)
        } catch (error: Exception) {
            quietly { source.close() }
            throw error
        }

        private fun normalize(path: String): String = path.split('/', '\\').filter { it.isNotEmpty() }.joinToString("/") { part ->
            val version = part.lastIndexOf(';')
            if (version > 0) part.substring(0, version) else part
        }

        /** Complete sectors of 2352 bytes, or 2448 with subchannels. Null when the file does not start with one. */
        private fun openRaw(file: RandomSource, position: Long): SectorSource? {
            if (!hasSync(file, position)) return null
            val size = if (hasSync(file, position + 2352) || !hasSync(file, position + 2448)) 2352 else 2448
            val head = file.readAt(position, 16)
            val offset = if (head[15] == 1.toByte()) 16 else 24
            var start = position
            // Some images start with the two seconds before the first track. The sector header tells the position on the disc.
            val sector = Msf.readBcd(head, 12)
            if (sector != null && sector < Msf.LEAD_IN) {
                val first = position + (Msf.LEAD_IN - sector).toLong() * size
                if (hasVolumeAt(file, first + 16L * size + offset)) start = first
            }
            return SectorSource(file, start, (file.size - start) / size, size, offset, ownsSource = true)
        }

        private fun openTrack(file: RandomSource, track: CueTrack): RandomSource {
            val length = track.sectorCount.toLong() * SECTOR_SIZE
            if (track.sectorSize == SECTOR_SIZE) return if (track.offset == 0L && length == file.size) file else PartsSource(file, track.offset, length, ownsSource = true)
            // The sheet is sometimes wrong about the mode, the sector itself is not.
            val offset = if (track.sectorSize == 2352 && hasSync(file, track.offset)) (if (file.readAt(track.offset + 15, 1)[0] == 1.toByte()) 16 else 24) else track.dataOffset
            return SectorSource(file, track.offset, track.sectorCount.toLong(), track.sectorSize, offset, ownsSource = true)
        }

        private fun hasSync(file: RandomSource, position: Long): Boolean = file.readUpTo(position, 12).contentEquals(SYNC)

        private fun hasVolumeAt(file: RandomSource, position: Long): Boolean = file.readUpTo(position + 1, 5).hasAt(0, "CD001")
    }
}
