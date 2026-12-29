package com.psmultitools.core.packages

import com.psmultitools.core.io.DiskFile
import com.psmultitools.core.io.DiskFolder
import com.psmultitools.core.io.FileTarget
import com.psmultitools.core.io.MemorySource
import com.psmultitools.core.io.Operation
import com.psmultitools.core.io.RandomSource
import com.psmultitools.core.io.UserException
import com.psmultitools.core.io.fileAt
import com.psmultitools.core.io.parseHex
import com.psmultitools.core.io.putI32be
import com.psmultitools.core.io.putI64be
import com.psmultitools.core.io.readAt
import com.psmultitools.core.io.sha1
import com.psmultitools.core.io.walk
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertThrows
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import java.io.File
import java.math.BigInteger
import java.util.concurrent.CancellationException
import javax.crypto.Cipher
import javax.crypto.spec.SecretKeySpec

class NpPackageTest {
    @get:Rule
    val temporary = TemporaryFolder()

    private fun open(name: String, changes: String = "") = NpPackage.open(MemorySource(TestData.change(TestData.read(name), changes)), name)

    private fun content(path: String): ByteArray = File(temporary.root, path).readBytes()

    @Test
    fun `extracts all files with their folders`() {
        for (name in listOf("ps3.pkg", "debug.pkg", "psp.pkg")) {
            val target = DiskFolder(temporary.newFolder(name))
            open(name).use { pack ->
                val operation = Operation()
                pack.extract(target, operation)
                assertEquals(1.0, operation.progress.value.fraction!!, 0.0)
                val expected = pack.entries.filter { !it.isFolder }.associate { it.name to Dump.hash(pack.readFile(it.name)) }
                assertEquals(expected, target.walk().filter { it.second is DiskFile }.associate { (path, file) -> path to Dump.hash((file as DiskFile).file.readBytes()) })
                for (folder in pack.entries.filter { it.isFolder }) assertTrue(folder.name, File(target.file, folder.name).isDirectory)
            }
        }
        // The program is noise, so its content does not come from the class itself.
        assertArrayEquals(TestData.noise(13, 4001), content("ps3.pkg/USRDIR/EBOOT.BIN"))
        assertArrayEquals(TestData.noise(13, 4001), content("debug.pkg/USRDIR/EBOOT.BIN"))
        assertArrayEquals(TestData.noise(17, 33), content("psp.pkg/USRDIR/CONTENT/DOCUMENT.DAT"))
        assertArrayEquals(TestData.read("EBOOT.PBP"), content("psp.pkg/USRDIR/CONTENT/EBOOT.PBP"))
    }

    @Test
    fun `extracts only the chosen files`() {
        val target = DiskFolder(temporary.root)
        open("ps3.pkg").use { pack -> pack.extract(target, Operation()) { it.name.startsWith("TROPDIR") } }
        assertEquals(listOf("TROPDIR", "TROPDIR/NPWR01234_00", "TROPDIR/NPWR01234_00/TROPHY.TRP"), target.walk().map { it.first }.toList())
    }

    @Test
    fun `replaces existing files and leaves no partial ones`() {
        val target = DiskFolder(temporary.root)
        File(target.file, "USRDIR").mkdirs()
        File(target.file, "USRDIR/EBOOT.BIN").writeText("old")
        open("ps3.pkg").use { it.extract(target, Operation()) }
        assertArrayEquals(TestData.noise(13, 4001), content("USRDIR/EBOOT.BIN"))

        // The end of the package is missing, so this file cannot be written.
        val other = DiskFolder(temporary.newFolder("cut"))
        open("ps3.pkg", "cut:C00").use { pack -> assertThrows(java.io.EOFException::class.java) { pack.extract(other, Operation()) } }
        assertNull(other.fileAt("USRDIR/EBOOT.BIN"))
        assertNotNull(other.fileAt("PARAM.SFO"))
        assertTrue(other.walk().none { it.first.endsWith(".part") })
    }

