package com.psmultitools.core.ps3

import com.psmultitools.core.discs.Neighbours
import com.psmultitools.core.discs.OrderedWork
import com.psmultitools.core.discs.compareCapitals
import com.psmultitools.core.discs.openJoined
import com.psmultitools.core.io.ByteSize
import com.psmultitools.core.io.Operation
import com.psmultitools.core.io.StorageFile
import com.psmultitools.core.io.StorageFolder
import com.psmultitools.core.io.UserException
import com.psmultitools.core.io.copyTo
import com.psmultitools.core.io.putI32be
import com.psmultitools.core.io.putI32le
import com.psmultitools.core.io.putU16be
import com.psmultitools.core.io.putU16le
import com.psmultitools.core.io.readFully
import com.psmultitools.core.io.writeZeros
import com.psmultitools.core.text.t
import java.security.SecureRandom
import java.time.Instant
import java.time.OffsetDateTime
import java.time.ZoneOffset
import java.time.format.DateTimeFormatter

/**
 * Builds a PS3 disc image from a game folder: ISO 9660 and Joliet with the disc header of the PS3. Order and position of all files are the same
 * as in images of makeps3iso, which are known to work with all backup managers. The firmware update in PS3_UPDATE is left out.
 */
class Ps3IsoBuilder private constructor(gameFolder: StorageFolder, private val titleId: String, operation: Operation) {
    private val folders = ArrayList<Folder>()
    private val files = ArrayList<SourceFile>()

    /** Date of the image, and of files whose date is not known. */
    private val now = Instant.now().atOffset(ZoneOffset.UTC)
    private var basicTableSize = 9
    private var wideTableSize = 9
    private var firstFolderSector = 0L
    private var firstFileSector = 0L
    private var sectorCount = 0L

    init {
        readFolder(gameFolder, "", null, operation)
        sortFolders(operation)
        placeEverything()
    }

    /** Everything in front of the first file. */
    internal fun writeHead(write: (ByteArray) -> Unit) {
        write(createTables())
        for (folder in folders) write(createFolder(folder, isWide = false))
        for (folder in folders) write(createFolder(folder, isWide = true))
    }

    private fun write(folder: StorageFolder, name: String, split: Boolean, operation: Operation): List<StorageFile> {
        val size = sectorCount * SECTOR_SIZE
        return SplitWriter(folder, name, size, split).use { target ->
            writeHead { target.write(it) }
            var done = firstFileSector * SECTOR_SIZE
            var next = 0
            // Opening a file takes longer than reading a small one, so several small files are read at the same time.
            OrderedWork.process(
                operation,
                create = { FilePiece() },
                read = { piece -> files.getOrNull(next++)?.let { piece.file = it } != null },
                work = { it.load() },
                write = { piece ->
                    val file = piece.file
                    operation.log(t("{0}, sector {1}, {2}", file.name, file.sector, ByteSize.format(file.size)))
                    operation.report(done, size, t("Adding {0}", file.name))
                    if (piece.isLoaded) {
                        target.write(piece.buffer, 0, file.size.toInt())
                    } else {
                        file.parts.openJoined().use { source ->
                            file.requireSize(source.size)
                            source.copyTo(target, operation, 0, file.size, done, size)
                        }
                    }
                    val padding = -file.size and (SECTOR_SIZE - 1L)
                    target.writeZeros(padding)
                    done += file.size + padding
                },
            )
            operation.report(size, size)
            target.commit()
        }
    }

    // --- Layout ---

