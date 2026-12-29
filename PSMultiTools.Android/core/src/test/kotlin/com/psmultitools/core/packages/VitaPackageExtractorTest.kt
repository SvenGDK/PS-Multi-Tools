package com.psmultitools.core.packages

import com.psmultitools.core.io.DiskFile
import com.psmultitools.core.io.DiskFolder
import com.psmultitools.core.io.MemorySource
import com.psmultitools.core.io.Operation
import com.psmultitools.core.io.RandomSource
import com.psmultitools.core.io.UserException
import com.psmultitools.core.io.putI32be
import com.psmultitools.core.io.readAll
import com.psmultitools.core.io.readAt
import java.io.File
import java.util.concurrent.CancellationException
import java.util.zip.Adler32
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertThrows
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder

class VitaPackageExtractorTest {
    @get:Rule
    val temporary = TemporaryFolder()

    private val operation = Operation()

    private fun open(data: ByteArray, name: String = "game.pkg") = VitaPackageExtractor.open(MemorySource(data), name)

    private fun messageOf(block: () -> Unit): String = assertThrows(UserException::class.java) { block() }.message!!

    /** Compares the extracted files with those that pkg2zip wrote. */
    private fun check(name: String, data: ByteArray, license: String, content: VitaContent, titleId: String, folder: String) {
        val expected = TestData.sections("vita-expected.txt").getValue(name).trim().lines()
        // pkg2zip had the same package.
        assertEquals(expected[0], Dump.hash(data))
        val target = temporary.newFolder(name)
        open(data).use {
            assertEquals(content, it.content)
            assertEquals(titleId, it.titleId)
            assertNull(it.existing(DiskFolder(target)))
            val result = it.extract(DiskFolder(target), license, operation)
            assertEquals(folder, result.folder)
            // Another extraction would replace files, except for a theme.
            assertEquals(content != VitaContent.Theme, it.existing(DiskFolder(target)) != null)
            assertEquals(expected.count { line -> !line.startsWith("empty") } - 1, result.files)
            // The app cannot write to the files of other apps.
            val files = target.walk().filter { file -> file.isFile }.toList()
            assertFalse(it.isLocked(DiskFolder(target)))
            assertTrue(files.all { file -> file.setReadOnly() })
            assertEquals(content != VitaContent.Theme, it.isLocked(DiskFolder(target)))
            assertTrue(files.all { file -> file.setWritable(true) })
        }
        assertEquals(1.0, operation.progress.value.fraction!!, 0.0)
        val entries = target.walk().drop(1).map { it.relativeTo(target).path.replace('\\', '/') to it }.toList()
        val actual = entries.filter { it.second.isFile }.map { (path, file) -> "${Dump.hash(file.readBytes())} $path" } +
            entries.filter { it.second.isDirectory && it.second.list()!!.isEmpty() }.map { "empty ${it.first}" }
        assertEquals(expected.drop(1).sorted().joinToString("\n"), actual.sorted().joinToString("\n"))
    }

    @Test
    fun `extracts the same files as pkg2zip`() {
        check("app", VitaSamples.app, VitaSamples.license(VitaSamples.GAME), VitaContent.App, "PCSB00001", "app/PCSB00001")
        check("update", VitaSamples.update, "", VitaContent.Update, "PCSB00001", "patch/PCSB00001")
        check("addon", VitaSamples.addOn, VitaSamples.license(VitaSamples.ADDON), VitaContent.AddOn, "PCSB00001", "addcont/PCSB00001/ADDCONT000000001")
        check("theme", VitaSamples.theme, VitaSamples.license(VitaSamples.THEME), VitaContent.Theme, "PCSB00009", "bgdl/t/00000001")
        check("mobile", VitaSamples.mobile, VitaSamples.license(VitaSamples.MOBILE, 1024), VitaContent.Mobile, "NPOA00001", "psm/NPOA00001")
        check("psp-game", VitaSamples.pspGame, "", VitaContent.PspGame, "ULES00001", "pspemu")
        check("psp-update", VitaSamples.pspUpdate, "", VitaContent.PspGame, "ULES00001", "pspemu")
        check("psp-theme", VitaSamples.pspTheme, "", VitaContent.PspTheme, "ULES00001", "pspemu")
        check("ps1-game", VitaSamples.ps1Game, VitaSamples.license(VitaSamples.PS1), VitaContent.Ps1Game, "SLES00001", "pspemu")
    }

    @Test
    fun `tells what is in a package`() {
        open(VitaSamples.app).use {
            assertEquals("Sample: Vita / game", it.title)
            assertEquals(VitaSamples.GAME, it.contentId)
            assertTrue(it.isComplete)
            assertTrue(it.content.needsLicense)
        }
        open(VitaSamples.pspGame).use {
            assertEquals("Sample: a disc?", it.title)
            assertFalse(it.content.needsLicense)
        }
    }