    @Test
    fun `stops when the user cancels`() {
        val operation = Operation()
        val content = packageWith("folder/large.bin", 20L shl 20)
        val source = object : RandomSource by content {
            override fun read(position: Long, buffer: ByteArray, offset: Int, count: Int): Int {
                if (position > 10 shl 20) operation.cancel()
                return content.read(position, buffer, offset, count)
            }
        }
        val target = DiskFolder(temporary.root)
        NpPackage.open(source, "large.pkg").use { pack ->
            assertThrows(CancellationException::class.java) { pack.extract(target, operation) }
            assertEquals(listOf("folder"), target.walk().map { it.first }.toList())
        }
        open("ps3.pkg").use { pack -> assertThrows(CancellationException::class.java) { pack.verify(operation) } }
    }

    @Test
    fun `reads files at any position and from several threads`() {
        val expected = TestData.noise(13, 4001)
        for (name in listOf("ps3.pkg", "debug.pkg")) open(name).use { pack ->
            val file = pack.openFile("usrdir\\eboot.bin")!!
            assertEquals(4001, file.size)
            (0 until 400).toList().parallelStream().forEach { i ->
                val start = i * 10
                val count = minOf(1 + i * 7 % 300, 4001 - start)
                assertArrayEquals("$name $start $count", expected.copyOfRange(start, start + count), file.readAt(start.toLong(), count))
            }
            assertEquals(-1, file.read(4001, ByteArray(1)))
        }
    }

    @Test
    fun `compares the package with its checksum`() {
        assertEquals(true, open("ps3.pkg").use { it.verify(Operation()) })
        assertEquals(false, open("ps3.pkg", "1000=00").use { it.verify(Operation()) })
        // A cut off package ends with something else than a checksum.
        assertNull(open("ps3.pkg", "cut:C00").use { it.verify(Operation()) })
    }

    @Test
    fun `leaves the files of other consoles alone`() {
        open("vita.pkg").use { pack ->
            assertEquals(NpPlatform.Vita, pack.platform)
            assertTrue(pack.entries.isEmpty())
            assertThrows(UserException::class.java) { pack.extract(DiskFolder(temporary.root), Operation()) }
        }
    }

    @Test
    fun `refuses names that leave the folder`() {
        val pack = packageWith("../out.bin", 4)
        NpPackage.open(pack, "x.pkg").use { assertThrows(UserException::class.java) { it.extract(DiskFolder(temporary.newFolder("inside")), Operation()) } }
        assertFalse(File(temporary.root, "out.bin").exists())
    }

    @Test
    fun `closes the source when it cannot open the package`() {
        val source = CountingSource(MemorySource(ByteArray(0x100)))
        assertThrows(UserException::class.java) { NpPackage.open(source, "x.pkg") }
        assertTrue(source.isClosed)
    }

    @Test
    fun `asks a web server only a few times`() {
        val source = CountingSource(MemorySource(TestData.read("ps3.pkg")))
        PackageInfo.open(source, "ps3.pkg").use { it.readIcon() }
        assertEquals(1, source.reads)
    }

    @Test
    fun `decrypts large files quickly`() {
        for (isDebug in listOf(true, false)) {
            val size = 200L shl 20
            val source = packageWith("USRDIR/large.bin", size, isDebug)
            NpPackage.open(source, "large.pkg").use { pack ->
                val target = CountingFolder()
                val start = System.nanoTime()
                pack.extract(target, Operation())
                val seconds = (System.nanoTime() - start) / 1e9
                assertEquals(size, target.bytes)
                println("${if (isDebug) "Debug" else "Finished"} package: ${(200 / seconds).toInt()} MB/s")
                assertTrue("Only ${200 / seconds} MB/s", 200 / seconds > 50)

                // The stored bytes are zeros, so the content is the key stream itself.
                val file = pack.openFile("USRDIR/large.bin")!!
                val place = size - 1000 - 5
                assertArrayEquals(keyStream(isDebug, 64 + place, 1000), file.readAt(place, 1000))
            }
        }
    }

