package com.psmultitools.core.usb

import com.psmultitools.core.io.MemorySource
import com.psmultitools.core.io.parseHex
import com.psmultitools.core.usb.TestVolumes.exFat
import com.psmultitools.core.usb.TestVolumes.ext4
import com.psmultitools.core.usb.TestVolumes.fat16
import com.psmultitools.core.usb.TestVolumes.fat32
import com.psmultitools.core.usb.TestVolumes.gpt
import com.psmultitools.core.usb.TestVolumes.ntfs
import com.psmultitools.core.usb.TestVolumes.table
import org.junit.Assert.assertEquals
import org.junit.Test
import kotlin.random.Random

/** IDs of file systems as Android writes them. */
class DriveVolumesTest {
    /** Puts parts at blocks of a drive and looks for its IDs. */
    private fun ids(blockSize: Int, vararg parts: Pair<Int, ByteArray>): List<String> {
        val drive = ByteArray(200 * blockSize + 2048)
        parts.forEach { (block, data) -> data.copyInto(drive, block * blockSize) }
        return DriveVolumes.idsOf(MemorySource(drive), blockSize)
    }

    @Test
    fun `reads drives without partitions`() {
        assertEquals(listOf("1234-ABCD"), ids(512, 0 to exFat(0x1234ABCD)))
        assertEquals(listOf("0000-00FF"), ids(512, 0 to fat32(0xFF)))
        assertEquals(listOf("FFFF-0001"), ids(512, 0 to fat16(0xFFFF0001.toInt())))
        assertEquals(listOf("A2B4C6D8E0F01234"), ids(512, 0 to ntfs(-0x5D4B39271F0FEDCCL)))
        assertEquals(listOf("00112233-4455-6677-8899-aabbccddeeff"), ids(512, 0 to ext4(parseHex("00112233445566778899AABBCCDDEEFF")!!)))
        assertEquals(emptyList<String>(), ids(512))
    }

    @Test
    fun `follows all kinds of partitions`() {
        for (blockSize in listOf(512, 4096)) {
            assertEquals(listOf("0000-0001", "0000-0002"), ids(blockSize, 0 to table(0x0C to 10, 0 to 0, 0x07 to 50), 10 to fat32(1), 50 to exFat(2)))
            // Two logical partitions in an extended one. The place of the next table counts from the extended partition.
            assertEquals(
                listOf("0000-0001", "0000-0002", "0000-0003"),
                ids(blockSize, 0 to table(0x0C to 10, 0x0F to 40), 10 to fat32(1), 40 to table(0x07 to 5, 0x05 to 30), 45 to exFat(2), 70 to table(0x07 to 5), 75 to exFat(3)),
            )
            assertEquals(listOf("0000-0001", "0000-0002"), ids(blockSize, 0 to table(0xEE to 1), 1 to gpt(blockSize, 40, 0, 80), 40 to fat32(1), 80 to exFat(2)))
        }
    }

    @Test
    fun `ends with damaged tables`() {
        assertEquals(emptyList<String>(), ids(512, 0 to table(0x0C to Int.MAX_VALUE, 0x05 to -1)))
        assertEquals("a chain that leads back", listOf("0000-0002"), ids(512, 0 to table(0x05 to 40), 40 to table(0x07 to 5, 0x05 to 0x7FFFFFFF), 45 to exFat(2)))
        assertEquals(emptyList<String>(), ids(512, 0 to table(0x05 to 40), 40 to table(0x05 to 0)))
        assertEquals(emptyList<String>(), DriveVolumes.idsOf(MemorySource(ByteArray(0)), 512))
        assertEquals(emptyList<String>(), DriveVolumes.idsOf(MemorySource(table(0x0C to 1)), 512))
        val random = Random(1)
        repeat(300) {
            val drive = random.nextBytes(20_000)
            table(0xEE to 1, 0x05 to random.nextInt(), 0x07 to random.nextInt(40)).copyInto(drive, 0, 440)
            if (it % 2 == 0) "EFI PART".toByteArray().copyInto(drive, 512) else drive[450] = 5
            drive[510] = 0x55
            drive[511] = 0xAA.toByte()
            DriveVolumes.idsOf(MemorySource(drive), 512)
        }
    }
}
