package com.psmultitools.core.discs

import com.psmultitools.core.io.Operation
import com.psmultitools.core.io.RandomTarget
import com.psmultitools.core.io.StorageFile
import com.psmultitools.core.io.StorageFolder
import com.psmultitools.core.io.TargetStream
import com.psmultitools.core.io.UserException
import com.psmultitools.core.io.copyTo
import com.psmultitools.core.io.hasAt
import com.psmultitools.core.io.putU16le
import com.psmultitools.core.io.readAt
import com.psmultitools.core.io.requireSpace
import com.psmultitools.core.io.u16le
import com.psmultitools.core.io.u8
import com.psmultitools.core.text.t
import java.io.DataInputStream

/**
 * State of an image for [EsrPatch].
 * @property isPatched True when the image contains the patch.
 * @property isAreaFree False when the sectors that the patch uses contain data. Removing the patch cannot bring this data back.
 */
data class EsrState(val isPatched: Boolean, val isAreaFree: Boolean)

/**
 * Adds the DVD video structure that ESR needs to a PS2 DVD image, and removes it. A few sectors at the start of the image change.
 * The result is the same as that of esrpatch and esrunpatch.
 */
object EsrPatch {
    private const val SECTOR_SIZE = 2048

    // UDF describes the disc twice: the partition is in sector 34 and in its copy in sector 50. Both originals are kept in free sectors.
    private const val PARTITION = 34
    private const val PARTITION_COPY = 50
    private const val BACKUP = 14
    private const val BACKUP_COPY = 15

    /** Sector of the video structure. The patched partition starts here. */
    private const val VIDEO = 128
    private const val VIDEO_SECTORS = 12

    /** Checks whether an image can be patched and whether it is. */
    fun check(file: StorageFile): EsrState = file.open().use { check(readStart(it.size, file.name) { count -> it.readAt(0, count) }, file.name) }

    /** Adds the patch to the file itself. */
    fun apply(file: StorageFile) = file.edit().use { apply(it, file.name) }

    /** Removes the patch from the file itself. */
    fun remove(file: StorageFile) = file.edit().use { remove(it, file.name) }

    /** Writes a copy with or without the patch. The original stays as it is. */
    fun copy(file: StorageFile, folder: StorageFolder, name: String, isPatched: Boolean, operation: Operation): StorageFile {
        if (folder.wouldReplace(name, listOf(file))) throw UserException(t("The new files would have the same names as the source files. Choose another name or folder."))
        // Tells what is wrong before the image is copied for minutes.
        val state = check(file)
        if (isPatched && state.isPatched) throw UserException(t("{0} is already patched.", file.name))
        if (!isPatched && !state.isPatched) throw UserException(t("{0} is not patched.", file.name))
        return file.open().use { source ->
            folder.requireSpace(source.size)
            folder.create(name).use { target ->
                TargetStream(target.target).use { source.copyTo(it, operation, status = t("Copying {0}", file.name)) }
                if (isPatched) apply(target.target, file.name) else remove(target.target, file.name)
                target.commit()
            }
        }
    }

    private fun apply(image: RandomTarget, name: String) {
        val start = readStart(image.size, name) { image.readAt(0, it) }
        if (check(start, name).isPatched) throw UserException(t("{0} is already patched.", name))
        val video = videoStructure()
        val first = sector(start, PARTITION)
        val second = sector(start, PARTITION_COPY)
        // The originals are stored first. When something goes wrong after that, removing the patch brings them back.
        image.writeSector(BACKUP, first + second)
        image.writeSector(VIDEO, video)
        image.writeSector(PARTITION, redirect(first))
        image.writeSector(PARTITION_COPY, redirect(second))
    }

    private fun remove(image: RandomTarget, name: String) {
        val start = readStart(image.size, name) { image.readAt(0, it) }
        if (!check(start, name).isPatched) throw UserException(t("{0} is not patched.", name))
        image.writeSector(PARTITION, sector(start, BACKUP))
        image.writeSector(PARTITION_COPY, sector(start, BACKUP_COPY))
        image.writeSector(BACKUP, ByteArray(2 * SECTOR_SIZE))
        image.writeSector(VIDEO, ByteArray(VIDEO_SECTORS * SECTOR_SIZE))
    }

    /** All sectors that matter here. */
    private fun readStart(size: Long, name: String, read: (Int) -> ByteArray): ByteArray {
        val count = (VIDEO + VIDEO_SECTORS) * SECTOR_SIZE
        if (size < count) throw UserException(t("{0} is too small for a PS2 DVD image.", name))
        return read(count)
    }

    private fun check(start: ByteArray, name: String): EsrState {
        // The marks of the file systems are in the sectors from 17 on.
        if ((17 until 80).none { start.hasAt(it * SECTOR_SIZE + 1, "NSR") }) {
            throw UserException(t("{0} has no UDF part. Only images of PS2 DVDs with 2048 bytes per sector can be patched, not CD games.", name))
        }
        val isPatched = isPartition(start, BACKUP)
        if (!isPartition(start, PARTITION) || !isPartition(start, PARTITION_COPY)) {
            throw UserException(t("The UDF part of {0} is not built like that of a PS2 DVD. The image was not changed.", name))
        }
        return EsrState(isPatched, isPatched || (isEmpty(start, BACKUP, 2) && isEmpty(start, VIDEO, VIDEO_SECTORS)))
    }

    /** Lets the partition start at the video structure. */
    private fun redirect(descriptor: ByteArray): ByteArray {
        val changed = descriptor.copyOf()
        changed.putU16le(188, VIDEO)
        changed.putU16le(8, crc16(changed, 16, minOf(changed.u16le(10), SECTOR_SIZE - 16)))
        // The fifth byte is the sum of the other 15 bytes of the tag.
        changed[4] = (0 until 16).sumOf { if (it == 4) 0 else changed.u8(it) }.toByte()
        return changed
    }

    /** CRC-16 with the polynomial 0x1021, as UDF uses it. */
    private fun crc16(data: ByteArray, offset: Int, count: Int): Int {
        var crc = 0
        for (i in offset until offset + count) {
            crc = crc xor (data.u8(i) shl 8)
            repeat(8) { crc = (if ((crc and 0x8000) != 0) (crc shl 1) xor 0x1021 else crc shl 1) and 0xFFFF }
        }
        return crc
    }

    /** Partition descriptor of UDF: tag 5 with the content "+NSR02" or "+NSR03". */
    private fun isPartition(start: ByteArray, sector: Int): Boolean = start.u16le(sector * SECTOR_SIZE) == 5 && start.hasAt(sector * SECTOR_SIZE + 25, "+NSR")

    private fun isEmpty(start: ByteArray, sector: Int, count: Int): Boolean = (sector * SECTOR_SIZE until (sector + count) * SECTOR_SIZE).all { start[it] == 0.toByte() }

    private fun sector(start: ByteArray, sector: Int): ByteArray = start.copyOfRange(sector * SECTOR_SIZE, (sector + 1) * SECTOR_SIZE)

    private fun RandomTarget.writeSector(sector: Int, data: ByteArray) = write(sector.toLong() * SECTOR_SIZE, data)

    /** A folder VIDEO_TS with an empty video, starting with its UDF structures. */
    private fun videoStructure(): ByteArray {
        val stream = EsrPatch::class.java.getResourceAsStream("esr-dvd-video.bin") ?: error("The video structure is missing.")
        return DataInputStream(stream).use { input -> ByteArray(VIDEO_SECTORS * SECTOR_SIZE).also { input.readFully(it) } }
    }
}
