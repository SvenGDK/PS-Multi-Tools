package com.psmultitools.core.media

import com.psmultitools.core.OutcomeState
import com.psmultitools.core.formats.PupExtractor
import com.psmultitools.core.formats.PupFile
import com.psmultitools.core.io.Operation
import com.psmultitools.core.io.RandomSource
import com.psmultitools.core.io.StorageFile
import com.psmultitools.core.io.UserException
import com.psmultitools.core.io.putI32le
import com.psmultitools.core.io.putI64be
import com.psmultitools.core.io.putI64le
import com.psmultitools.core.ps3.Ps3PupExtractor
import com.psmultitools.core.ps3.Ps3PupFile
import com.psmultitools.core.ps3.SelfFile
import com.psmultitools.core.ps3.SelfReport
import com.psmultitools.core.ps3.TarFixer
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertThrows
import org.junit.Assert.assertTrue
import org.junit.Test
import java.util.concurrent.CancellationException

/** The text files next to the firmware files hold the result, the log and the hashes of all files that the desktop version creates. */
class FirmwareTest {
    private fun file(name: String) = MemoryFile(name, resource(name))

    private fun expected(name: String) = textOf("$name.txt")

    @Test
    fun `splits decrypted updates of both consoles like the desktop version`() {
        assertEquals(expected("ps4.pup"), FirmwareRuns.pup(file("ps4.pup"), true))
        assertEquals(expected("ps5.pup"), FirmwareRuns.pup(file("ps5.pup"), false))
        assertEquals("Decrypted PS4 update with 14 parts", PupExtractor.describe(file("ps4.pup")))
        assertEquals("Decrypted PS5 update with 8 parts", PupExtractor.describe(file("ps5.pup")))
    }

    @Test
    fun `splits a downloaded update into its files`() {
        assertEquals(expected("update.pup"), FirmwareRuns.pup(file("update.pup"), false))
        assertEquals("Downloaded PS4 update with 2 encrypted files", PupExtractor.describe(file("update.pup")))
        val folder = MemoryFolder()
        val result = PupExtractor.extract(file("update.pup"), folder, false, Operation())
        assertEquals("2 parts were written.", result.message)
        assertEquals(OutcomeState.Good, result.state)
        assertEquals(setOf("PS4UPDATE1.PUP", "PS4UPDATE2.PUP"), folder.entries.keys)
    }

    @Test
    fun `names the folder after the update`() {
        val names = listOf("PS4UPDATE1.PUP.dec", "ps5.dec", "PS4UPDATE.PUP", "update.bin", "update")
        assertEquals(listOf("PS4UPDATE1", "ps5", "PS4UPDATE", "update", "update"), names.map { PupExtractor.folderName(it) })
    }

    @Test
    fun `goes on after a part that is damaged`() {
        val data = resource("ps5.pup")
        val first = PupFile.open(MemoryFile("a", data)).use { it.parts.first() }
        assertTrue(first.isCompressed)
        // Behind the first two bytes, which decide whether the file is encrypted.
        data.fill(-1, first.offset.toInt() + 2, first.offset.toInt() + 60)
        val folder = MemoryFolder()
        val log = ArrayList<String>()
        val result = PupExtractor.extract(MemoryFile("a", data), folder, false, Operation(log::add))
        assertEquals("4 parts were written. 1 part could not be read: ${first.name}.", result.message)
        assertEquals(OutcomeState.Warning, result.state)
        assertTrue("${first.name} could not be unpacked: The compressed block is damaged." in log)
        assertEquals(4, (folder.entries.getValue("parts") as MemoryFolder).entries.size)
    }

