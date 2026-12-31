package com.psmultitools.core.discs

import com.psmultitools.core.io.RandomSource
import com.psmultitools.core.io.UserException
import com.psmultitools.core.io.hasAt
import com.psmultitools.core.io.i64le
import com.psmultitools.core.io.readAt
import com.psmultitools.core.io.readFully
import com.psmultitools.core.io.readUpTo
import com.psmultitools.core.io.u16le
import com.psmultitools.core.io.u32le
import com.psmultitools.core.io.u8
import com.psmultitools.core.text.t
import java.io.EOFException

/** Reads UDF (ECMA-167), for images without ISO 9660. Knows normal partitions and the metadata partition of Blu-ray discs. */
internal class UdfFiles private constructor(private val data: RandomSource) : DiscFiles {
    /** Where the blocks of a partition are. The metadata partition is a file with its own list of parts. */
    private class Partition(val start: Long, val metadata: List<DiscPart>? = null)

    /** A place on the disc: partition and block in it. */
    private class Place(val partition: Int, val block: Long)

    private class FileInfo(val isFolder: Boolean, val size: Long, val parts: List<DiscPart>)

    private val partitions = ArrayList<Partition?>()
    private val folders = HashMap<String, List<DiscEntry>?>()
    private var blockSize = SECTOR_SIZE
    private val root: DiscEntry

    override val volumeLabel: String

    init {
        val anchor = data.readAt(ANCHOR_SECTOR * SECTOR_SIZE, SECTOR_SIZE)
        if (anchor.u16le(0) != TAG_ANCHOR) throw damaged()
        val length = anchor.u32le(16)
        val first = anchor.u32le(20)

        val starts = HashMap<Int, Long>()
        var volume: ByteArray? = null
        for (i in 0 until minOf(length / SECTOR_SIZE, MAX_DESCRIPTORS)) {
            val descriptor = data.readAt((first + i) * SECTOR_SIZE, SECTOR_SIZE)
            when (descriptor.u16le(0)) {
                TAG_PARTITION -> starts[descriptor.u16le(22)] = descriptor.u32le(188) * SECTOR_SIZE
                TAG_VOLUME -> volume = descriptor
                TAG_END -> break
            }
        }
        if (volume == null) throw damaged()
        volumeLabel = shortText(volume, 84, 128)
        blockSize = volume.u32le(212).takeIf { it in 512L..65536L && it % 512 == 0L }?.toInt() ?: throw damaged()
        readPartitionMaps(volume, starts)

        val set = readBlock(placeAt(volume, 248))
        if (set.u16le(0) != TAG_FILE_SET) throw damaged()
        val info = readFile(placeAt(set, 400))
        if (!info.isFolder) throw damaged()
        root = DiscEntry("", true, 0, -1, info.parts)
    }

    @Synchronized
    override fun list(folder: String): List<DiscEntry>? {
        val key = folder.lowercase()
        if (folders.containsKey(key)) return folders[key]
        val entry = if (folder.isEmpty()) root else list(folder.substringBeforeLast('/', ""))?.firstOrNull { it.isFolder && it.path.equals(folder, ignoreCase = true) }
        return entry?.let { readFolder(it) }.also { folders[key] = it }
    }

    private fun readPartitionMaps(volume: ByteArray, starts: Map<Int, Long>) {
        val count = volume.u32le(268)
        var position = 440
        for (i in 0 until count) {
            if (position + 6 > volume.size) throw damaged()
            val type = volume.u8(position)
            val size = volume.u8(position + 1)
            if (size < 6 || position + size > volume.size) throw damaged()
            partitions += when {
                type == 1 -> starts[volume.u16le(position + 4)]?.let { Partition(it) }
                type == 2 && size >= 64 && volume.hasAt(position + 5, "*UDF Metadata Partition") -> {
                    // The file with the metadata is described in a normal partition.
                    val number = volume.u16le(position + 38)
                    val outer = partitions.size
                    partitions += Partition(starts[number] ?: throw damaged())
                    val parts = readFile(Place(outer, volume.u32le(position + 40))).parts
                    partitions.removeAt(outer)
                    Partition(0, parts)
                }
                else -> throw damaged()
            }
            position += size
        }
    }

