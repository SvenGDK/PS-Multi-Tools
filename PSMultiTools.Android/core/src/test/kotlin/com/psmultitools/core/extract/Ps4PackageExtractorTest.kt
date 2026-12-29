package com.psmultitools.core.extract

import com.psmultitools.core.io.DiskFolder
import com.psmultitools.core.io.Operation
import com.psmultitools.core.io.PendingFile
import com.psmultitools.core.io.StorageFolder
import com.psmultitools.core.io.UserException
import com.psmultitools.core.io.i64be
import com.psmultitools.core.io.putI64be
import com.psmultitools.core.io.u32be
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertThrows
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import java.io.File
import java.util.concurrent.CancellationException

class Ps4PackageExtractorTest {
    @get:Rule
    val temporary = TemporaryFolder()

    private val log = ArrayList<String>()
    private val operation = Operation { log.add(it) }
    private val target: File get() = File(temporary.root, "target")

    private fun messageOf(data: ByteArray, passcode: String? = null): String =
        assertThrows(UserException::class.java) { Ps4PackageExtractor.open(MemoryFile("test.pkg", data), passcode).close() }.message!!

    @Test
    fun `extracts all files of a fake package`() {
        val file = MemoryFile("app.pkg", TestPackages.ps4App)
        val expected = TestPackages.list("ps4-app")
        val package_ = Ps4PackageExtractor.open(file)
        package_.use {
            assertEquals(TestPackages.PS4_APP_ID, it.contentId)
            assertTrue(it.isFake)
            assertEquals(expected.map { line -> line.substringAfter(' ') }, it.files.sortedBy { file -> file.path }.map { file -> "${file.size} ${file.path}" })
            assertEquals(it.files.sumOf { file -> file.size }, it.totalSize)
            assertEquals(expected.size, it.extract(DiskFolder(target), Ps4ExtractLayout.Application, operation))
        }
        assertEquals(expected.joinToString("\n"), TestPackages.listOf(target).joinToString("\n"))
        assertFalse(file.isOpen)
        // The page shows the title after the work, too.
        assertEquals("Test package", package_.title)
        assertEquals(emptyList<String>(), log)
    }

    @Test
    fun `extracts a package with its passcode`() {
        val expected = TestPackages.list("ps4-addon")
        Ps4PackageExtractor.open(MemoryFile("addon.pkg", TestPackages.ps4Addon), " ${TestPackages.PASSCODE}\n").use {
            assertEquals("Add-on with \u00C4", it.title)
            assertEquals(expected.size - 1, it.extract(DiskFolder(target), Ps4ExtractLayout.Application, operation))
        }
        assertEquals(expected.joinToString("\n"), TestPackages.listOf(target).joinToString("\n"))
        assertEquals("empty 0 level/empty/", expected.last())
    }

    @Test
    fun `extracts a fake package without its passcode`() {
        Ps4PackageExtractor.open(MemoryFile("addon.pkg", TestPackages.ps4Addon)).use { it.extract(DiskFolder(target), Ps4ExtractLayout.ImageAndSystem, operation) }
        val expected = TestPackages.list("ps4-addon").filter { "license.info" !in it }.map {
            val (hash, size, path) = it.split(' ', limit = 3)
            "$hash $size " + if (path.startsWith("sce_sys/")) "Sc0/" + path.removePrefix("sce_sys/") else "Image0/$path"
        }
        // The image has an empty folder for the metadata.
        assertEquals((expected + "empty 0 Image0/sce_sys/").joinToString("\n"), TestPackages.listOf(target).joinToString("\n"))
        assertEquals(listOf("license.info is left out: it is encrypted and only the passcode opens it."), log)
    }

    @Test
    fun `extracts only the chosen files`() {
        val chosen = listOf("data/random.bin", "data/empty.bin", "sce_sys/icon0.png", "not/there")
        Ps4PackageExtractor.open(MemoryFile("app.pkg", TestPackages.ps4App)).use {
            assertEquals(3, it.extract(DiskFolder(target), Ps4ExtractLayout.Application, operation, chosen))
        }
        assertEquals(TestPackages.list("ps4-app").filter { it.split(' ', limit = 3)[2] in chosen }, TestPackages.listOf(target))
    }

    @Test
    fun `tells what is wrong with a passcode`() {
        assertEquals("The passcode needs 32 characters, but this one has 5.", messageOf(TestPackages.ps4App, "12345"))
        assertEquals("The passcode does not belong to this package.", messageOf(TestPackages.ps4App, TestPackages.PASSCODE))
        assertEquals("The passcode does not belong to this package.", messageOf(TestPackages.ps4Addon, TestPackages.ZEROS))
    }

    @Test
    fun `refuses store packages without passcode`() {
        val data = TestPackages.ps4Addon.copyOf()
        // The key of the image is made for the console instead of the publishing tools.
        val entry = (0 until data.u32be(0x10).toInt()).map { data.u32be(0x18).toInt() + it * 32 }.first { data.u32be(it) == 0x20L }
        data[data.u32be(entry + 16).toInt() + 100]++
        assertEquals("This is not a fake package. It can only be extracted with its passcode.", messageOf(data))
        Ps4PackageExtractor.open(MemoryFile("addon.pkg", data), TestPackages.PASSCODE).close()
    }

