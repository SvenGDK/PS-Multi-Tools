package com.psmultitools.core.extract

import com.psmultitools.core.io.DiskFolder
import com.psmultitools.core.io.Operation
import com.psmultitools.core.io.PendingFile
import com.psmultitools.core.io.StorageFolder
import com.psmultitools.core.io.UserException
import com.psmultitools.core.io.i64le
import com.psmultitools.core.io.putI64le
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

class Ps5PackageExtractorTest {
    @get:Rule
    val temporary = TemporaryFolder()

    private val log = ArrayList<String>()
    private val operation = Operation { log.add(it) }
    private val target: File get() = File(temporary.root, "target")

    private fun open(data: ByteArray, passcode: String = TestPackages.ZEROS, name: String = "test.pkg", withInstallationData: Boolean = false, withGameFiles: Boolean? = null) =
        Ps5PackageExtractor.open(MemoryFile(name, data), Ps5ExtractOptions(passcode, withGameFiles, withInstallationData), operation, DiskFolder(temporary.root))

    private fun messageOf(data: ByteArray, passcode: String = TestPackages.ZEROS, name: String = "test.pkg"): String =
        assertThrows(UserException::class.java) { open(data, passcode, name).close() }.message!!

    private fun pathsOf(list: List<String>) = list.map { it.split(' ', limit = 3)[2] }

    /** Extracts everything and compares it with what the C# program extracted. Returns the lines of the log. */
    private fun check(data: ByteArray, passcode: String, name: String): List<String> {
        val file = MemoryFile("$name.pkg", data)
        val expected = TestPackages.list(name)
        val count = expected.count { !it.startsWith("empty") }
        log.clear()
        Ps5PackageExtractor.open(file, Ps5ExtractOptions(passcode, withInstallationData = true), operation).use {
            assertTrue(it.hasGameFiles)
            assertEquals(expected.take(count).map { line -> line.substringAfter(' ') }, it.files.sortedBy { file -> file.path }.map { file -> "${file.size} ${file.path}" })
            assertEquals(it.files.sumOf { file -> file.size }, it.totalSize)
            val result = it.extract(DiskFolder(target), operation)
            assertEquals(count, result.files)
            assertEquals(emptyList<String>(), result.encrypted)
        }
        assertEquals(expected.joinToString("\n"), TestPackages.listOf(target).joinToString("\n"))
        assertFalse(file.isOpen)
        target.deleteRecursively()
        return log.toList()
    }

    @Test
    fun `extracts a fake-signed package`() {
        val lines = check(TestPackages.ps5App, TestPackages.ZEROS, "ps5-app")
        val expected = listOf(
            "Test \u6E2C\u8A66, UP9000-PPSA00000_00-PROSPERO00000000", "Opening the image. It is not encrypted (fake-signed package).", "Reading the files with naps_pkg_layout.dat.",
        )
        assertEquals(expected, lines.dropLast(1))
        assertTrue(lines.last(), Regex("\\d+ files, 1\\.\\d+ MB").matches(lines.last()))
    }

    @Test
    fun `extracts an encrypted package`() {
        val lines = check(TestPackages.ps5Key, TestPackages.PASSCODE, "ps5-key")
        assertEquals("Encrypted, EP1000-PPSA00001_00-ENCRYPTED0000001", lines[0])
        assertEquals("Opening the image. It is encrypted.", lines[1])
        assertEquals("8 files, 620 KB", lines.last())
    }

    @Test
    fun `extracts packages of older programs`() {
        assertEquals(listOf("Opening the image. It is not encrypted.", "Opening the inner image (not packed)."), check(TestPackages.ps5Plain, TestPackages.PASSCODE, "ps5-plain").subList(1, 3))
        assertEquals(listOf("Opening the image. It is not encrypted.", "Opening the inner image (in a PFSC container)."), check(TestPackages.ps5Zlib, TestPackages.PASSCODE, "ps5-zlib").subList(1, 3))
        assertEquals(listOf("Opening the image. It is encrypted.", "Opening the inner image (in a PFSC container)."), check(TestPackages.ps5Kraken, TestPackages.PASSCODE, "ps5-kraken").subList(1, 3))
        assertEquals(listOf("Opening the image. It is encrypted.", "6 files, 608 KB"), check(TestPackages.ps5Direct, TestPackages.PASSCODE, "ps5-direct").drop(1))
        assertEquals(listOf("Opening the image. It is encrypted.", "Opening the inner image (not packed)."), check(TestPackages.ps5Inner, TestPackages.PASSCODE, "ps5-plain").subList(1, 3))
    }

