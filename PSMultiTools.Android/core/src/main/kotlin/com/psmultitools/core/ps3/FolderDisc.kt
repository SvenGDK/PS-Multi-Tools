package com.psmultitools.core.ps3

import com.psmultitools.core.discs.compareCapitals
import com.psmultitools.core.discs.openJoined
import com.psmultitools.core.formats.SfoFile
import com.psmultitools.core.io.Operation
import com.psmultitools.core.io.RandomSource
import com.psmultitools.core.io.StorageEntry
import com.psmultitools.core.io.StorageFile
import com.psmultitools.core.io.StorageFolder
import com.psmultitools.core.io.UserException
import com.psmultitools.core.io.fileAt
import com.psmultitools.core.io.putI32be
import com.psmultitools.core.io.putI32le
import com.psmultitools.core.io.putU16be
import com.psmultitools.core.io.putU16le
import com.psmultitools.core.io.quietly
import com.psmultitools.core.io.sha256
import com.psmultitools.core.text.t
import java.io.EOFException
import java.time.Instant
import java.time.OffsetDateTime
import java.time.ZoneOffset
import java.time.format.DateTimeFormatter
import java.util.Locale

/**
 * A folder that a console reads as a disc image: ISO 9660 and Joliet, for games with the disc header of the PS3. Nothing is written, only the tables are in memory.
 * Order and position of all files are the same as in images of makeps3iso, which are known to work with all backup managers. The firmware update in PS3_UPDATE is left out.
 */
internal class FolderDisc private constructor(gameFolder: List<StorageFolder>, name: String, private val titleId: String?, operation: Operation) : RandomSource {
    private val folders = ArrayList<Folder>()
    private val files = ArrayList<SourceFile>()

    /** The same folder always gives the same image, so a console that connects again reads the same data. */
    private val date = timeOf(gameFolder.maxOf { it.modified })
    private val label = if (titleId != null) "PS3VOLUME" else name.take(16)
    private var basicTableSize = 9
    private var wideTableSize = 9
    private var firstFileSector = 0L
    private var sectorCount = 0L
    private val head: ByteArray

    /** Files that were read last. Games read from a few large files at the same time. */
    private val open = object : LinkedHashMap<SourceFile, RandomSource>(16, 0.75f, true) {
        override fun removeEldestEntry(eldest: MutableMap.MutableEntry<SourceFile, RandomSource>): Boolean {
            if (size <= MOST_OPEN) return false
            quietly { eldest.value.close() }
            return true
        }
    }

    init {
        readFolder(gameFolder, "", null, operation)
        sortFolders(operation)
        placeEverything()
        head = createHead()
    }

    override val size: Long get() = sectorCount * SECTOR_SIZE

    @Synchronized
    override fun read(position: Long, buffer: ByteArray, offset: Int, count: Int): Int {
        if (position >= size) return -1
        if (position < head.size) {
            val part = minOf(count.toLong(), head.size - position).toInt()
            System.arraycopy(head, position.toInt(), buffer, offset, part)
            return part
        }
        val file = fileAt(position / SECTOR_SIZE)
        val inside = position - file.sector * SECTOR_SIZE
        if (inside < file.size) {
            val read = open.getOrPut(file) { file.parts.openJoined() }.read(inside, buffer, offset, minOf(count.toLong(), file.size - inside).toInt())
            if (read <= 0) throw EOFException()
            return read
        }
        // The rest of the last sector of a file.
        val part = minOf(count.toLong(), sectorsOf(file.size) * SECTOR_SIZE - inside).toInt()
        buffer.fill(0, offset, offset + part)
        return part
    }

    @Synchronized
    override fun close() {
        open.values.forEach { quietly { it.close() } }
        open.clear()
    }

    /** The file with a sector. Empty files have the same sector as the next one. */
    private fun fileAt(sector: Long): SourceFile {
        var low = 0
        var high = files.size - 1
        while (low < high) {
            val middle = (low + high + 1) / 2
            if (files[middle].sector <= sector) low = middle else high = middle - 1
        }
        return files[low]
    }

    // --- Layout ---