    @Test
    fun `refuses other and damaged files`() {
        val good = TestPackages.ps4App
        assertEquals("test.pkg is not a PS4 package.", messageOf(ByteArray(100)))
        assertEquals("test.pkg is not a PS4 package.", messageOf(ByteArray(10_000)))
        assertEquals("test.pkg is not a PS4 package.", messageOf(TestPackages.ps5App))
        assertEquals("test.pkg is a PS5 package.", messageOf(good.copyOf().also { it[0x77] = 0x20 }))
        assertEquals("The package is incomplete: 1.34 MB of 1.38 MB. Merge the parts of a split package first.", messageOf(good.copyOf(1_400_000)))
        assertEquals("test.pkg is damaged or incomplete.", messageOf(good.copyOf().also { it[0x18] = 0x7F }))
        assertEquals("test.pkg is damaged or incomplete.", messageOf(good.copyOf().also { it[0x11] = 1 }))

        val image = good.i64be(0x410).toInt()
        assertEquals("test.pkg is damaged or has an unknown format.", messageOf(good.copyOf().also { it[image] = 9 }))
        assertEquals("test.pkg is damaged or has an unknown format.", messageOf(good.copyOf().also { it.putI64be(0x410, 1L shl 40) }))
        assertEquals("test.pkg is damaged or has an unknown format.", messageOf(good.copyOf().also { it.putI64be(0x410, -5) }))
        // With another seed the keys are wrong, and everything behind the first block becomes random.
        assertEquals("test.pkg is damaged or has an unknown format.", messageOf(good.copyOf().also { it[image + 0x370]++ }))
    }

    @Test
    fun `never fails in an unclear way when a package is damaged`() {
        val good = TestPackages.ps4App
        val image = good.i64be(0x410).toInt()
        var number = 0
        for (place in (0 until 0x1000 step 4) + (image until image + 0x600 step 4)) {
            val data = good.copyOf()
            data[place] = (data[place] + 1 + number++ % 255).toByte()
            try {
                Ps4PackageExtractor.open(MemoryFile("test.pkg", data)).close()
            } catch (_: UserException) {
                // Every message for the user is fine here.
            }
        }

        val random = java.util.Random(8)
        val size = good.i64be(0x418).toInt()
        repeat(200) {
            val data = good.copyOf()
            repeat(3) { data[image + 0x10000 + random.nextInt(size - 0x10000)]++ }
            try {
                Ps4PackageExtractor.open(MemoryFile("test.pkg", data)).use { it.extract(NoFolder, Ps4ExtractLayout.Application, Operation()) }
            } catch (_: UserException) {
                // The extraction stops at the damaged block.
            }
        }
    }

    @Test
    fun `stops at a damaged file and keeps the ones in front of it`() {
        val data = TestPackages.ps4App.copyOf()
        // The sector is in the middle of the packed data.
        val image = data.i64be(0x410).toInt()
        data.fill(0, image + 0xD8000, image + 0xD9000)
        Ps4PackageExtractor.open(MemoryFile("app.pkg", data)).use {
            val error = assertThrows(UserException::class.java) { it.extract(DiskFolder(target), Ps4ExtractLayout.Application, operation) }
            assertEquals("The package is damaged: a block of the image cannot be unpacked.", error.message)
        }
        val written = TestPackages.listOf(target).filter { !it.startsWith("empty") }
        val expected = TestPackages.list("ps4-app")
        assertTrue(written.isNotEmpty() && written.size < expected.size)
        assertTrue(expected.containsAll(written))
    }

    @Test
    fun `passes on the errors of the drive`() {
        val file = MemoryFile("app.pkg", TestPackages.ps4App)
        Ps4PackageExtractor.open(file).use {
            file.failFrom = 900_000
            assertEquals("The cable is out.", assertThrows(java.io.IOException::class.java) { it.extract(DiskFolder(target), Ps4ExtractLayout.Application, operation) }.message)
            file.failFrom = Long.MAX_VALUE
            it.extract(DiskFolder(target), Ps4ExtractLayout.Application, operation)
        }
        assertEquals(TestPackages.list("ps4-app"), TestPackages.listOf(target))
    }

    @Test
    fun `stops when it is cancelled`() {
        Ps4PackageExtractor.open(MemoryFile("app.pkg", TestPackages.ps4App)).use {
            val folder = object : StorageFolder by DiskFolder(target) {
                override fun create(name: String): PendingFile = DiskFolder(target).create(name).also { if (name == "eboot.bin") operation.cancel() }
            }
            assertThrows(CancellationException::class.java) { it.extract(folder, Ps4ExtractLayout.Application, operation) }
            assertEquals(emptyList<String>(), TestPackages.listOf(target).filter { "eboot" in it || ".part" in it })
            it.extract(DiskFolder(target), Ps4ExtractLayout.Application, Operation())
        }
        assertEquals(TestPackages.list("ps4-app"), TestPackages.listOf(target))
        assertThrows(CancellationException::class.java) { Ps4PackageExtractor.open(MemoryFile("app.pkg", TestPackages.ps4App), null, operation) }
    }

    @Test
    fun `needs enough space`() {
        val folder = object : StorageFolder by DiskFolder(temporary.root) {
            override val free: Long get() = 1000
        }
        Ps4PackageExtractor.open(MemoryFile("app.pkg", TestPackages.ps4App)).use {
            val message = assertThrows(UserException::class.java) { it.extract(folder, Ps4ExtractLayout.Application, operation) }.message!!
            assertTrue(message, message.startsWith("Not enough space in "))
            assertEquals(2, it.extract(folder, Ps4ExtractLayout.Application, operation, listOf("data/deep/er/one.bin", "many/file00.dat")))
        }
    }
}