    @Test
    fun `extracts what can be read with an old block table`() {
        val expected = TestPackages.list("ps5-old")
        val files = expected.filter { !it.startsWith("error") }
        open(TestPackages.ps5Old, TestPackages.PASSCODE).use {
            val message = assertThrows(UserException::class.java) { it.extract(DiskFolder(target), operation) }.message
            assertEquals(expected.last().removePrefix("error "), message)
            assertEquals(files.joinToString("\n"), TestPackages.listOf(target).joinToString("\n"))
            val missing = it.files.map { file -> file.path } - pathsOf(files).toSet()
            assertEquals(listOf("level/one/map.bin", "level/two/b.txt"), missing)

            // The others can be extracted without an error.
            target.deleteRecursively()
            val result = it.extract(DiskFolder(target), operation, it.files.map { file -> file.path } - missing.toSet())
            assertEquals(files.count { line -> !line.startsWith("empty") }, result.files)
            assertEquals(files.dropLast(1), TestPackages.listOf(target))
        }
    }

    @Test
    fun `extracts only the chosen files`() {
        open(TestPackages.ps5Key, TestPackages.PASSCODE, withInstallationData = true).use {
            val chosen = listOf("level/one/map.bin", "empty.txt", "sce_sys/nptitle.dat", "sce_suppl/common/etc/pfsimage.xml", "not/there")
            val result = it.extract(DiskFolder(target), operation, chosen)
            assertEquals(4, result.files)
            assertEquals(TestPackages.list("ps5-key").filter { line -> line.split(' ', limit = 3)[2] in chosen }, TestPackages.listOf(target))
            assertEquals(0, it.extract(DiskFolder(target), operation, emptyList()).files)
        }
    }

    @Test
    fun `saves metadata that the passcode does not open`() {
        // The image of a fake-signed package can be read with any passcode, but not its license.
        val expected = TestPackages.list("ps5-app")
        open(TestPackages.ps5App, TestPackages.PASSCODE, "app.pkg").use {
            val result = it.extract(DiskFolder(target), operation)
            assertTrue("license.dat" in result.encrypted)
            assertEquals(expected.count { line -> !line.startsWith("empty") && "sce_suppl" !in line }, result.files)
            val written = TestPackages.listOf(target)
            val (raw, others) = written.partition { line -> "encrypted/" in line }
            assertEquals(result.encrypted.size, raw.size)
            assertTrue("encrypted/app.pkg_400" in pathsOf(raw))
            assertTrue(expected.containsAll(others))
            assertEquals(it.files.map { file -> file.path }.sorted(), pathsOf(written.filter { line -> !line.startsWith("empty") }).sorted())
            assertTrue("license.dat is encrypted for the console. It is saved as it is: encrypted/app.pkg_400" in log)
        }
    }

    @Test
    fun `extracts only the metadata of store packages`() {
        val data = TestPackages.ps5Key.copyOf().also { it[5] = 0x80.toByte() }
        val text = "The game files of store packages are encrypted with a key that only a console has. They cannot be extracted."
        open(data).use {
            assertFalse(it.hasGameFiles)
            assertEquals("Encrypted", it.title)
            val result = it.extract(DiskFolder(target), operation)
            assertEquals(it.files.size, result.files)
            assertTrue(pathsOf(TestPackages.listOf(target)).all { path -> path.startsWith("sce_sys/") || path.startsWith("encrypted/") })
            assertTrue(TestPackages.list("ps5-key").containsAll(TestPackages.listOf(target).filter { line -> "sce_sys/" in line }))
        }
        assertEquals(text, assertThrows(UserException::class.java) { open(data, withGameFiles = true) }.message)
        assertEquals(text, assertThrows(UserException::class.java) { Ps5Image.open(MemoryFile("a.pkg", data), TestPackages.PASSCODE, operation) }.message)
    }

