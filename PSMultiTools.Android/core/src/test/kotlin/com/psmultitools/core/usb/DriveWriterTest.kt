package com.psmultitools.core.usb

import com.psmultitools.core.discs.FakeFile
import com.psmultitools.core.io.MemorySource
import com.psmultitools.core.io.Operation
import com.psmultitools.core.io.RandomSource
import com.psmultitools.core.io.StorageFile
import com.psmultitools.core.io.UserException
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertThrows
import org.junit.Assert.assertTrue
import org.junit.Test
import java.io.IOException
import java.util.concurrent.CancellationException
import java.util.concurrent.atomic.AtomicBoolean
import kotlin.random.Random

/** Writes images to simulated drives, good ones and bad ones. */
class DriveWriterTest {
    private val log = ArrayList<String>()
    private val operation = Operation { synchronized(log) { log += it } }

    private fun image(size: Int) = Random(size).nextBytes(size)

    /** Looks for the drive, closes the device, opens it again and writes, like the app does. */
    private fun write(device: SimulatedDrive, image: ByteArray, volume: String? = null) {
        val drive = device.open(operation).use { it.drives().single() }
        device.open(operation).use { DriveWriter.write(FakeFile("test.img", image), drive, it, operation, volume) }
    }

    private fun failure(device: SimulatedDrive, image: ByteArray, volume: String? = null): String = assertThrows(UserException::class.java) { write(device, image, volume) }.message!!

    /** The stored bytes are the ones of the image, the rest of its last block is zero, and everything behind it is as before. */
    private fun check(device: SimulatedDrive, image: ByteArray) {
        val medium = device.medium
        val blocks = (image.size + medium.blockSize - 1) / medium.blockSize
        assertArrayEquals(image.copyOf(blocks * medium.blockSize), medium.bytes(0, blocks * medium.blockSize))
        val behind = minOf(medium.size - blocks * medium.blockSize, 5000L).toInt()
        assertArrayEquals(SimulatedMedium(medium.blockSize, medium.blocks).bytes(blocks.toLong() * medium.blockSize, behind), medium.bytes(blocks.toLong() * medium.blockSize, behind))
        checkRules(device)
        assertTrue(device.unit.isStopped)
        assertFalse(device.unit.isLocked)
    }

    private fun checkRules(device: SimulatedDrive) {
        assertEquals(emptyList<String>(), device.violations)
        assertEquals(2, device.closings)
    }

    @Test
    fun `writes images of every size with all kinds of ports and blocks`() {
        for (packetSize in listOf(64, 512, 1024)) for (blockSize in listOf(512, 4096)) for (size in listOf(1, 511, 512, 513, 4096, 5000, 614_400, 614_401, 3_000_001)) {
            val device = SimulatedDrive(SimulatedMedium(blockSize, 4000), packetSize)
            if (size > device.medium.size) continue
            val image = image(size)
            write(device, image)
            check(device, image)
            assertEquals("no error may happen on the way", 0, device.resets)
        }
    }

    @Test
    fun `fills a drive to its last block`() {
        for (blockSize in listOf(512, 4096)) {
            val device = SimulatedDrive(SimulatedMedium(blockSize, 1000))
            // Card readers that fail when a long command touches one of the last blocks.
            device.fault = { if ((it.isWrite || it.isRead) && it.blocks > 1 && it.block + it.blocks > 1000 - 8) Fault.Fails(Sense(4, 0x4400)) else null }
            val image = image(1000 * blockSize)
            write(device, image)
            check(device, image)
            assertTrue(log.none { "Error" in it })
        }
    }

    @Test
    fun `uses commands of the length that Linux uses`() {
        for ((packetSize, longest) in listOf(64 to 128, 512 to 240, 1024 to 2048)) {
            val device = SimulatedDrive(SimulatedMedium(20_000_000), packetSize)
            write(device, image(5_000_000))
            assertEquals(longest, device.commands.filter { it.isWrite }.maxOf { it.blocks })
            assertEquals(longest, device.commands.filter { it.isRead }.maxOf { it.blocks })
        }
    }