    @Test
    fun `writes no license without a key`() {
        open(VitaSamples.app).use { it.extract(DiskFolder(temporary.root), " ", operation) }
        assertFalse(File(temporary.root, "app/PCSB00001/sce_sys/package/work.bin").exists())
        assertTrue(File(temporary.root, "app/PCSB00001/sce_sys/package/head.bin").exists())
        // An update uses the license of its game.
        open(VitaSamples.update).use { it.extract(DiskFolder(temporary.root), "something", operation) }
        assertFalse(File(temporary.root, "patch/PCSB00001/sce_sys/package/work.bin").exists())
    }

    @Test
    fun `refuses wrong keys before it writes anything`() {
        val target = DiskFolder(temporary.newFolder("keys"))
        open(VitaSamples.app).use { app ->
            assertEquals("The zRIF key belongs to another game. Use the key of this package.", messageOf { app.extract(target, VitaSamples.license(VitaSamples.ADDON), operation) })
            val right = VitaSamples.license(VitaSamples.GAME)
            for (wrong in listOf("KO5i", "not a key!", right.dropLast(8), right.take(40) + "AAAA" + right.drop(44), VitaSamples.pack(ByteArray(100)), VitaSamples.pack(ByteArray(3000)))) {
                assertEquals(wrong, "This is not a complete zRIF key. Copy the whole text and paste it again.", messageOf { app.extract(target, wrong, operation) })
            }
            // A key of another size is for PlayStation Mobile.
            assertThrows(UserException::class.java) { app.extract(target, VitaSamples.license(VitaSamples.GAME, 1024), operation) }
        }
        assertEquals(0, target.list().size)
    }

    @Test
    fun `reads keys with and without the dictionary`() {
        val dictionary = VitaLicense.dictionary
        assertEquals(1024, dictionary.size)
        // Every zRIF with the dictionary has this number in its header.
        assertEquals(0x627D1D5DL, Adler32().apply { update(dictionary) }.value)
        val expected = VitaSamples.licenseData(VitaSamples.GAME)
        val short = VitaSamples.license(VitaSamples.GAME, dictionary = dictionary)
        assertArrayEquals(expected, VitaLicense.parse(short).data)
        assertArrayEquals(expected, VitaLicense.parse("  " + short.chunked(30).joinToString("\r\n") + "\n").data)
        assertArrayEquals(expected, VitaLicense.parse(VitaSamples.license(VitaSamples.GAME).trimEnd('=')).data)
        assertThrows(UserException::class.java) { VitaLicense.parse(VitaSamples.license(VitaSamples.GAME, dictionary = ByteArray(100) { 7 })) }
    }

    @Test
    fun `gives every theme its own download`() {
        repeat(2) { i -> open(VitaSamples.theme).use { assertEquals("bgdl/t/0000000${i + 1}", it.extract(DiskFolder(temporary.root), "", operation).folder) } }
    }

    @Test
    fun `says what is wrong with a package`() {
        val target = DiskFolder(temporary.newFolder("wrong"))
        assertEquals("The package is incomplete: 97.7 KB of 117 KB.", messageOf { open(VitaSamples.app.copyOf(100_000)).use { it.extract(target, "", operation) } })
        assertEquals("This package is for the PS3. Use the tool \"PS3 and PSP package extractor\".", messageOf { open(TestData.read("ps3.pkg")).close() })
        val message = messageOf { open(ByteArray(1000)).close() }
        assertEquals("game.pkg is not a PS3, PSP or PS Vita package.", message)
        // Another key makes the file table unreadable, a wrong number of files makes it too long.
        for (place in listOf(0xE4, 0x14)) {
            val damaged = VitaSamples.app.copyOf().also { it.putI32be(place, if (place == 0x14) 5_000_000 else 3) }
            assertEquals("The file table of the package is damaged.", messageOf { open(damaged).use { it.extract(target, "", operation) } })
        }
        assertEquals("The disc image in the package is damaged.", messageOf {
            val disc = PspBuilder.discImage(VitaSamples.disc, 16, VitaSamples.PSP).also { it.fill(0x55, it.size - 9000, it.size - 1000) }
            val data = NpBuilder(0x07, 1, VitaSamples.PSP).apply { file("USRDIR/CONTENT/EBOOT.PBP", VitaSamples.program(disc, "ULES00001"), isPspData = true) }.build(null)
            open(data).use { it.extract(target, "", operation) }
        })
        assertEquals(emptyList<String>(), target.file.walk().filter { it.isFile }.map { it.name }.toList())
        assertEquals("The package has no files for the PS Vita.", messageOf {
            open(NpBuilder(0x07, 1, VitaSamples.PSP).apply { file("PARAM.SFO", VitaSamples.sfo("TITLE" to "Nothing")) }.build(null)).use { it.extract(target, "", operation) }
        })
    }