    @Test
    fun `takes the details of a split package from its last part`() {
        val data = TestPackages.ps5Key
        val end = data.i64le(0x58).toInt()
        val first = data.copyOf(end)
        val last = data.copyOfRange(end, data.size)
        assertEquals("game_0.pkg is incomplete. Its details are in game_sc.pkg, which is not in the same folder.", messageOf(first, TestPackages.PASSCODE, "game_0.pkg"))
        assertEquals("game.pkg is incomplete. Its details are in the missing end of the file.", messageOf(first, TestPackages.PASSCODE, "game.pkg"))
        assertEquals("game_1.pkg is a middle part of a split package. Open game_sc.pkg.", messageOf(ByteArray(5000), TestPackages.PASSCODE, "game_1.pkg"))

        File(temporary.root, "game_sc.pkg").writeBytes(last)
        val expected = TestPackages.list("ps5-key").filter { "sce_suppl" !in it }
        open(first, TestPackages.PASSCODE, "game_0.pkg", withInstallationData = true).use {
            assertEquals("Encrypted", it.title)
            it.extract(DiskFolder(target), operation)
            assertEquals(expected, TestPackages.listOf(target))
        }
        target.deleteRecursively()
        // A package with only two files has no number in the name of the first one.
        open(first, TestPackages.PASSCODE, "game.pkg", withInstallationData = true).use {
            it.extract(DiskFolder(target), operation)
            assertEquals(expected, TestPackages.listOf(target))
        }
        target.deleteRecursively()
        // The entries that cannot be read get the name of the part that has them.
        open(last, name = "game_sc.pkg").use {
            assertFalse(it.hasGameFiles)
            it.extract(DiskFolder(target), operation)
            assertTrue(pathsOf(TestPackages.listOf(target)).any { path -> path.startsWith("encrypted/game_sc.pkg_") })
        }
        assertTrue(File(temporary.root, "game_sc.pkg").delete())
        assertEquals(
            "This package contains only metadata, no game files.",
            assertThrows(UserException::class.java) { Ps5Image.open(MemoryFile("game_sc.pkg", last), TestPackages.PASSCODE, operation) }.message,
        )
        File(temporary.root, "game_sc.pkg").writeBytes(ByteArray(5000))
        assertEquals("game_0.pkg is damaged or incomplete. This is not a PS5 package.", messageOf(first, TestPackages.PASSCODE, "game_0.pkg"))
    }

    @Test
    fun `tells what is wrong with a passcode or a file`() {
        val good = TestPackages.ps5Key
        assertEquals("The passcode needs 32 characters.", messageOf(good, "123"))
        assertEquals("The passcode or the key is wrong.", messageOf(good, TestPackages.ZEROS))
        assertEquals("The passcode or the key is wrong.", messageOf(TestPackages.ps5Kraken, TestPackages.ZEROS))
        assertEquals("test.pkg is not a PS5 package.", messageOf(ByteArray(3)))
        assertEquals("test.pkg is not a PS5 package.", messageOf(ByteArray(3000)))
        assertEquals("test.pkg is a PS4 package.", messageOf(TestPackages.ps4App))

        // A package that is still being downloaded.
        assertEquals("test.pkg is incomplete. Its details are in the missing end of the file.", messageOf(good.copyOf(700_000), TestPackages.PASSCODE))
        val missing = good.copyOf().also { it.putI64le(0x18, good.size.toLong()) }
        assertEquals("The package is incomplete. 65,536 bytes of its image are missing.", messageOf(missing, TestPackages.PASSCODE))

        val container = good.i64le(0x58).toInt()
        assertEquals("test.pkg is damaged or incomplete. The container of the package is damaged. It has too many entries.", messageOf(good.copyOf().also { it[container + 0x11] = 2 }))
        assertEquals("test.pkg is damaged or incomplete. The package is damaged or not complete.", messageOf(good.copyOf().also { it[container + 0x18] = 0x7F }))
        val id = String(good, container + 0x40, 36, Charsets.US_ASCII)
        assertEquals("The content ID ${id.take(5)} has 5 instead of 36 characters.", messageOf(good.copyOf().also { it[container + 0x45] = 0 }, TestPackages.PASSCODE))
        assertEquals("The package has no content ID. It is needed together with the passcode.", messageOf(good.copyOf().also { it[container + 0x40] = 0 }, TestPackages.PASSCODE))

        val twice = TestPackages.ps5Plain.copyOf()
        val names = (0 until twice.size - 6).filter { twice[it] == 'a'.code.toByte() && String(twice, it, 6, Charsets.ISO_8859_1) == "a.txt\u0000" }
        assertEquals(1, names.size)
        twice[names[0]] = 'b'.code.toByte()
        assertEquals("The file system of the package is damaged. It has two files with the same name.", messageOf(twice, TestPackages.PASSCODE))
    }