    @Test
    fun `tells encrypted and other files apart`() {
        val encrypted = "a.PUP is encrypted or damaged. Only decrypted files can be split. They are created on a console and usually end with .PUP.dec."
        val data = resource("ps4.pup")
        // The place of a part is outside of the file.
        assertEquals(encrypted, errorOf { PupExtractor.describe(MemoryFile("a.PUP", data.clone().also { it.putI64le(0x28, 1L shl 50) })) })
        // The first compressed part does not start like zlib data.
        val first = PupFile.open(MemoryFile("a", data)).use { pup -> pup.parts.first { it.isCompressed && !it.isBlocked } }
        assertEquals(encrypted, errorOf { PupExtractor.describe(MemoryFile("a.PUP", data.clone().also { it[first.offset.toInt()] = 0 })) })
        assertEquals("a.PUP is not a PS4 or PS5 PUP file.", errorOf { PupExtractor.describe(MemoryFile("a.PUP", ByteArray(100))) })
        assertEquals("a.PUP is not a PUP file.", errorOf { PupExtractor.describe(MemoryFile("a.PUP", ByteArray(10))) })
        assertEquals("a.PUP is incomplete or damaged.", errorOf { PupExtractor.describe(MemoryFile("a.PUP", resource("update.pup").copyOf(2000))) })
        assertEquals("a.PUP is empty.", errorOf { PupExtractor.describe(MemoryFile("a.PUP", ByteArray(100).also { "SLB2".toByteArray().copyInto(it) })) })
    }

    @Test
    fun `answers damaged updates with an error`() {
        for (name in listOf("ps4.pup", "ps5.pup", "update.pup")) {
            checkDamaged(resource(name), 500) { data -> PupExtractor.extract(MemoryFile("a", data), MemoryFolder(), true, Operation()) }
        }
    }

    @Test
    fun `asks for more space instead of failing with sizes that are too large`() {
        val data = resource("ps4.pup")
        // The sizes of all parts together do not fit into 64 bits.
        for (i in 0 until 14) data.putI64le(0x38 + i * 0x20, Long.MAX_VALUE)
        val folder = MemoryFolder().also { it.free = 1000 }
        assertTrue(errorOf { PupExtractor.extract(MemoryFile("a", data), folder, true, Operation()) }.startsWith("Not enough space in folder."))
        assertTrue(folder.entries.isEmpty())
        // Without this check no part is written, and no table is loaded that does not exist.
        folder.free = null
        assertEquals(OutcomeState.Warning, PupExtractor.extract(MemoryFile("a", data), folder, true, Operation()).state)
    }

    @Test
    fun `extracts PS3 firmware with its archives like the desktop version`() {
        assertEquals(expected("ps3.pup"), FirmwareRuns.ps3(file("ps3.pup"), true))
        assertEquals("Firmware 4.92, 24.3 KB, 7 files", Ps3PupExtractor.describe(file("ps3.pup")))
        val folder = MemoryFolder()
        assertEquals("Firmware 4.92 was unpacked: 7 files.", Ps3PupExtractor.extract(file("ps3.pup"), folder, false, Operation()).message)
        assertEquals(7, folder.entries.size)
    }

    @Test
    fun `answers damaged PS3 firmware with an error`() {
        assertEquals("a is not a PS3 firmware file.", errorOf { Ps3PupExtractor.describe(MemoryFile("a", ByteArray(100))) })
        val data = resource("ps3.pup")
        assertEquals("The firmware file is damaged or incomplete.", errorOf { Ps3PupFile.open(MemoryFile("a", data.clone().also { it.putI64be(24, -1) })) })
        assertEquals("The firmware file is damaged or incomplete.", errorOf { Ps3PupFile.open(MemoryFile("a", data.copyOf(data.size - 1))) })
        checkDamaged(data, 500) { Ps3PupExtractor.extract(MemoryFile("a", it), MemoryFolder(), true, Operation()) }
    }