    @Test
    fun `reports the progress of both halves`() {
        val device = SimulatedDrive(SimulatedMedium(20_000_000))
        val seen = ArrayList<Double>()
        device.fault = {
            if (it.isWrite || it.isRead) operation.progress.value.fraction?.let(seen::add)
            null
        }
        write(device, image(4_000_000))
        assertEquals(seen.sorted(), seen)
        assertTrue(seen.first() < 0.1 && seen.last() > 0.8)
        assertEquals(1.0, operation.progress.value.fraction!!, 0.0)
        assertEquals("the amount is the one of the image", 4_000_000L, operation.progress.value.total)
        assertNull(operation.progress.value.amount)
        assertTrue(log.toString(), "The drive has the same content as the image." in log)
        assertTrue(log.toString(), "Image: test.img, 3.81 MB" in log && "Drive: Test Stick, 19.1 MB, 0123" in log)
    }

    @Test
    fun `stores everything before it reports the end`() {
        val device = SimulatedDrive(SimulatedMedium(4_000_000))
        var isSaved = false
        device.fault = {
            if (it.code == 0x35) isSaved = true
            if (it.isRead && it.index > 20) assertTrue("the comparison has to wait for the cache", isSaved)
            null
        }
        write(device, image(2_000_000))
        assertTrue(isSaved)
        assertEquals(0, device.medium.unsaved)
    }

    @Test
    fun `waits for a drive that starts slowly`() {
        val device = SimulatedDrive(SimulatedMedium(4_000_000))
        device.unit.news += listOf(Sense(6, 0x2900), Sense(6, 0x2800))
        device.unit.readyAt = 6000
        val image = image(100_000)
        write(device, image)
        check(device, image)
        assertTrue(device.clock >= 6000)
    }

    @Test
    fun `starts a drive that is at rest`() {
        val device = SimulatedDrive(SimulatedMedium(4_000_000))
        device.unit.isStopped = true
        val image = image(100_000)
        write(device, image)
        check(device, image)
    }

    @Test
    fun `gives up on a drive that does not get ready`() {
        val device = SimulatedDrive(SimulatedMedium(4_000_000))
        device.unit.readyAt = Long.MAX_VALUE
        assertEquals("The drive reports the error 02/04/01. It may be defective. Use another one.", failure(device, image(1000)))
    }

    @Test
    fun `refuses images that do not fit`() {
        val device = SimulatedDrive(SimulatedMedium(1_024_000))
        assertEquals("test.img is empty.", failure(device, ByteArray(0)))
        assertEquals("test.img has 1000 KB, but the drive holds only 1000 KB.", failure(device, image(1_024_001)))
        assertTrue(device.commands.none { it.isWrite })
        write(device, image(1_024_000))
    }

    @Test
    fun `refuses a file that has grown since the check`() {
        val device = SimulatedDrive(SimulatedMedium(1_024_000))
        val drive = device.open(operation).use { it.drives().single() }
        var size = 1000
        val file = FakeFile("test.img") { MemorySource(ByteArray(size)) }
        size = 2_000_000
        val error = assertThrows(UserException::class.java) { device.open(operation).use { DriveWriter.write(file, drive, it, operation) } }
        assertEquals("test.img does not exist or cannot be read.", error.message)
        assertTrue(device.commands.none { it.isWrite })
    }

    @Test
    fun `refuses hard disks`() {
        val device = SimulatedDrive(listOf(SimulatedUnit(SimulatedMedium(4_000_000), isRemovable = false)))
        assertTrue(failure(device, image(1000)).startsWith("Test Stick is a hard disk or SSD."))
        assertTrue(device.commands.all { it.code == 0x12 })
    }

    @Test
    fun `refuses write-protected drives`() {
        val device = SimulatedDrive(SimulatedMedium(4_000_000))
        device.unit.isWriteProtected = true
        assertTrue(failure(device, image(1000)).startsWith("The drive is write-protected."))
        assertTrue(device.commands.none { it.isWrite })
        // Some drives tell it only when they should take data.
        device.unit.tellsProtection = false
        val message = failure(device, image(1000))
        assertTrue(message, message.startsWith("Writing failed. The drive is write-protected."))
    }

    @Test
    fun `refuses an image that is on the drive itself`() {
        val device = SimulatedDrive(SimulatedMedium(4_000_000))
        device.medium.put(0, TestVolumes.exFat(0x1234ABCD))
        assertEquals("test.img is on the drive that would be overwritten. Copy it to another drive first.", failure(device, image(1000), "1234-ABCD"))
        assertTrue(device.commands.none { it.isWrite })
        write(device, image(1000), "AAAA-BBBB")
    }

