package com.psmultitools.core.usb

import com.psmultitools.core.io.Operation
import com.psmultitools.core.io.UserException
import com.psmultitools.core.io.readAt
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertThrows
import org.junit.Assert.assertTrue
import org.junit.Test
import kotlin.random.Random

/** Looks into simulated devices and moves data at any place of large drives. */
class UsbStorageTest {
    private val operation = Operation()

    private fun drives(device: SimulatedDrive, name: String = "Test Stick"): List<UsbDrive> = device.open(operation, name).use { it.drives() }.also { assertEquals(emptyList<String>(), device.violations) }

    @Test
    fun `describes a stick`() {
        val device = SimulatedDrive(SimulatedMedium(16_000_000_000))
        device.medium.put(0, TestVolumes.table(0x0C to 2048))
        device.medium.put(2048 * 512, TestVolumes.fat32(0x12345678))
        val drive = drives(device).single()
        assertEquals(UsbDrive(0, "Test Stick", "0123", 16_000_000_000, 512, isRemovable = true, isWriteProtected = false, volumes = listOf("1234-5678")), drive)
        assertEquals("Test Stick, 14.9 GB", drive.description)
        // Without a name from its USB description.
        assertEquals("Test Stick 3000", drives(device, "").single().name)
    }

    @Test
    fun `knows the slots of a card reader`() {
        val units = listOf(
            SimulatedUnit(null, model = "SD/MMC"),
            SimulatedUnit(SimulatedMedium(1_000_000), model = "Compact Flash"),
            SimulatedUnit(SimulatedMedium(500_000), type = 5, model = "CD"),
            SimulatedUnit(SimulatedMedium(4096, 1000), model = "MS"),
        )
        val device = SimulatedDrive(units)
        val drives = drives(device, "Reader")
        assertEquals(listOf(1, 3), drives.map { it.unit })
        assertEquals(listOf("Reader (Test Compact Flash)", "Reader (Test MS)"), drives.map { it.name })
        assertEquals(listOf(512, 4096), drives.map { it.blockSize })

        val data = Random(1).nextBytes(100 * 4096)
        device.open(operation).use { storage ->
            storage.drives()
            storage.open(drives[1]).use {
                assertTrue(units[3].isLocked)
                it.write(4096, data)
                it.flush()
                assertArrayEquals(data, it.readAt(4096, data.size))
            }
        }
        assertArrayEquals(data, units[3].medium!!.bytes(4096, data.size))
        assertEquals("the other cards stay as they are", 0, device.commands.count { it.isWrite && it.unit != 3 })
        assertEquals(listOf(false, false, false, true), units.map { it.isStopped })
    }

    @Test
    fun `tells when there is nothing to write to`() {
        val empty = SimulatedDrive(listOf(SimulatedUnit(null), SimulatedUnit(null)))
        assertEquals("There is no card in the card reader. Insert one and try again.", assertThrows(UserException::class.java) { drives(empty) }.message)
        // Some card readers answer as if they had a card, but one without a size.
        empty.units.forEach { it.hidesEmptySlot = true }
        assertEquals("There is no card in the card reader. Insert one and try again.", assertThrows(UserException::class.java) { drives(empty) }.message)
        val disc = SimulatedDrive(listOf(SimulatedUnit(SimulatedMedium(500_000), type = 5)))
        assertEquals("This tool cannot talk to the device \"Test Stick\". Use another USB drive.", assertThrows(UserException::class.java) { drives(disc) }.message)
        val dead = SimulatedDrive(SimulatedMedium(500_000))
        dead.fault = { Fault.Silent }
        assertEquals("The drive Test Stick cannot be reached anymore. Connect it again.", assertThrows(UserException::class.java) { drives(dead) }.message)
        val odd = SimulatedDrive(SimulatedMedium(520, 1000))
        assertEquals("This tool cannot talk to the device \"Test Stick\". Use another USB drive.", assertThrows(UserException::class.java) { drives(odd) }.message)
    }