    @Test
    fun `does not write archive entries outside of the folder`() {
        val data = resource("ps3.pup")
        val archive = Ps3PupFile.open(MemoryFile("a", data)).use { pup -> pup.entries.first { it.name == "vsh.tar" } }
        // The word "ustar" or the right checksum makes a valid header, so the checksum follows the new name.
        val start = archive.offset.toInt()
        data.fill(0, start, start + 100)
        "../../evil.txt".toByteArray().copyInto(data, start)
        val header = data.copyOfRange(start, start + 512)
        val sum = 8 * 32 + header.indices.filter { it !in 0x94 until 0x9C }.sumOf { header[it].toInt() and 0xFF }
        (sum.toString(8).padStart(6, '0') + "\u0000 ").toByteArray().copyInto(data, start + 0x94)
        val folder = MemoryFolder()
        assertEquals("The entry \"../../evil.txt\" points outside of the target folder.", errorOf { Ps3PupExtractor.extract(MemoryFile("a", data), folder, true, Operation()) })
        assertFalse("evil.txt" in folder.entries)
    }

    @Test
    fun `writes the same reports about signed programs as the desktop version`() {
        for (name in listOf("wide.self", "narrow.self")) assertEquals(expected(name), FirmwareRuns.self(file(name)))
        val self = SelfFile.read(file("wide.self"))
        assertEquals("2.57", self.firmwareText)
        assertEquals(25_700L, self.firmware)
        assertEquals("EP0001-NPEB00001_00-0123456789ABCDEF", self.contentId)
        assertEquals(25_700L, java.nio.ByteBuffer.wrap(resource("wide.self")).getLong(self.firmwarePosition!!.toInt()))
        assertNull(SelfFile.read(file("narrow.self")).firmware)
        assertEquals("", SelfFile.read(file("narrow.self")).firmwareText)
    }

    @Test
    fun `reads several programs and lists those that fail`() {
        val result = SelfReport.of(listOf(file("wide.self"), MemoryFile("b.self", ByteArray(500)), file("narrow.self")))
        assertEquals(listOf("b.self: This is not a signed PS3 program. It has no SCE header."), result.errors)
        assertTrue(result.text.startsWith("wide.self\n\nSELF header\n"))
        assertTrue(result.text.contains("${SelfReport.SEPARATOR}narrow.self\n\nSELF header\n"))
    }

    @Test
    fun `answers damaged programs with an error`() {
        val data = resource("wide.self")
        fun changed(offset: Int, value: Int) = errorOf { SelfFile.read(MemoryFile("a", data.clone().also { it[offset] = value.toByte() })) }
        assertEquals("This is a revoke list, not a program.", changed(11, 2))
        assertEquals("This is a system package, not a program.", changed(11, 3))
        assertEquals("The file type 9 is unknown. Only SELF and SPRX files can be read.", changed(11, 9))
        assertEquals("This program is not for the PS3.", changed(7, 3))
        assertEquals("The program is damaged: it has no ELF header.", changed(0x90, 0))
        assertEquals("The program is damaged or incomplete: its header points outside of the file.", changed(0x28, 0x7F))
        assertEquals("The program is damaged or incomplete: its header points outside of the file.", errorOf { SelfFile.read(MemoryFile("a", data.copyOf(50))) })
        for (name in listOf("wide.self", "narrow.self")) checkDamaged(resource(name), 1500) { SelfReport.create(SelfFile.read(MemoryFile("a", it))) }
    }

    @Test
    fun `gives archives the owner of the firmware like the desktop version`() {
        assertEquals(expected("archive.tar"), FirmwareRuns.tar(file("archive.tar")))
        val folder = MemoryFolder()
        folder.put("archive.tar.bak", ByteArray(3))
        val log = ArrayList<String>()
        val archive = file("archive.tar")
        val result = TarFixer.fix(listOf(archive), folder, Operation(log::add))
        assertEquals("The headers of 7 entries were fixed.", result.message)
        // An older copy stays.
        assertEquals(3, folder.file("archive.tar.bak").data.size)
        assertArrayEquals(resource("archive.tar"), folder.file("archive.tar (2).bak").data)
        assertEquals("Copy: archive.tar (2).bak", log[0])
        // A second run finds nothing to change.
        val before = archive.data.clone()
        TarFixer.fix(listOf(archive), null, Operation())
        assertArrayEquals(before, archive.data)
        assertEquals(2, folder.entries.size)
    }