    @Test
    fun `refuses another drive than the one of the question`() {
        val device = SimulatedDrive(SimulatedMedium(4_000_000))
        val drive = device.open(operation).use { it.drives().single() }
        device.unit.medium = SimulatedMedium(8_000_000)
        val error = assertThrows(UserException::class.java) { device.open(operation).use { DriveWriter.write(FakeFile("test.img", image(1000)), drive, it, operation) } }
        assertEquals("A different drive is connected now: Test Stick, 7.63 MB. Nothing was written. Choose the drive again.", error.message)
        // Another card with the same size.
        device.unit.medium = SimulatedMedium(4_000_000).also { it.put(0, TestVolumes.exFat(7)) }
        assertThrows(UserException::class.java) { device.open(operation).use { DriveWriter.write(FakeFile("test.img", image(1000)), drive, it, operation) } }
        assertTrue(device.commands.none { it.isWrite })
    }

    @Test
    fun `repeats commands that got lost`() {
        val refusals = listOf(Fault.Fails(Sense(4, 0x4400), 1024), Fault.Fails(Sense(3, 0x0C00)), Fault.FailsLate(Sense(0xB, 0x4700)))
        val faults = refusals + listOf(Fault.Silent, Fault.WrongState, Fault.WrongTag, Fault.Rest(512), Fault.EmptyPacket, Fault.NoData)
        for (packetSize in listOf(64, 512, 1024)) for (tells in listOf(true, false)) for (isOld in listOf(false, true)) for (fault in faults) for (isWrite in listOf(true, false)) {
            if (isWrite && (fault == Fault.EmptyPacket || fault == Fault.NoData)) continue
            val device = SimulatedDrive(SimulatedMedium(8_000_000), packetSize)
            device.tellsPart = tells
            device.hasOldHost = isOld
            var count = 0
            device.fault = { if ((if (isWrite) it.isWrite else it.isRead && it.block > 100) && ++count == 3) fault else null }
            val image = image(if (packetSize == 1024) 5_000_000 else 1_000_000)
            write(device, image)
            check(device, image)
            assertTrue("the fault has to happen: $fault", count >= 3)
        }
    }

    @Test
    fun `copes with devices that count wrong or sign with other letters`() {
        for (signature in listOf(0x53425355, 0x55425355)) for (resultSize in listOf(13, 16)) {
            val device = SimulatedDrive(SimulatedMedium(8_000_000))
            device.countsWrong = true
            device.signature = signature
            device.resultSize = resultSize
            val image = image(2_000_000)
            write(device, image)
            check(device, image)
            assertEquals(0, device.resets)
            assertEquals("no command may be repeated", (2_000_000 + 511) / 512, device.commands.filter { it.isWrite }.sumOf { it.blocks })
        }
    }

    @Test
    fun `copes with a device that always leaves out a rest when it moves data`() {
        val device = SimulatedDrive(SimulatedMedium(8_000_000))
        device.fault = { if (it.isWrite || it.isRead) Fault.Rest(it.blocks * 512) else null }
        val image = image(1_000_000)
        write(device, image)
        check(device, image)
    }

    @Test
    fun `uses shorter commands when long ones fail`() {
        val device = SimulatedDrive(SimulatedMedium(8_000_000), 1024)
        device.fault = { if (it.blocks > 64) Fault.Silent else null }
        val image = image(3_000_000)
        write(device, image)
        check(device, image)
        assertTrue(device.resets <= 4)
    }

    @Test
    fun `knows hosts that lose a packet after a halt`() {
        val device = SimulatedDrive(SimulatedMedium(8_000_000))
        device.hasOldHost = true
        // MODE SENSE with less data than asked for ends with a halt.
        val image = image(1_000_000)
        write(device, image)
        check(device, image)
    }

    @Test
    fun `explains a write error that does not go away`() {
        val device = SimulatedDrive(SimulatedMedium(8_000_000))
        device.fault = { if (it.isWrite && it.block >= 2000) Fault.Fails(Sense(3, 0x0C00), 512) else null }
        assertEquals(
            "Writing failed. The drive reports the error 03/0C/00. It may be defective. Use another one. The content of the drive is incomplete now. Write the image again or format the drive.",
            failure(device, image(3_000_000)),
        )
        assertTrue(log.toString(), log.any { it.startsWith("Error: 03/0C/00 (") })
        checkRules(device)
        assertTrue("the drive is at rest after an error, too", device.unit.isStopped)
    }

