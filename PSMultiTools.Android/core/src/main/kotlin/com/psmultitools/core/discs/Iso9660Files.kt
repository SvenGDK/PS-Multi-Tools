package com.psmultitools.core.discs

import com.psmultitools.core.io.FormatException
import com.psmultitools.core.io.RandomSource
import com.psmultitools.core.io.hasAt
import com.psmultitools.core.io.readAt
import com.psmultitools.core.io.readUpTo
import com.psmultitools.core.io.u32le
import com.psmultitools.core.io.u8
import com.psmultitools.core.text.t
import java.nio.charset.Charset

/** Reads ISO 9660. The names come from the basic file system or, when asked for, from the Joliet part. Rock Ridge is ignored. */
internal class Iso9660Files private constructor(private val data: RandomSource, descriptor: ByteArray) : DiscFiles {
    private val names: Charset = if (descriptor[0] == 2.toByte()) Charsets.UTF_16BE else Charsets.ISO_8859_1
    private val folders = HashMap<String, List<DiscEntry>?>()
    private val root: DiscEntry = readRecord(descriptor, 156, descriptor.size - 156, "") ?: throw FormatException(t("The disc image has no root folder."))

    override val volumeLabel: String = String(descriptor, 40, 32, names).trimEnd(' ', '\u0000')

    /** Size of the file system in sectors. */
    val sectorCount: Long = descriptor.u32le(80)

    @Synchronized
    override fun list(folder: String): List<DiscEntry>? {
        val key = folder.lowercase()
        if (folders.containsKey(key)) return folders[key]
        val entry = if (folder.isEmpty()) root else list(folder.substringBeforeLast('/', ""))?.firstOrNull { it.isFolder && it.path.equals(folder, ignoreCase = true) }
        return entry?.let { readFolder(it) }.also { folders[key] = it }
    }

    private fun readFolder(folder: DiscEntry): List<DiscEntry> {
        val entries = ArrayList<DiscEntry>()
        if (folder.path.length > MAX_DISC_PATH) return entries
        var open: MutableList<DiscPart>? = null
        for (part in folder.parts) {
            val length = minOf(MAX_FOLDER_SIZE, (part.length + SECTOR_SIZE - 1) / SECTOR_SIZE * SECTOR_SIZE)
            for (start in 0 until length step PIECE_SIZE.toLong()) {
                val content = data.readUpTo(part.offset + start, minOf(PIECE_SIZE.toLong(), length - start).toInt())
                var position = 0
                while (position < content.size) {
                    val size = content.u8(position)
                    // Entries never cross the end of a sector, the rest is filled with zeros.
                    if (size < 34 || position + size > content.size) {
                        position = (position / SECTOR_SIZE + 1) * SECTOR_SIZE
                        continue
                    }
                    val record = position
                    position += size
                    val flags = content.u8(record + 25)
                    val isSelfOrParent = content.u8(record + 32) == 1 && content.u8(record + 33) <= 1
                    if (isSelfOrParent || (flags and 4) != 0) continue
                    val entry = readRecord(content, record, size, folder.path) ?: continue
                    // All parts of a large file but the last one have the mark for "more to come".
                    open?.addAll(entry.parts)
                    if ((flags and 0x80) != 0) {
                        if (open == null) open = entry.parts.toMutableList()
                        continue
                    }
                    entries += open?.let { parts -> DiscEntry(entry.path, entry.isFolder, if (entry.isFolder) 0 else parts.sumOf { it.length }, parts[0].offset / SECTOR_SIZE, parts) } ?: entry
                    open = null
                }
                if (content.size < PIECE_SIZE) break
            }
        }
        return entries
    }

    private fun readRecord(data: ByteArray, start: Int, size: Int, folder: String): DiscEntry? {
        val nameLength = data.u8(start + 32)
        if (33 + nameLength > size) return null
        // Byte 1: number of sectors with extended attributes in front of the data.
        val sector = data.u32le(start + 2) + data.u8(start + 1)
        val length = data.u32le(start + 10)
        val name = if (nameLength == 1 && data[start + 33] == 0.toByte()) "" else cleanName(String(data, start + 33, nameLength, names))
        val isFolder = (data.u8(start + 25) and 2) != 0
        return DiscEntry(if (folder.isEmpty()) name else "$folder/$name", isFolder, if (isFolder) 0 else length, sector, listOf(DiscPart(sector * SECTOR_SIZE, length)))
    }

    companion object {
        private const val SECTOR_SIZE = DiscImage.SECTOR_SIZE
        private const val MAX_FOLDER_SIZE = 64L shl 20

        /** Folders are read in pieces that end with a sector. */
        private const val PIECE_SIZE = 256 * SECTOR_SIZE

        /**
         * Null when there is no ISO 9660 file system.
         * @param data 2048-byte sectors.
         * @param preferJoliet Uses the complete names of the Joliet part when there is one, for example on PS3 discs.
         */
        fun read(data: RandomSource, preferJoliet: Boolean = false): Iso9660Files? {
            var basic: ByteArray? = null
            for (sector in 16 until 48) {
                if ((sector + 1L) * SECTOR_SIZE > data.size) break
                val descriptor = data.readAt(sector.toLong() * SECTOR_SIZE, SECTOR_SIZE)
                val type = descriptor.u8(0)
                if (!descriptor.hasAt(1, "CD001") || type == 255) break
                if (preferJoliet && type == 2 && descriptor.hasAt(88, "%/")) return Iso9660Files(data, descriptor)
                if (type != 1 || basic != null) continue
                basic = descriptor
                if (!preferJoliet) break
            }
            return basic?.let { Iso9660Files(data, it) }
        }

        /** "SYSTEM.CNF;1" becomes "SYSTEM.CNF" and "README.;1" becomes "README". */
        private fun cleanName(name: String): String {
            val version = name.lastIndexOf(';')
            val plain = if (version > 0) name.substring(0, version) else name
            return if (plain.length > 1 && plain.last() == '.') plain.dropLast(1) else plain
        }
    }
}