    @Test
    fun `changes nothing in an archive that is damaged`() {
        val data = resource("archive.tar")
        assertEquals("a.tar is not a TAR archive.", errorOf { TarFixer.fix(MemoryFile("a.tar", ByteArray(2000) { 1 }), Operation()) })
        val damaged = data.clone().also { it.fill('x'.code.toByte(), data.size - 1536, data.size) }
        val file = MemoryFile("a.tar", damaged.clone())
        val error = errorOf { TarFixer.fix(file, Operation()) }
        assertTrue(error, Regex("The archive is damaged: there is no valid entry at position \\d+\\. Nothing was changed\\.").matches(error))
        assertArrayEquals(damaged, file.data)
        checkDamaged(data, 600) {
            val copy = MemoryFile("a.tar", it.clone())
            try {
                TarFixer.fix(copy, Operation())
            } catch (error: UserException) {
                assertArrayEquals(it, copy.data)
                throw error
            }
        }
    }

    /** A file whose content is only made up when it is read, so tests can use sizes that do not fit into memory. */
    private class LargeFile(private val head: ByteArray, override val size: Long) : StorageFile by MemoryFile("large", ByteArray(0)) {
        var largestRead = 0

        override fun open(): RandomSource = object : RandomSource {
            override val size: Long get() = this@LargeFile.size

            override fun read(position: Long, buffer: ByteArray, offset: Int, count: Int): Int {
                if (position >= size) return -1
                largestRead = maxOf(largestRead, count)
                val used = minOf(count.toLong(), size - position).toInt()
                buffer.fill(0, offset, offset + used)
                if (position < head.size) head.copyInto(buffer, offset, position.toInt(), minOf(head.size.toLong(), position + used).toInt())
                return used
            }
        }
    }

    @Test
    fun `reads large updates in small parts and stops when it is cancelled`() {
        val head = ByteArray(0x40)
        head.putI32le(0, 0x1D3D154F)
        head[0x18] = 1
        head.putI32le(0x20, 6 shl 20)
        head.putI64le(0x28, 0x40)
        val size = 3L shl 30
        head.putI64le(0x30, size)
        head.putI64le(0x38, size)
        val file = LargeFile(head, size + 0x40)
        val operation = Operation()
        var written = 0L
        val folder = object : com.psmultitools.core.io.StorageFolder by MemoryFolder() {
            override fun create(name: String) = object : com.psmultitools.core.io.PendingFile {
                override val target = object : com.psmultitools.core.io.RandomTarget {
                    override val size: Long get() = written

                    override fun read(position: Long, buffer: ByteArray, offset: Int, count: Int): Int = -1

                    override fun write(position: Long, buffer: ByteArray, offset: Int, count: Int) {
                        written += count
                        if (written > 20 shl 20) operation.cancel()
                    }

                    override fun truncate(size: Long) = Unit
                }

                override fun commit(): StorageFile = throw AssertionError("The file is not complete")

                override fun close() = Unit
            }
        }
        assertThrows(CancellationException::class.java) { PupExtractor.extract(file, folder, false, operation) }
        assertTrue("$written", written in (20L shl 20)..(24L shl 20))
        assertTrue(file.largestRead <= 1 shl 20)
    }

    @Test
    fun `leaves no partial files when it is cancelled`() {
        val operation = Operation().also { it.cancel() }
        val folder = MemoryFolder()
        assertThrows(CancellationException::class.java) { PupExtractor.extract(file("ps4.pup"), folder, true, operation) }
        assertThrows(CancellationException::class.java) { Ps3PupExtractor.extract(file("ps3.pup"), folder, true, operation) }
        val archive = file("archive.tar")
        assertThrows(CancellationException::class.java) { TarFixer.fix(listOf(archive), folder, operation) }
        assertArrayEquals(resource("archive.tar"), archive.data)
        assertTrue(folder.entries.isEmpty())
    }
}