    @Test
    fun `leaves nothing half done when the user cancels`() {
        val operation = Operation()
        val content = VitaSamples.app
        val source = object : RandomSource by MemorySource(content) {
            override fun read(position: Long, buffer: ByteArray, offset: Int, count: Int): Int {
                // This is the middle of the largest file.
                if (count > 60_000) operation.cancel()
                return MemorySource(content).read(position, buffer, offset, count)
            }
        }
        val target = DiskFolder(temporary.newFolder("canceled"))
        VitaPackageExtractor.open(source, "game.pkg").use { app -> assertThrows(CancellationException::class.java) { app.extract(target, "", operation) } }
        assertTrue(target.file.walk().none { it.name.endsWith(".part") || it.name.startsWith("\u6E2C") })
    }

    @Test
    fun `closes its package`() {
        val file = File(temporary.root, "game.pkg").also { it.writeBytes(VitaSamples.app) }
        VitaPackageExtractor.open(DiskFile(file)).close()
        assertTrue(file.delete())
        val source = CountingSource(MemorySource(ByteArray(0x200)))
        assertThrows(UserException::class.java) { VitaPackageExtractor.open(source, "x.pkg") }
        assertTrue(source.isClosed)
    }

    @Test
    fun `reads protected files at any position`() {
        val expected = TestData.noise(71, 5003)
        val file = PspProtection.openEdat(MemorySource(PspBuilder.edat(expected)))!!
        assertArrayEquals(expected, file.readAll())
        for (start in listOf(0, 1, 15, 16, 17, 4000, 5002)) assertArrayEquals(expected.copyOfRange(start, minOf(5003, start + 100)), file.readAt(start.toLong(), minOf(100, 5003 - start)))
        assertNull(PspProtection.openEdat(MemorySource(TestData.noise(72, 5000))))
        assertNull(PspProtection.openEdat(MemorySource(ByteArray(3))))
        assertNull(PspProtection.keysOf(MemorySource(TestData.noise(73, 5000))))
    }

    @Test
    fun `decompresses every form of block`() {
        val decoder = Lzrc()
        val output = ByteArray(0x8000)
        fun check(data: ByteArray, packed: ByteArray) = assertArrayEquals(data, output.copyOf(decoder.decode(packed, packed.size, output)))
        for (seed in 1..60) {
            val noise = TestData.noise(seed, 0x8000)
            // The values of the bytes and the length of repeats change from block to block.
            val block = ByteArray(0x8000)
            var i = 0
            while (i < block.size) {
                val length = 1 + (noise[i].toInt() and 0xFF) * (seed % 5) / 2
                val from = (noise[(i + 1) % noise.size].toInt() and 0xFF) * (1 + seed * 2)
                for (k in 0 until minOf(length, block.size - i)) block[i + k] = if (from in 1..i) block[i + k - from] else (noise[(i + k) % noise.size].toInt() and (255 shr seed % 8)).toByte()
                i += length
            }
            check(block, LzrcEncoder(shift = seed % 8).encode(block))
        }
        check(ByteArray(0x8000), LzrcEncoder().encode(ByteArray(0x8000)))
        check(ByteArray(0), LzrcEncoder().encode(ByteArray(0)))
        check(TestData.noise(5, 700), LzrcEncoder().store(TestData.noise(5, 700)))
    }

    @Test
    fun `notices damaged blocks`() {
        val decoder = Lzrc()
        val output = ByteArray(0x8000)
        val packed = LzrcEncoder().encode(VitaSamples.disc.copyOfRange(0x8000, 0x10000))
        var problems = 0
        for (seed in 1..400) {
            val noise = TestData.noise(seed, 8)
            val damaged = packed.copyOf(if (seed % 3 == 0) packed.size / 2 else packed.size)
            for (k in 0 until 8 step 2) damaged[((noise[k].toInt() and 0xFF) * 256 + (noise[k + 1].toInt() and 0xFF)) % damaged.size] = noise[k]
            try {
                decoder.decode(damaged, damaged.size, output)
            } catch (_: Lzrc.DamagedDataException) {
                problems++
            }
        }
        assertTrue("$problems", problems > 200)
        for (size in 0..4) assertThrows(Lzrc.DamagedDataException::class.java) { decoder.decode(ByteArray(10), size, output) }
        assertThrows(Lzrc.DamagedDataException::class.java) { LzrcEncoder().store(ByteArray(0x9000)).let { decoder.decode(it, it.size, output) } }
    }
}