    private fun readFolder(folder: DiscEntry): List<DiscEntry> {
        val found = ArrayList<DiscEntry>()
        if (folder.path.length > MAX_DISC_PATH) return found
        val source = PartsSource(data, folder.parts)
        val content = ByteArray(minOf(MAX_FOLDER_SIZE, source.size).toInt())
        source.readFully(0, content)
        var position = 0
        while (position + 38 <= content.size) {
            val marks = content.u8(position + 18)
            val nameLength = content.u8(position + 19)
            val nameStart = position + 38 + content.u16le(position + 36)
            // Leaving out the rest of the folder without a word would be worse than an error.
            if (nameStart + nameLength > content.size) throw damaged()
            if ((marks and (MARK_DELETED or MARK_PARENT)) == 0) {
                if (nameLength == 0) break // Zeros behind the last entry.
                val name = text(content, nameStart, nameLength)
                val info = readFile(placeAt(content, position + 20))
                found += DiscEntry(if (folder.path.isEmpty()) name else "${folder.path}/$name", info.isFolder, if (info.isFolder) 0 else info.size, -1, info.parts)
            }
            position = (nameStart + nameLength + 3) and 3.inv()
        }
        return found.filter { it.isFolder } + found.filterNot { it.isFolder }
    }

    /** Size and parts of a file or folder from its file entry. */
    private fun readFile(place: Place): FileInfo {
        val entry = readBlock(place)
        val isExtended = when (entry.u16le(0)) {
            TAG_FILE -> false
            TAG_EXTENDED_FILE -> true
            else -> throw damaged()
        }
        val size = entry.i64le(56)
        val attributes = entry.u32le(if (isExtended) 208 else 168)
        val length = entry.u32le(if (isExtended) 212 else 172)
        val start = (if (isExtended) 216 else 176) + attributes
        if (size < 0 || start + length > entry.size) throw damaged()
        val kind = entry.u16le(34) and 7
        val parts = try {
            if (kind == 3) listOf(DiscPart(resolve(place.partition, place.block, blockSize.toLong())[0].offset + start, length)) else readParts(entry, start.toInt(), length.toInt(), kind, place, size)
        } catch (_: UserException) {
            emptyList() // This file cannot be read, but the others of its folder can.
        }
        return FileInfo(entry.u8(27) == TYPE_FOLDER, size, cut(parts, size))
    }

    /** The first bytes of the parts. The last block of a file is not used completely. Bytes that are in no part cannot be read. */
    private fun cut(parts: List<DiscPart>, size: Long): List<DiscPart> {
        val result = ArrayList<DiscPart>(parts.size)
        var left = size
        for (part in parts) {
            if (left <= 0) break
            result += if (part.length <= left) part else DiscPart(part.offset, left)
            left -= part.length
        }
        if (left > 0) result += DiscPart(data.size, left)
        return result
    }

    /**
     * The list of parts of a file. It continues in other blocks when it is long.
     * @param fileSize Size of the whole file.
     */
    private fun readParts(first: ByteArray, firstStart: Int, firstLength: Int, kind: Int, place: Place, fileSize: Long): List<DiscPart> {
        val entrySize = when (kind) {
            0 -> 8
            1 -> 16
            else -> throw damaged()
        }
        val parts = ArrayList<DiscPart>()
        var block = first
        var position = firstStart
        var end = firstStart + firstLength
        var steps = 0
        while (position + entrySize <= end) {
            val value = block.u32le(position)
            val length = value and 0x3FFFFFFF
            val target = Place(if (kind == 0) place.partition else block.u16le(position + 8), block.u32le(position + 4))
            // PS2 discs have files over 1 GB in one part. The upper two bits, which tell the kind of a part, belong to the size there.
            if (value > length && value == fileSize) return resolve(target.partition, target.block, fileSize)
            if (length == 0L) break
            position += entrySize
            when ((value ushr 30).toInt()) {
                0 -> parts += resolve(target.partition, target.block, length)
                // Space that was reserved or left out reads as zeros.
                1, 2 -> parts += DiscPart(-1, length)
                else -> {
                    block = readBlock(target)
                    if (block.u16le(0) != TAG_MORE_PARTS) throw damaged()
                    position = 24
                    end = minOf(24 + block.u32le(20), block.size.toLong()).toInt()
                }
            }
            // A list that continues in itself has no end.
            if (++steps > MAX_PARTS) throw damaged()
        }
        return parts
    }