    @Test
    fun `finds the good slot next to a broken one`() {
        val broken = SimulatedUnit(SimulatedMedium(500_000)).also { it.readyAt = Long.MAX_VALUE }
        val device = SimulatedDrive(listOf(broken, SimulatedUnit(SimulatedMedium(500_000))))
        assertEquals(1, drives(device).single().unit)
        assertTrue(assertThrows(UserException::class.java) { drives(SimulatedDrive(listOf(broken))) }.message!!.startsWith("The drive reports the error 02/04/01."))
    }

    @Test
    fun `does not need the number of slots`() {
        val device = SimulatedDrive(SimulatedMedium(1_000_000))
        for (answer in listOf(null, 0, 255)) {
            device.lastUnit = answer
            assertEquals(1, drives(device).size)
        }
    }

    @Test
    fun `reads and writes behind two terabytes`() {
        // The last sizes that fit into the short commands, the first that do not, and a drive with 20 TB.
        for (blocks in listOf(0xFFFFFFFEL, 0xFFFFFFFFL, 0x100000000L, 0x100000001L, 20_000_000_000_000 / 512)) {
            val device = SimulatedDrive(SimulatedMedium(512, blocks), 1024)
            val drive = drives(device).single()
            assertEquals(blocks * 512, drive.size)
            val data = Random(2).nextBytes(300 * 512)
            device.open(operation).use { storage ->
                storage.open(drive).use {
                    for (start in listOf(0, blocks / 2, blocks - 300)) {
                        it.write(start * 512, data)
                        assertArrayEquals(data, it.readAt(start * 512, data.size))
                    }
                }
            }
            for (start in listOf(0, blocks / 2, blocks - 300)) assertArrayEquals(data, device.medium.bytes(start * 512, data.size))
            assertEquals(blocks > 0xFFFFFFFFL, device.commands.any { it.code == 0x8A })
            assertEquals(emptyList<String>(), device.violations)
        }
    }

    @Test
    fun `reads at any position`() {
        val device = SimulatedDrive(SimulatedMedium(4096, 100))
        val content = Random(3).nextBytes(100 * 4096)
        device.medium.put(0, content)
        val drive = drives(device).single()
        device.open(operation).use { storage ->
            storage.open(drive).use {
                for ((position, count) in listOf(0 to 1, 1 to 4095, 4095 to 2, 5000 to 20_000, 100 * 4096 - 7 to 7, 0 to 100 * 4096)) {
                    assertArrayEquals(content.copyOfRange(position, position + count), it.readAt(position.toLong(), count))
                }
                assertEquals(-1, it.read(100 * 4096L, ByteArray(1)))
                assertThrows(IllegalArgumentException::class.java) { it.write(1, ByteArray(4096)) }
                assertThrows(IllegalArgumentException::class.java) { it.write(100 * 4096L, ByteArray(4096)) }
            }
        }
        assertEquals(emptyList<String>(), device.violations)
    }

    @Test
    fun `closes the device`() {
        val device = SimulatedDrive(SimulatedMedium(4_000_000))
        drives(device)
        assertEquals(1, device.closings)
        assertFalse("looking does not put the drive to rest", device.unit.isStopped)
    }

    @Test
    fun `makes readable names`() {
        assertEquals("SanDisk Ultra", UsbDrive.nameOf("SanDisk ", " Ultra           "))
        assertEquals("SanDisk 3.2Gen1", UsbDrive.nameOf("SanDisk", "SanDisk 3.2Gen1"))
        assertEquals("USB Flash Disk", UsbDrive.nameOf("USB\u0000", "Flash \u0000 Disk"))
        assertEquals("Ultra", UsbDrive.nameOf(null, "Ultra"))
        assertEquals("Kingston", UsbDrive.nameOf("Kingston", ""))
        assertEquals("", UsbDrive.nameOf(null, "\uFFFD"))
    }
}