    @Test
    fun `explains that the drive cannot read its data`() {
        val device = SimulatedDrive(SimulatedMedium(8_000_000))
        device.fault = { if (it.isRead && it.block >= 2000) Fault.Fails(Sense(3, 0x1100)) else null }
        assertEquals("The image was written, but the comparison was stopped. The drive reports the error 03/11/00. It may be defective. Use another one.", failure(device, image(3_000_000)))
        checkRules(device)
    }

    @Test
    fun `notices that the user pulls the drive out`() {
        for (isWrite in listOf(true, false)) for (after in listOf(0, 512, 4096)) {
            val device = SimulatedDrive(SimulatedMedium(8_000_000))
            device.fault = { if ((if (isWrite) it.isWrite else it.isRead) && it.block >= 2000) Fault.Unplugged(after) else null }
            val message = failure(device, image(3_000_000))
            val lost = "The drive Test Stick cannot be reached anymore. Connect it again."
            assertEquals(
                if (isWrite) "Writing failed. $lost The content of the drive is incomplete now. Write the image again or format the drive." else "The image was written, but the comparison was stopped. $lost",
                message,
            )
            checkRules(device)
            assertTrue("it has to be quick", device.clock < 5000)
        }
    }

    @Test
    fun `gives up on a drive that is silent for good`() {
        val device = SimulatedDrive(SimulatedMedium(8_000_000))
        device.fault = { if (it.isWrite && it.block >= 2000) Fault.Silent else null }
        val message = failure(device, image(3_000_000))
        assertTrue(message, message.startsWith("Writing failed. The drive Test Stick cannot be reached anymore. Connect it again. The content"))
        checkRules(device)
        assertTrue("${device.clock}", device.clock < 200_000)
    }

    @Test
    fun `finds drives with a wrong size`() {
        // The data for the missing part goes to the start again.
        val wrapping = SimulatedDrive(SimulatedMedium(8_000_000))
        wrapping.fault = { if (it.isWrite && it.block >= 4000) Fault.Damages(17) else null }
        val message = failure(wrapping, image(3_000_000))
        assertTrue(message, message.startsWith("The drive does not hold what was written. The first wrong byte is at 2,"))
        assertEquals(2_048_000 / 122_880 * 122_880 + 122_880 + 17, message.substringAfter("is at ").substringBefore(". The").replace(",", "").toInt())
        checkRules(wrapping)

        val honest = SimulatedDrive(SimulatedMedium(8_000_000))
        honest.unit.realBlocks = 4000
        val other = failure(honest, image(3_000_000))
        assertEquals("The drive does not hold what was written. The first wrong byte is at 1,966,080. The drive is damaged or its real size is smaller than it says.", other)
        checkRules(honest)
    }

    @Test
    fun `notices another card while it writes`() {
        for (sense in listOf(Sense(6, 0x2800), Sense(2, 0x3A00))) {
            val device = SimulatedDrive(SimulatedMedium(8_000_000))
            device.fault = { if (it.isWrite && it.block >= 2000) Fault.Fails(sense) else null }
            val message = failure(device, image(3_000_000))
            assertTrue(message, message.startsWith("Writing failed. There is no card in the card reader. Insert one and try again. The content"))
            checkRules(device)
        }
    }

    @Test
    fun `goes on when a drive takes its medium for a new one after a reset`() {
        val device = SimulatedDrive(SimulatedMedium(8_000_000))
        var count = 0
        device.fault = {
            if (it.isWrite && ++count == 5) {
                device.unit.news += listOf(Sense(6, 0x2900), Sense(6, 0x2800))
                Fault.Silent
            } else null
        }
        val image = image(3_000_000)
        write(device, image)
        check(device, image)
    }

    @Test
    fun `stops when the user cancels`() {
        for (isWrite in listOf(true, false)) {
            val device = SimulatedDrive(SimulatedMedium(8_000_000))
            val operation = Operation()
            val drive = device.open(operation).use { it.drives().single() }
            device.fault = {
                if ((if (isWrite) it.isWrite else it.isRead) && it.block >= 2000) operation.cancel()
                null
            }
            val error = assertThrows(UserException::class.java) { device.open(operation).use { DriveWriter.write(FakeFile("test.img", image(3_000_000)), drive, it, operation) } }
            assertEquals(
                if (isWrite) "Writing was stopped. The content of the drive is incomplete now. Write the image again or format the drive." else "The image was written, but the comparison was stopped.",
                error.message,
            )
            checkRules(device)
            assertTrue("the drive has to be at rest", device.unit.isStopped)
            assertFalse(device.unit.isLocked)
            assertEquals(0, device.medium.unsaved)
            assertTrue("the running piece ends, nothing more", device.commands.count { (if (isWrite) it.isWrite else it.isRead) && it.block >= 2000 } <= 6)
        }
    }