    /** Reads a folder and then its subfolders, one after the other. */
    private fun readFolder(source: StorageFolder, name: String, parent: Folder?, operation: Operation) {
        operation.throwIfCancelled()
        if (folders.size >= MAX_FOLDERS) throw UserException(t("The game has more than {0} folders. This does not fit into a disc image.", MAX_FOLDERS))
        val folder = Folder(name, parent, timeOf(source.modified))
        folders += folder

        val content = source.list().sortedWith { a, b -> compareCapitals(a.name, b.name) }
        val found = content.filterIsInstance<StorageFile>()
        val neighbours = Neighbours(files = found)
        for (file in found) {
            if (!SplitFiles.isPart(file.name) || SplitFiles.joinedName(file.name).endsWith(".iso", ignoreCase = true)) {
                folder.files += SourceFile(file.name, listOf(file), file.size, timeOf(file.modified))
            } else if (!SplitFiles.isLaterPart(file.name)) {
                // "file.66600" and the following parts become one file on the disc.
                val parts = SplitFiles.partsOf(file, neighbours)
                folder.files += SourceFile(SplitFiles.joinedName(file.name), parts, parts.sumOf { it.size }, timeOf(file.modified))
            }
        }
        val subfolders = content.filterIsInstance<StorageFolder>()
        val basicNames = subfolders.map { basicBytes(it.name) }
        val wideNames = subfolders.map { wideBytes(it.name) }
        // makeps3iso reserves the space for the update files although it leaves them out.
        folder.basicSectors = sectorsOf(folder.files, basicNames, isWide = false)
        folder.wideSectors = sectorsOf(folder.files, wideNames, isWide = true)
        if (name.equals("PS3_UPDATE", ignoreCase = true)) folder.files.clear()

        basicTableSize = even(basicTableSize) + basicNames.sumOf { even(8 + it.size) }
        wideTableSize = even(wideTableSize) + wideNames.sumOf { even(8 + it.size) }
        for (subfolder in subfolders) readFolder(subfolder, subfolder.name, folder, operation)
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
        var next = maxOf(FIRST_FOLDER_SECTOR, FIRST_PATH_TABLE + 2 * sectors(basicTableSize.toLong()) + 2 * sectors(wideTableSize.toLong()))
        firstFolderSector = next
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
        check(sectorCount <= 0xFFFFFFFFL) { "The image has too many sectors." }
    }

    /** Places the files of a folder and everything below it. Returns the next free sector. */
    private fun placeFiles(folder: Folder, first: Long): Long {
        var sector = first
        for (file in folder.files) {
            file.sector = sector
            sector += sectors(file.size)
            files += file
        }
        for (child in folder.children) sector = placeFiles(child, sector)
        return sector
    }

    private fun timeOf(modified: Long): OffsetDateTime = if (modified > 0) Instant.ofEpochMilli(modified).atOffset(ZoneOffset.UTC) else now

    // --- Tables ---

    /** Disc header, volume descriptors and path tables. */
    private fun createTables(): ByteArray {
        val tables = ByteArray((firstFolderSector * SECTOR_SIZE).toInt())
        writeDiscHeader(tables)
        val basicTable = FIRST_PATH_TABLE.toInt()
        val basicTable2 = basicTable + sectors(basicTableSize.toLong()).toInt()
        val wideTable = basicTable2 + sectors(basicTableSize.toLong()).toInt()
        val wideTable2 = wideTable + sectors(wideTableSize.toLong()).toInt()
        writeDescriptor(tables, 16 * SECTOR_SIZE, isWide = false, basicTableSize, basicTable, basicTable2)
        writeDescriptor(tables, 17 * SECTOR_SIZE, isWide = true, wideTableSize, wideTable, wideTable2)
        tables[18 * SECTOR_SIZE] = 255.toByte()
        "CD001".toByteArray().copyInto(tables, 18 * SECTOR_SIZE + 1)

        writePathTable(tables, basicTable * SECTOR_SIZE, isWide = false, isBigEndian = false)
        writePathTable(tables, basicTable2 * SECTOR_SIZE, isWide = false, isBigEndian = true)
        writePathTable(tables, wideTable * SECTOR_SIZE, isWide = true, isBigEndian = false)
        writePathTable(tables, wideTable2 * SECTOR_SIZE, isWide = true, isBigEndian = true)
        return tables
    }

    /** Sector 0: number of plain regions and their first and last sector. Sector 1: name and id of the disc. */
    private fun writeDiscHeader(target: ByteArray) {
        target[3] = 1
        target.putI32be(12, (sectorCount - 1).toInt())
        "PlayStation3".toByteArray().copyInto(target, SECTOR_SIZE)
        target.fill(' '.code.toByte(), SECTOR_SIZE + 0x10, SECTOR_SIZE + 0x30)
        Ps3GameFolder.dashedId(titleId).take(10).toByteArray(Charsets.US_ASCII).copyInto(target, SECTOR_SIZE + 0x10)
        // Real discs have their disc key data and a checksum here. Backup managers only expect that it is not empty.
        ByteArray(0x1C0).also { SecureRandom().nextBytes(it) }.copyInto(target, SECTOR_SIZE + 0x40)
    }