    @Test
    fun `reads packages larger than 4 GB`() {
        for (isDebug in listOf(true, false)) {
            val place = (5L shl 30) + 48
            val target = DiskFolder(temporary.newFolder())
            NpPackage.open(packageWith("USRDIR/far.bin", 100_000, isDebug, place), "large.pkg").use { pack ->
                assertTrue(pack.isComplete)
                pack.extract(target, Operation())
            }
            assertArrayEquals(keyStream(isDebug, place, 100_000), File(target.file, "USRDIR/far.bin").readBytes())
            NpPackage.open(packageWith("USRDIR/large.bin", 9L shl 30, isDebug), "large.pkg").use { pack ->
                assertEquals(9L shl 30, pack.entries.single().size)
                assertArrayEquals(keyStream(isDebug, 64 + (8L shl 30) - 500, 1000), pack.openFile("USRDIR/large.bin")!!.readAt((8L shl 30) - 500, 1000))
            }
        }
    }

    @Test
    fun `writes large files to a drive`() {
        val size = 40L shl 20
        val target = DiskFolder(temporary.root)
        NpPackage.open(packageWith("large.bin", size), "large.pkg").use { it.extract(target, Operation()) }
        FileTarget(File(target.file, "large.bin")).use {
            assertEquals(size, it.size)
            assertArrayEquals(keyStream(false, 64 + size - 100, 100), it.readAt(size - 100, 100))
        }
    }

    /** The bytes that decrypt the data area from a position on, calculated in the simplest way. */
    private fun keyStream(isDebug: Boolean, position: Long, count: Int): ByteArray {
        if (!isDebug) {
            val cipher = Cipher.getInstance("AES/ECB/NoPadding").apply { init(Cipher.ENCRYPT_MODE, SecretKeySpec(KEY, "AES")) }
            return ByteArray(count) { i ->
                val counter = BigInteger(1, NUMBER).add(BigInteger.valueOf((position + i) / 16)).toByteArray()
                cipher.doFinal(counter.copyOfRange(counter.size - 16, counter.size))[((position + i) % 16).toInt()]
            }
        }
        return ByteArray(count) { i ->
            val place = position + i
            val input = ByteArray(64)
            for (half in 0..1) for (copy in 0..1) NUMBER.copyInto(input, half * 16 + copy * 8, half * 8, half * 8 + 8)
            input.putI64be(56, place / 16)
            sha1(input)[(place % 16).toInt()]
        }
    }

    /**
     * A package with one file whose stored bytes are zeros. Nothing large has to be in memory.
     * @param place Position of the file in the data area.
     */
    private fun packageWith(name: String, size: Long, isDebug: Boolean = false, place: Long = 64): RandomSource {
        val start = ByteArray(0x100 + 64)
        start.putI32be(0, 0x7F504B47)
        start.putI32be(4, if (isDebug) 1 else 0x80000001.toInt())
        start.putI32be(0x14, 1)
        start.putI64be(0x18, 0x100 + place + size)
        start.putI64be(0x20, 0x100)
        start.putI64be(0x28, place + size)
        NUMBER.copyInto(start, if (isDebug) 0x60 else 0x70)
        val table = ByteArray(64)
        val text = name.toByteArray()
        table.putI32be(0, 32)
        table.putI32be(4, text.size)
        table.putI64be(8, place)
        table.putI64be(16, size)
        table.putI32be(24, 0x80000003.toInt())
        text.copyInto(table, 32)
        val stream = keyStream(isDebug, 0, 64)
        for (i in table.indices) start[0x100 + i] = (table[i].toInt() xor stream[i].toInt()).toByte()
        return object : RandomSource {
            override val size: Long = 0x100 + place + size

            override fun read(position: Long, buffer: ByteArray, offset: Int, count: Int): Int {
                if (position >= this.size) return -1
                val part = minOf(count.toLong(), this.size - position).toInt()
                buffer.fill(0, offset, offset + part)
                if (position < start.size) start.copyInto(buffer, offset, position.toInt(), minOf(start.size.toLong(), position + part).toInt())
                return part
            }
        }
    }

    private companion object {
        val KEY = parseHex("2E7B71D7C9C9A14EA3221F188828B8F8")!!
        val NUMBER = parseHex("FEDCBA9876543210FFFFFFFFFFFFFFF0")!!
    }
}