    /** Reads a folder and then its subfolders, one after the other. */
    private fun readFolder(sources: List<StorageFolder>, name: String, parent: Folder?, operation: Operation) {
        operation.throwIfCancelled()
        if (folders.size >= MAX_FOLDERS) throw UserException(t("The game has more than {0} folders. This does not fit into a disc image.", MAX_FOLDERS))
        val folder = Folder(name, parent, timeOf(sources[0].modified))
        folders += folder

        val isLeftOut = titleId != null && name.equals("PS3_UPDATE", ignoreCase = true)
        val content = contentOf(sources)
        for (file in SplitFiles.joinParts(content.map { it[0] }, isLeftOut)) folder.files += SourceFile(file.name, file.parts, file.size, timeOf(file.modified))
        val subfolders = content.filter { it[0] is StorageFolder }.map { it.filterIsInstance<StorageFolder>() }
        val basicNames = subfolders.map { basicBytes(it[0].name) }
        val wideNames = subfolders.map { wideBytes(it[0].name) }
        // makeps3iso reserves the space for the update files although it leaves them out.
        folder.basicSectors = sectorsOf(folder.files, basicNames, isWide = false)
        folder.wideSectors = sectorsOf(folder.files, wideNames, isWide = true)
        if (isLeftOut) folder.files.clear()

        basicTableSize = even(basicTableSize) + basicNames.sumOf { even(8 + it.size) }
        wideTableSize = even(wideTableSize) + wideNames.sumOf { even(8 + it.size) }
        for (subfolder in subfolders) readFolder(subfolder, subfolder[0].name, folder, operation)
    }

    /**
     * Everything in a folder in the order of the disc. Several folders become one, as in the listings of the server: entries with the same name are together. The first one
     * counts, and subfolders are joined, too.
     */
    private fun contentOf(sources: List<StorageFolder>): List<List<StorageEntry>> {
        val content = sources.flatMap { it.list() }.sortedWith { a, b -> compareCapitals(a.name, b.name) }
        return if (sources.size == 1) content.map { listOf(it) } else content.groupBy { it.name.lowercase() }.values.toList()
    }

    /**
     * The path table has to be sorted by the number of the parent folder. The order of folders with the same parent, and with it the position
     * of all files, comes from this exchange sort of makeps3iso.
     */
    private fun sortFolders(operation: Operation) {
        folders.forEachIndexed { i, folder -> folder.number = i + 1 }
        for (n in 1 until folders.size - 1) {
            operation.throwIfCancelled()
            for (m in n + 1 until folders.size) {
                val first = folders[n]
                val second = folders[m]
                if (first.parentNumber <= second.parentNumber) continue
                // The subfolders ask their parent for its number, so they follow this change.
                folders[n] = second
                folders[m] = first
                second.number = n + 1
                first.number = m + 1
            }
        }
        for (folder in folders) folder.parent?.let { it.children += folder }
    }

    private fun placeEverything() {
        var next = maxOf(FIRST_FOLDER_SECTOR, FIRST_PATH_TABLE + 2 * sectorsOf(basicTableSize.toLong()) + 2 * sectorsOf(wideTableSize.toLong()))
        for (folder in folders) {
            folder.basicSector = next
            next += folder.basicSectors
        }
        for (folder in folders) {
            folder.wideSector = next
            next += folder.wideSectors
        }
        firstFileSector = next
        sectorCount = placeFiles(folders[0], next)
        if (firstFileSector * SECTOR_SIZE > MAX_HEAD || sectorCount > 0xFFFFFFFFL) throw UserException(t("The folder is too large for a disc image."))
    }

    /** Places the files of a folder and everything below it. Returns the next free sector. */
    private fun placeFiles(folder: Folder, first: Long): Long {
        var sector = first
        for (file in folder.files) {
            file.sector = sector
            sector += sectorsOf(file.size)
            files += file
        }
        for (child in folder.children) sector = placeFiles(child, sector)
        return sector
    }

    // --- Everything in front of the first file ---