    private fun writeDescriptor(target: ByteArray, start: Int, isWide: Boolean, tableSize: Int, table: Int, table2: Int) {
        val label = "PS3VOLUME".toByteArray(if (isWide) Charsets.UTF_16BE else Charsets.US_ASCII)
        val blank: Byte = if (isWide) 0 else ' '.code.toByte()
        target[start] = if (isWide) 2 else 1
        "CD001".toByteArray().copyInto(target, start + 1)
        target[start + 6] = 1
        target.fill(blank, start + 8, start + 72)
        label.copyInto(target, start + 40)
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
        label.copyInto(target, start + 190)
        now.format(DateTimeFormatter.ofPattern("yyyyMMddHHmmss'00'", java.util.Locale.ROOT)).toByteArray().copyInto(target, start + 813)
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

    private fun createFolder(folder: Folder, isWide: Boolean): ByteArray {
        val target = ByteArray((if (isWide) folder.wideSectors else folder.basicSectors) * SECTOR_SIZE)
        writeRecord(target, 0, folder, 40, ownName, isWide)
        writeRecord(target, 40, folder.parent ?: folder, 40, parentName, isWide)
        var position = 80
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
                sector += sectors(length)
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
        return target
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

    private class SourceFile(val name: String, val parts: List<StorageFile>, val size: Long, val time: OffsetDateTime) {
        private val basicName = basicBytes(name) + ";1".toByteArray()
        private val wideName = wideBytes(name) + ";1".toByteArray(Charsets.UTF_16BE)
        val extentCount: Int = if (size == 0L) 1 else ((size + MAX_EXTENT - 1) / MAX_EXTENT).toInt()
        var sector = 0L

        fun nameFor(isWide: Boolean): ByteArray = if (isWide) wideName else basicName

        fun requireSize(present: Long) {
            if (present < size) throw UserException(t("{0} changed while the image was being created.", parts[0].location))
        }
    }

    /** A file on its way into the image. Small ones are loaded, the others are copied when it is their turn. */
    private class FilePiece {
        lateinit var file: SourceFile
        var buffer = ByteArray(0)
        var isLoaded = false

        fun load() {
            isLoaded = file.size <= SMALL_FILE
            if (!isLoaded || file.size == 0L) return
            if (buffer.isEmpty()) buffer = ByteArray(SMALL_FILE)
            file.parts.openJoined().use { source ->
                file.requireSize(source.size)
                source.readFully(0, buffer, 0, file.size.toInt())
            }
        }
    }

    companion object {
        private const val SECTOR_SIZE = Ps3Iso.SECTOR_SIZE
        private const val MAX_FOLDERS = 4096
        private const val SMALL_FILE = 1 shl 20

        /** Largest part of a file in one directory entry. Larger files have several entries. */
        private const val MAX_EXTENT = 0xFFFFF800L
        private const val FIRST_PATH_TABLE = 20L
        private const val FIRST_FOLDER_SECTOR = 32L

        /** The names that stand for the folder itself and for its parent. */
        private val ownName = byteArrayOf(0)
        private val parentName = byteArrayOf(1)

        /**
         * Creates the image.
         * @param gameFolder Folder that contains PS3_GAME.
         * @param name Name of the new file. In parts it gets the endings .0, .1 ...
         * @param split Splits images over 4 GB for FAT32 drives.
         * @return The created files.
         */
        fun create(gameFolder: StorageFolder, folder: StorageFolder, name: String, split: Boolean, operation: Operation): List<StorageFile> =
            read(gameFolder, operation).write(folder, name, split, operation)

        /** Reads the names and sizes of all files and calculates their places. */
        internal fun read(gameFolder: StorageFolder, operation: Operation): Ps3IsoBuilder {
            operation.begin(t("Reading the game folder"))
            val id = Ps3GameFolder.readSfo(gameFolder).text("TITLE_ID")
            if (id.length < 5) throw UserException(t("PARAM.SFO has no title ID. The game folder is damaged."))
            return Ps3IsoBuilder(gameFolder, id, operation)
        }

        private fun even(size: Int): Int = size + (size and 1)

        private fun sectors(size: Long): Long = (size + SECTOR_SIZE - 1) / SECTOR_SIZE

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
            return sectors(size.toLong()).toInt()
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