    @Test
    fun `tells where a damaged package is damaged`() {
        val good = TestPackages.ps5Key
        val order = open(good, TestPackages.PASSCODE).use { it.files.map { file -> file.path } }
        assertTrue("level/one/noise.bin" in order)

        // The noise is stored in the image as it is, so every changed bit of it would be in the file. The digests of the image show it.
        val block = 3
        val data = good.copyOf().also { it[0x10000 * (block + 1) + 500]++ }
        open(data, TestPackages.PASSCODE).use {
            val message = assertThrows(UserException::class.java) { it.extract(DiskFolder(target), operation) }.message
            assertEquals("'level/one/noise.bin' is damaged. Block $block of the image is damaged.", message)
            assertTrue(TestPackages.list("ps5-key").containsAll(TestPackages.listOf(target).filter { line -> !line.startsWith("empty") }))
            assertEquals(1, it.extract(DiskFolder(target), operation, listOf("eboot.bin")).files)
        }
        // Without the digests, the blocks of the compression notice most damages. The digest of the superblock decides whether they are used.
        val entry = entryOf(good, 0x40A)
        val superblock = ((good.i64le(0x20) - 0x10000) / 0x10000).toInt()
        data[entry.first + superblock * 32]++
        open(data, TestPackages.PASSCODE).use { it.extract(DiskFolder(target), operation) }
        val changed = TestPackages.list("ps5-key").filter { line -> "sce_suppl" !in line } - TestPackages.listOf(target).toSet()
        assertEquals(listOf("level/one/noise.bin", "sce_sys/imagedigs.dat"), pathsOf(changed))
    }

    @Test
    fun `never fails in an unclear way when a package is damaged`() {
        val random = java.util.Random(4)
        for ((good, passcode) in listOf(TestPackages.ps5Plain to TestPackages.PASSCODE, TestPackages.ps5App to TestPackages.ZEROS)) {
            val container = good.i64le(0x58).toInt()
            val superblock = good.i64le(0x20).toInt()
            val places = (0 until 0x100).toList() + (container until container + 0x100) + (superblock until superblock + 0x400 step 3) + (superblock + 0x10000 until superblock + 0x13000 step 5)
            for (place in places) {
                val data = good.copyOf()
                data[place] = random.nextInt(256).toByte()
                try {
                    open(data, passcode).use { it.extract(NoFolder, Operation(), it.files.map { file -> file.path }.filter { path -> "noise" !in path && "random" !in path }) }
                } catch (_: UserException) {
                    // Every message for the user is fine here.
                }
            }
        }
    }