    private fun createHead(): ByteArray {
        val target = ByteArray((firstFileSector * SECTOR_SIZE).toInt())
        titleId?.let { writeDiscHeader(target, it) }
        val basicTable = FIRST_PATH_TABLE.toInt()
        val basicTable2 = basicTable + sectorsOf(basicTableSize.toLong()).toInt()
        val wideTable = basicTable2 + sectorsOf(basicTableSize.toLong()).toInt()
        val wideTable2 = wideTable + sectorsOf(wideTableSize.toLong()).toInt()
        writeDescriptor(target, 16 * SECTOR_SIZE, isWide = false, basicTableSize, basicTable, basicTable2)
        writeDescriptor(target, 17 * SECTOR_SIZE, isWide = true, wideTableSize, wideTable, wideTable2)
        target[18 * SECTOR_SIZE] = 255.toByte()
        "CD001".toByteArray().copyInto(target, 18 * SECTOR_SIZE + 1)

        writePathTable(target, basicTable * SECTOR_SIZE, isWide = false, isBigEndian = false)
        writePathTable(target, basicTable2 * SECTOR_SIZE, isWide = false, isBigEndian = true)
        writePathTable(target, wideTable * SECTOR_SIZE, isWide = true, isBigEndian = false)
        writePathTable(target, wideTable2 * SECTOR_SIZE, isWide = true, isBigEndian = true)
        for (folder in folders) {
            writeFolder(target, folder, isWide = false)
            writeFolder(target, folder, isWide = true)
        }
        return target
    }

    /** Sector 0: number of plain regions and their first and last sector. Sector 1: name and id of the disc. */
    private fun writeDiscHeader(target: ByteArray, titleId: String) {
        target[3] = 1
        target.putI32be(12, (sectorCount - 1).toInt())
        "PlayStation3".toByteArray().copyInto(target, SECTOR_SIZE)
        target.fill(' '.code.toByte(), SECTOR_SIZE + 0x10, SECTOR_SIZE + 0x30)
        val id = if (titleId[4] == '-') titleId else "${titleId.take(4)}-${titleId.drop(4)}"
        id.take(10).toByteArray(Charsets.US_ASCII).copyInto(target, SECTOR_SIZE + 0x10)
        // Real discs have their disc key data and a checksum here. Backup managers only expect that it is not empty.
        for (i in 0 until 14) sha256("$titleId $i".toByteArray()).copyInto(target, SECTOR_SIZE + 0x40 + i * 32)
    }

    private fun writeDescriptor(target: ByteArray, start: Int, isWide: Boolean, tableSize: Int, table: Int, table2: Int) {
        val blank: Byte = if (isWide) 0 else ' '.code.toByte()
        // The basic file system only allows capital letters and digits. The capital form of some letters is longer, but there is only space for 32 signs.
        val capitals = label.uppercase(Locale.ROOT).take(32).map { if (it in 'A'..'Z' || it in '0'..'9') it else '_' }.joinToString("")
        val text = if (isWide) label.toByteArray(Charsets.UTF_16BE) else capitals.toByteArray()
        target[start] = if (isWide) 2 else 1
        "CD001".toByteArray().copyInto(target, start + 1)
        target[start + 6] = 1
        target.fill(blank, start + 8, start + 72)
        text.copyInto(target, start + 40)
        target.putBoth32(start + 80, sectorCount)
        if (isWide) "%/@".toByteArray().copyInto(target, start + 88)
        target.putBoth16(start + 120, 1)
        target.putBoth16(start + 124, 1)
        target.putBoth16(start + 128, SECTOR_SIZE)
        target.putBoth32(start + 132, tableSize.toLong())
        target.putI32le(start + 140, table)
        target.putI32be(start + 148, table2)
        writeRecord(target, start + 156, folders[0], 34, ownName, isWide)
        // Volume set, publisher, preparer, application, copyright, abstract and bibliographic file.
        target.fill(blank, start + 190, start + 813)
        text.copyInto(target, start + 190)
        date.format(DateTimeFormatter.ofPattern("yyyyMMddHHmmss'00'", Locale.ROOT)).toByteArray().copyInto(target, start + 813)
        for (i in 830 until 881 step 17) target.fill('0'.code.toByte(), start + i, start + i + 16)
        target[start + 881] = 1
    }

