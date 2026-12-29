package com.psmultitools.core.usb

import com.psmultitools.core.io.RandomSource
import com.psmultitools.core.io.hasAt
import com.psmultitools.core.io.i64le
import com.psmultitools.core.io.quietly
import com.psmultitools.core.io.readUpTo
import com.psmultitools.core.io.toHex
import com.psmultitools.core.io.u16le
import com.psmultitools.core.io.u32le
import com.psmultitools.core.io.u8

/** Finds the IDs of the file systems on a drive, in the spelling of Android: "1234-ABCD" for FAT and exFAT. They tell whether a file lies on this drive. */
internal object DriveVolumes {
    private const val MOST_PARTITIONS = 128
    private const val PROTECTIVE = 0xEE
    private val EXTENDED = setOf(0x05, 0x0F, 0x85)

    /** Leaves out the parts that the drive cannot read. */
    fun idsOf(drive: RandomSource, blockSize: Int): List<String> {
        val ids = LinkedHashSet<String>()
        quietly {
            val first = drive.readUpTo(0, HEAD)
            val id = idOf(first)
            // Many sticks have a file system without a table of partitions before it.
            if (id != null) ids += id else startsOf(drive, first, blockSize).forEach { start -> quietly { idOf(drive.readUpTo(start, HEAD))?.let(ids::add) } }
        }
        return ids.toList()
    }

    /** Positions of the partitions in bytes. */
    private fun startsOf(drive: RandomSource, first: ByteArray, blockSize: Int): List<Long> {
        if (first.size < 512 || first.u16le(510) != 0xAA55) return emptyList()
        val entries = entriesOf(first)
        if (entries.any { it.type == PROTECTIVE }) return gptStarts(drive, blockSize)
        val starts = ArrayList<Long>()
        for (entry in entries) {
            if (entry.type !in EXTENDED) {
                starts += entry.start * blockSize
                continue
            }
            // An extended partition is a chain of tables. Each has one partition and the way to the next table.
            var table = entry.start
            while (starts.size < MOST_PARTITIONS) {
                val inside = entriesOf(drive.readUpTo(table * blockSize, 512))
                inside.firstOrNull { it.type !in EXTENDED }?.let { starts += (table + it.start) * blockSize }
                val next = inside.firstOrNull { it.type in EXTENDED } ?: break
                if (entry.start + next.start <= table) break
                table = entry.start + next.start
            }
        }
        return starts
    }

    private class Entry(val type: Int, val start: Long)

    private fun entriesOf(sector: ByteArray): List<Entry> {
        if (sector.size < 512 || sector.u16le(510) != 0xAA55) return emptyList()
        return List(4) { 446 + it * 16 }.map { Entry(sector.u8(it + 4), sector.u32le(it + 8)) }.filter { it.type != 0 && it.start != 0L }
    }

    private fun gptStarts(drive: RandomSource, blockSize: Int): List<Long> {
        val header = drive.readUpTo(blockSize.toLong(), 92)
        if (!header.hasAt(0, "EFI PART")) return emptyList()
        val table = header.i64le(72)
        val count = header.u32le(80).coerceAtMost(MOST_PARTITIONS.toLong()).toInt()
        val size = header.u32le(84)
        if (size !in 128..4096 || table !in 2..drive.size / blockSize) return emptyList()
        val entries = drive.readUpTo(table * blockSize, count * size.toInt())
        return (0..entries.size - size.toInt() step size.toInt()).filter { at -> (0 until 16).any { entries[at + it] != 0.toByte() } }.map { entries.i64le(it + 32) * blockSize }
    }

    /** ID of a file system from its first bytes. Null when there is none that Android knows. */
    private fun idOf(head: ByteArray): String? = when {
        head.size < HEAD -> null
        head.hasAt(3, "EXFAT   ") -> shortId(head, 100)
        head.hasAt(3, "NTFS    ") -> reversed(head, 72, 8)
        isFat(head) -> shortId(head, if (head.u16le(22) == 0) 67 else 39)
        head.u16le(EXT + 56) == 0xEF53 -> head.toHex(EXT + 104, 16).lowercase().let { "${it.take(8)}-${it.substring(8, 12)}-${it.substring(12, 16)}-${it.substring(16, 20)}-${it.drop(20)}" }
        else -> null
    }

    private fun isFat(head: ByteArray): Boolean {
        val sectorsPerCluster = head.u8(13)
        return head.u16le(510) == 0xAA55 && head.u16le(11) in setOf(512, 1024, 2048, 4096) && sectorsPerCluster != 0 && sectorsPerCluster and (sectorsPerCluster - 1) == 0 &&
            head.u16le(14) != 0 && head.u8(16) in 1..2 && (head.u8(21) == 0xF0 || head.u8(21) >= 0xF8)
    }

    private fun shortId(head: ByteArray, offset: Int): String = reversed(head, offset, 4).let { "${it.take(4)}-${it.drop(4)}" }

    private fun reversed(head: ByteArray, offset: Int, count: Int): String = head.copyOfRange(offset, offset + count).reversedArray().toHex()

    /** The part with the IDs of all file systems. The one of ext2 to ext4 starts at 1024. */
    private const val HEAD = 2048
    private const val EXT = 1024
}