    /** The place of a number of bytes in the image. */
    private fun resolve(partition: Int, block: Long, length: Long): List<DiscPart> {
        val space = partitions.getOrNull(partition) ?: throw damaged()
        val start = block * blockSize
        val metadata = space.metadata ?: return listOf(DiscPart(space.start + start, length))
        val found = ArrayList<DiscPart>()
        var before = 0L
        var position = start
        val end = start + length
        for (part in metadata) {
            if (position >= end) break
            if (position < before + part.length) {
                val count = minOf(end, before + part.length) - position
                found += DiscPart(if (part.offset < 0) -1 else part.offset + position - before, count)
                position += count
            }
            before += part.length
        }
        if (position < end) throw damaged()
        return found
    }

    private fun readBlock(place: Place): ByteArray = ByteArray(blockSize).also { PartsSource(data, resolve(place.partition, place.block, blockSize.toLong())).readFully(0, it) }

    companion object {
        private const val SECTOR_SIZE = DiscImage.SECTOR_SIZE
        private const val ANCHOR_SECTOR = 256L
        private const val MAX_DESCRIPTORS = 256L
        private const val MAX_FOLDER_SIZE = 64L shl 20
        private const val MAX_PARTS = 1 shl 16

        // Numbers of the structures on the disc.
        private const val TAG_ANCHOR = 2
        private const val TAG_PARTITION = 5
        private const val TAG_VOLUME = 6
        private const val TAG_END = 8
        private const val TAG_FILE_SET = 256
        private const val TAG_MORE_PARTS = 258
        private const val TAG_FILE = 261
        private const val TAG_EXTENDED_FILE = 266
        private const val TYPE_FOLDER = 4
        private const val MARK_DELETED = 4
        private const val MARK_PARENT = 8

        private val MARKS = setOf("BEA01", "BOOT2", "CD001", "CDW02", "TEA01")

        /** Null when there is no UDF file system that can be read. */
        fun read(data: RandomSource): UdfFiles? = try {
            if (detect(data)) UdfFiles(data) else null
        } catch (_: UserException) {
            null
        } catch (_: EOFException) {
            null
        }

        /** The names of all file systems of a disc stand in the sectors from 16 on. */
        private fun detect(data: RandomSource): Boolean {
            var isFound = false
            for (sector in 16 until ANCHOR_SECTOR) {
                val mark = data.readUpTo(sector * SECTOR_SIZE + 1, 5).toString(Charsets.ISO_8859_1)
                if (mark == "NSR02" || mark == "NSR03") isFound = true else if (mark !in MARKS) break
            }
            return isFound
        }

        private fun placeAt(data: ByteArray, offset: Int) = Place(data.u16le(offset + 8), data.u32le(offset + 4))

        private fun damaged() = UserException(t("The disc is damaged."))

        /** A text in a field of fixed size. The last byte tells the used length. */
        private fun shortText(data: ByteArray, offset: Int, size: Int): String = text(data, offset, minOf(data.u8(offset + size - 1), size - 1))

        /** The first byte tells how the letters are stored: 8 or 16 bits for each. */
        private fun text(data: ByteArray, offset: Int, length: Int): String = when {
            length < 2 -> ""
            data.u8(offset) == 16 -> String(data, offset + 1, length - 1, Charsets.UTF_16BE)
            else -> String(data, offset + 1, length - 1, Charsets.ISO_8859_1)
        }.trimEnd('\u0000')
    }
}