    private fun writePathTable(target: ByteArray, start: Int, isWide: Boolean, isBigEndian: Boolean) {
        var position = start
        for (folder in folders) {
            val name = if (folder.parent == null) ownName else folder.nameFor(isWide)
            target[position] = name.size.toByte()
            val sector = folder.sectorFor(isWide).toInt()
            if (isBigEndian) {
                target.putI32be(position + 2, sector)
                target.putU16be(position + 6, folder.parentNumber)
            } else {
                target.putI32le(position + 2, sector)
                target.putU16le(position + 6, folder.parentNumber)
            }
            name.copyInto(target, position + 8)
            position += even(8 + name.size)
        }
    }

    private fun writeFolder(target: ByteArray, folder: Folder, isWide: Boolean) {
        val start = (folder.sectorFor(isWide) * SECTOR_SIZE).toInt()
        writeRecord(target, start, folder, 40, ownName, isWide)
        writeRecord(target, start + 40, folder.parent ?: folder, 40, parentName, isWide)
        var position = start + 80
        for (file in folder.files) {
            val name = file.nameFor(isWide)
            val size = recordSize(name.size)
            var sector = file.sector
            var left = file.size
            for (i in file.extentCount downTo 1) {
                position = placeRecord(position, size)
                val length = minOf(left, MAX_EXTENT)
                writeRecord(target, position, size, sector, length, file.time, if (i > 1) 0x80 else 0, name)
                position += size
                sector += sectorsOf(length)
                left -= length
            }
        }
        for (child in folder.children) {
            val name = child.nameFor(isWide)
            val size = recordSize(name.size)
            position = placeRecord(position, size)
            writeRecord(target, position, child, size, name, isWide)
            position += size
        }
    }

    private fun writeRecord(target: ByteArray, start: Int, folder: Folder, size: Int, name: ByteArray, isWide: Boolean) =
        writeRecord(target, start, size, folder.sectorFor(isWide), (if (isWide) folder.wideSectors else folder.basicSectors).toLong() * SECTOR_SIZE, folder.time, 2, name)

    private fun writeRecord(target: ByteArray, start: Int, size: Int, sector: Long, length: Long, time: OffsetDateTime, flags: Int, name: ByteArray) {
        target[start] = size.toByte()
        target.putBoth32(start + 2, sector)
        target.putBoth32(start + 10, length)
        target[start + 18] = (time.year - 1900).coerceIn(0, 255).toByte()
        target[start + 19] = time.monthValue.toByte()
        target[start + 20] = time.dayOfMonth.toByte()
        target[start + 21] = time.hour.toByte()
        target[start + 22] = time.minute.toByte()
        target[start + 23] = time.second.toByte()
        target[start + 25] = flags.toByte()
        target.putBoth16(start + 28, 1)
        target[start + 32] = name.size.toByte()
        name.copyInto(target, start + 33)
    }

    private fun ByteArray.putBoth32(offset: Int, value: Long) {
        putI32le(offset, value.toInt())
        putI32be(offset + 4, value.toInt())
    }

    private fun ByteArray.putBoth16(offset: Int, value: Int) {
        putU16le(offset, value)
        putU16be(offset + 2, value)
    }

    private class Folder(name: String, val parent: Folder?, val time: OffsetDateTime) {
        private val basicName = basicBytes(name)
        private val wideName = wideBytes(name)

        /** Number in the path table, from 1. */
        var number = 0
        val files = ArrayList<SourceFile>()
        val children = ArrayList<Folder>()
        var basicSectors = 0
        var wideSectors = 0
        var basicSector = 0L
        var wideSector = 0L

        val parentNumber: Int get() = parent?.number ?: 1

        fun nameFor(isWide: Boolean): ByteArray = if (isWide) wideName else basicName

        fun sectorFor(isWide: Boolean): Long = if (isWide) wideSector else basicSector
    }