    @Test
    fun `passes on the errors of the drive and stops when it is cancelled`() {
        val file = MemoryFile("key.pkg", TestPackages.ps5Key)
        Ps5PackageExtractor.open(file, Ps5ExtractOptions(TestPackages.PASSCODE), operation).use {
            file.failFrom = 300_000
            assertEquals("The cable is out.", assertThrows(java.io.IOException::class.java) { it.extract(DiskFolder(target), operation, listOf("level/one/noise.bin")) }.message)
            file.failFrom = Long.MAX_VALUE
            val folder = object : StorageFolder by DiskFolder(target) {
                override fun folder(name: String): StorageFolder = also { operation.cancel() }
                override fun create(name: String): PendingFile = DiskFolder(target).create(name)
            }
            assertThrows(CancellationException::class.java) { it.extract(folder, operation, listOf("eboot.bin", "level/one/map.bin", "level/one/noise.bin")) }
            assertTrue(target.walk().none { part -> part.name.contains("noise") })
        }
        file.failFrom = 100
        assertThrows(java.io.IOException::class.java) { Ps5PackageExtractor.open(file, Ps5ExtractOptions(TestPackages.PASSCODE), Operation()) }
        assertFalse(file.isOpen)
        assertThrows(CancellationException::class.java) { Ps5PackageExtractor.open(MemoryFile("key.pkg", TestPackages.ps5Key), Ps5ExtractOptions(TestPackages.PASSCODE), operation) }
    }

    @Test
    fun `needs enough space`() {
        val folder = object : StorageFolder by DiskFolder(temporary.root) {
            override val free: Long get() = 1000
        }
        open(TestPackages.ps5Key, TestPackages.PASSCODE).use {
            val message = assertThrows(UserException::class.java) { it.extract(folder, operation) }.message!!
            assertTrue(message, message.startsWith("Not enough space in "))
            assertEquals(1, it.extract(folder, operation, listOf("level/two/a.txt")).files)
        }
    }

    @Test
    fun `reads single files`() {
        val expected = TestPackages.list("ps5-key").associate { line -> line.split(' ', limit = 3).let { it[2] to it[0] } }
        Ps5Image.open(MemoryFile("key.pkg", TestPackages.ps5Key), TestPackages.PASSCODE, operation).use {
            assertEquals(listOf("level/nothing"), it.emptyFolders)
            assertEquals(it.files.map { file -> file.path }.sorted(), it.files.map { file -> file.path })
            for (file in it.files) assertEquals(expected[file.path], TestPackages.hash(it.readFile(file.path, operation)))
            assertEquals("The file is too large.", assertThrows(UserException::class.java) { it.readFile("level/one/noise.bin", operation, 1000) }.message)
            assertEquals("The package has no file 'none'.", assertThrows(UserException::class.java) { it.readFile("none", operation) }.message)

            val saved = it.extractFile("level/one/map.bin", DiskFolder(target), "my map.bin", operation)
            assertEquals("my map.bin", saved.name)
            assertEquals(expected["level/one/map.bin"], TestPackages.hash(File(target, "my map.bin").readBytes()))
            assertEquals(2, it.extract(DiskFolder(target), operation, listOf("empty.txt", "eboot.bin")))
        }
        val lost = "level/two/b.txt cannot be read. The package was built with an old version of LibProsperoPkg that did not store how its data is packed."
        Ps5Image.open(MemoryFile("old.pkg", TestPackages.ps5Old), TestPackages.PASSCODE, operation).use {
            assertEquals(lost, assertThrows(UserException::class.java) { it.readFile("level/two/b.txt", operation) }.message)
            assertEquals(lost, assertThrows(UserException::class.java) { it.extractFile("level/two/b.txt", DiskFolder(target), "b.txt", operation) }.message)
            assertFalse(File(target, "b.txt").exists())
        }
    }

    /** Place and size of an entry of the container. */
    private fun entryOf(data: ByteArray, id: Long): Pair<Int, Int> {
        val container = data.i64le(0x58).toInt()
        val row = (0 until data.u32be(container + 0x10).toInt()).map { container + data.u32be(container + 0x18).toInt() + it * 32 }.first { data.u32be(it) == id }
        return container + data.u32be(row + 16).toInt() to data.u32be(row + 20).toInt()
    }
}