    @Test
    fun `writes nothing when the user cancels before`() {
        val device = SimulatedDrive(SimulatedMedium(8_000_000))
        val drive = device.open(operation).use { it.drives().single() }
        device.fault = {
            operation.cancel()
            null
        }
        assertThrows(CancellationException::class.java) { device.open(operation).use { DriveWriter.write(FakeFile("test.img", image(1000)), drive, it, operation) } }
        assertTrue(device.commands.none { it.isWrite })
    }

    @Test
    fun `explains an image that breaks off`() {
        val device = SimulatedDrive(SimulatedMedium(8_000_000))
        val isClosed = AtomicBoolean()
        val file = FakeFile("test.img") {
            object : RandomSource {
                override val size = 3_000_000L

                override fun read(position: Long, buffer: ByteArray, offset: Int, count: Int): Int = if (position >= 1_000_000) throw IOException("The network is gone.") else count

                override fun close() = isClosed.set(true)
            }
        }
        val drive = device.open(operation).use { it.drives().single() }
        val error = assertThrows(UserException::class.java) { device.open(operation).use { DriveWriter.write(file, drive, it, operation) } }
        assertEquals("Writing failed. The network is gone. The content of the drive is incomplete now. Write the image again or format the drive.", error.message)
        assertTrue(isClosed.get())
        checkRules(device)
    }

    @Test
    fun `says that the image is missing`() {
        val device = SimulatedDrive(SimulatedMedium(8_000_000))
        val drive = device.open(operation).use { it.drives().single() }
        var isThere = true
        val file = FakeFile("test.img") { if (isThere) MemorySource(ByteArray(1000)) else throw IOException("ENOENT") }
        isThere = false
        val error = assertThrows(UserException::class.java) { device.open(operation).use { DriveWriter.write(file, drive, it, operation) } }
        assertEquals("test.img does not exist or cannot be read.", error.message)
        assertTrue(device.commands.none { it.isWrite })
        // Not every app tells the size of its files, so this can fail before the image opens.
        for ((cause, text) in listOf(IOException("ENOENT") to "test.img does not exist or cannot be read.", UserException("No access.") to "No access.")) {
            val silent = object : StorageFile by file {
                override val size: Long get() = throw cause
            }
            assertEquals(text, DriveWriter.findProblem(silent, drive))
        }
    }

    @Test
    fun `works with drives that know only the necessary commands`() {
        val device = SimulatedDrive(SimulatedMedium(8_000_000))
        device.fault = { if (it.code in setOf(0x1A, 0x1B, 0x1E, 0x35)) Fault.Fails(Sense(5, 0x2000)) else null }
        val image = image(1_000_000)
        write(device, image)
        checkRules(device)
        assertTrue(log.none { "Error" in it })
        // A drive without a cache stores everything at once.
        device.medium.save()
        assertArrayEquals(image, device.medium.bytes(0, image.size))
    }

    @Test
    fun `reads both formats of the reason`() {
        for (isNew in listOf(false, true)) {
            val device = SimulatedDrive(SimulatedMedium(4_000_000))
            device.unit.hasNewReasons = isNew
            device.fault = { if (it.isWrite) Fault.Fails(Sense(3, 0x0C02)) else null }
            val message = failure(device, image(1000))
            assertTrue(message, message.startsWith("Writing failed. The drive reports the error 03/0C/02."))
        }
    }

    @Test
    fun `finds no problem with a good drive`() {
        val drive = UsbDrive(0, "Test", "", 1000, 512, volumes = listOf("1234-ABCD"))
        assertNull(DriveWriter.findProblem(FakeFile("a.img", ByteArray(1000)), drive))
        assertNull(DriveWriter.findProblem(FakeFile("a.img", ByteArray(1000)), drive, "primary"))
        assertEquals("a.img is on the drive that would be overwritten. Copy it to another drive first.", DriveWriter.findProblem(FakeFile("a.img", ByteArray(1000)), drive, "1234-abcd"))
    }
}