    private class SourceFile(name: String, val parts: List<StorageFile>, val size: Long, val time: OffsetDateTime) {
        private val basicName = basicBytes(name) + ";1".toByteArray()
        private val wideName = wideBytes(name) + ";1".toByteArray(Charsets.UTF_16BE)
        val extentCount: Int = if (size == 0L) 1 else ((size + MAX_EXTENT - 1) / MAX_EXTENT).toInt()
        var sector = 0L

        fun nameFor(isWide: Boolean): ByteArray = if (isWide) wideName else basicName
    }

    companion object {
        private const val SECTOR_SIZE = 2048
        private const val MAX_FOLDERS = 4096
        private const val MAX_HEAD = 32L shl 20
        private const val MOST_OPEN = 12
        private const val PARAMETERS = "PS3_GAME/PARAM.SFO"

        /** Largest part of a file in one directory entry. Larger files have several entries. */
        private const val MAX_EXTENT = 0xFFFFF800L
        private const val FIRST_PATH_TABLE = 20L
        private const val FIRST_FOLDER_SECTOR = 32L

        /** The names that stand for the folder itself and for its parent. */
        private val ownName = byteArrayOf(0)
        private val parentName = byteArrayOf(1)

        /**
         * Reads the names and sizes of all files and calculates their places.
         * @param folders The folder of the disc, several when lists join them.
         * @param isGame True for a PS3 game, false for a plain data disc, null when the content decides.
         */
        fun create(folders: List<StorageFolder>, name: String, isGame: Boolean?, operation: Operation = Operation()): FolderDisc {
            val parameters = if (isGame == false) null else folders.firstNotNullOfOrNull { it.fileAt(PARAMETERS) }
            if (parameters == null) {
                if (isGame == true) throw UserException(t("{0} is not a disc game. Choose the folder that contains PS3_GAME with the file PARAM.SFO.", name))
                return FolderDisc(folders, name, null, operation)
            }
            val id = SfoFile.load(parameters).text("TITLE_ID")
            if (id.length < 5) throw UserException(t("PARAM.SFO has no title ID. The game folder is damaged."))
            return FolderDisc(folders, name, id, operation)
        }

        private fun timeOf(modified: Long): OffsetDateTime = Instant.ofEpochMilli(modified).atOffset(ZoneOffset.UTC)

        private fun even(size: Int): Int = size + (size and 1)

        private fun sectorsOf(size: Long): Long = (size + SECTOR_SIZE - 1) / SECTOR_SIZE

        /** 33 bytes, the name and 6 bytes for extensions, with an even length. */
        private fun recordSize(nameLength: Int): Int = even(39 + nameLength)

        /** Size of a folder in sectors. Entries never cross the end of a sector. */
        private fun sectorsOf(files: List<SourceFile>, subfolders: List<ByteArray>, isWide: Boolean): Int {
            // The folder itself and its parent.
            var size = 80
            fun add(nameLength: Int) {
                val record = recordSize(nameLength)
                size = placeRecord(size, record) + record
            }
            for (file in files) repeat(file.extentCount) { add(file.nameFor(isWide).size) }
            for (name in subfolders) add(name.size)
            return sectorsOf(size.toLong()).toInt()
        }

        private fun placeRecord(position: Int, size: Int): Int = if ((position and (SECTOR_SIZE - 1)) + size > SECTOR_SIZE) (position or (SECTOR_SIZE - 1)) + 1 else position

        private fun basicBytes(name: String): ByteArray {
            val bytes = name.toByteArray()
            for (i in bytes.indices) if (bytes[i] in 'a'.code..'z'.code) bytes[i] = (bytes[i] - 32).toByte()
            return checkLength(bytes, name)
        }

        private fun wideBytes(name: String): ByteArray = checkLength(name.toByteArray(Charsets.UTF_16BE), name)

        /** An entry with its name and ";1" has at most 255 bytes. */
        private fun checkLength(bytes: ByteArray, name: String): ByteArray =
            if (recordSize(bytes.size + 4) <= 255) bytes else throw UserException(t("The name {0} is too long for a disc image. At most about 100 characters are possible.", name))
    }
}
