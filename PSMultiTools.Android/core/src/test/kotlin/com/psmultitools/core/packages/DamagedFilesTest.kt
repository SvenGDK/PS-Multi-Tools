package com.psmultitools.core.packages

import com.psmultitools.core.imaging.DdsImage
import com.psmultitools.core.imaging.Pictures
import com.psmultitools.core.io.MemorySource
import com.psmultitools.core.io.Operation
import com.psmultitools.core.io.RandomSource
import com.psmultitools.core.io.UserException
import com.psmultitools.core.io.describe
import org.junit.Assert.assertEquals
import org.junit.Assert.assertThrows
import org.junit.Assert.assertTrue
import org.junit.Test
import java.io.IOException
import java.util.Random

/**
 * Changes random bytes of all test files. Whatever a damaged file does, it has to end with a result or with an error for the user, never with
 * a failure of the program, an endless loop or a full memory.
 */
class DamagedFilesTest {
    /** A copy with changed bytes and maybe another end. The original is not copied, because the packages are large. */
    private class DamagedSource(private val data: ByteArray, private val random: Random, places: List<IntRange>) : RandomSource {
        private val changes = sortedMapOf<Int, Byte>()
        val note = StringBuilder()

        override val size: Long = if (random.nextInt(6) == 0) random.nextInt(data.size + 1).toLong() else data.size.toLong()

        init {
            if (size < data.size) note.append("cut:${size.toString(16)} ")
            repeat(random.nextInt(5) + if (size < data.size) 0 else 1) {
                val place = places[random.nextInt(places.size)]
                val start = place.first + random.nextInt(place.last - place.first + 1)
                val value = value()
                value.forEachIndexed { i, byte -> if (start + i < data.size) changes[start + i] = byte }
                note.append("${start.toString(16)}=${value.joinToString("") { "%02X".format(it) }} ")
            }
        }

        /** Numbers in the headers have four or eight bytes. The largest and smallest ones find the most mistakes. */
        private fun value(): ByteArray = when (random.nextInt(6)) {
            0 -> byteArrayOf(random.nextInt(256).toByte())
            1 -> ByteArray(4).also { random.nextBytes(it) }
            2 -> ByteArray(4) { if (it == 0) 0x7F else -1 }
            3 -> ByteArray(if (random.nextBoolean()) 4 else 8) { -1 }
            4 -> ByteArray(if (random.nextBoolean()) 4 else 8)
            else -> ByteArray(4) { if (it == 3) random.nextInt(256).toByte() else 0 }
        }

        override fun read(position: Long, buffer: ByteArray, offset: Int, count: Int): Int {
            if (position >= size) return -1
            val part = minOf(count.toLong(), size - position).toInt()
            data.copyInto(buffer, offset, position.toInt(), position.toInt() + part)
            for ((place, byte) in changes.subMap(position.toInt(), position.toInt() + part)) buffer[offset + place - position.toInt()] = byte
            return part
        }

        fun toBytes(): ByteArray = ByteArray(size.toInt()).also { if (it.isNotEmpty()) read(0, it) }
    }

    private fun damage(name: String, data: ByteArray, places: List<IntRange> = listOf(data.indices), rounds: Int = ROUNDS, use: (DamagedSource) -> Unit) {
        var results = 0
        for (round in 0 until rounds) {
            val source = DamagedSource(data, Random(round * 104729L + 17 + name.hashCode()), places)
            val start = System.nanoTime()
            try {
                use(source)
                results++
            } catch (_: UserException) {
                // This is what the user should see.
            } catch (_: IOException) {
                // The end of the file is missing.
            } catch (error: Throwable) {
                throw AssertionError("$name with ${source.note}", error)
            }
            val seconds = (System.nanoTime() - start) / 1e9
            assertTrue("$name with ${source.note} needs $seconds s", seconds < 5)
        }
        assertTrue("$name cannot be read at all", results > 0)
    }

    private fun readAll(source: RandomSource, name: String) = PackageInfo.open(source, name).use {
        Dump.of(it)
        if (it.canSaveFiles) it.saveFiles(it.files, CountingFolder(), Operation())
    }

    @Test
    fun `packages of PS3, PSP and PS Vita`() {
        for (name in listOf("ps3.pkg", "debug.pkg", "psp.pkg", "vita.pkg")) damage(name, TestData.read(name), listOf(0..0x140, TestData.read(name).indices)) { source ->
            readAll(source, name)
            // The files of PS Vita packages cannot be extracted.
            if (name != "vita.pkg") NpPackage.open(source, name).use { it.extract(CountingFolder(), Operation()) }
        }
    }

    @Test
    fun `packages of the PS4`() {
        damage("ps4.pkg", TestData.read("ps4.pkg"), listOf(0..0x100, 0x400..0x440, 0x2000..0x2B00, 0x2000..0x8000)) { source ->
            PackageSummary.read(source, "ps4.pkg")
            readAll(source, "ps4.pkg")
        }
    }

    @Test
    fun `packages of the PS5`() {
        val places = listOf(0..0x100, 0xD0000..0xD0100, 0xD0400..0xD0500, 0xD3560..0xD3D50, 0xD2000..0xD6000, 0xF0000..0xF3BF2, 0xF3B00..0xF3BF2)
        damage("ps5.pkg", TestData.read("ps5.pkg"), places) { source ->
            PackageSummary.read(source, "ps5.pkg")
            readAll(source, "ps5.pkg")
        }
        damage("ps5.pkg", TestData.read("ps5.pkg"), places) { source ->
            Ps5Package.open(source, "ps5.pkg").use { pack ->
                for (entry in pack.entries.take(100)) if (entry.size < 1 shl 20) pack.decrypt(entry, "0".repeat(32))
                pack.extractSupplement(CountingFolder(), Operation())
                Ps5PackageTables.read(pack, Ps5PackageTables.readConfiguration(pack))
            }
        }
    }

    @Test
    fun `the check of a package of the PS5`() {
        val places = listOf(0..0x100, 0xD0000..0xD0100, 0xD0400..0xD0500, 0xD3560..0xD3D50, 0xD2000..0xD6000, 0xF0000..0xF3BF2)
        damage("ps5.pkg", TestData.read("ps5.pkg"), places, ROUNDS / 3) { source ->
            Ps5Package.open(source, "ps5.pkg").use { Ps5PackageCheck.run(it, "", withContent = true, Operation()) }
        }
    }

    /** A content ID ends at its first NUL character, so a damaged one is too short. A console does not install such a package. */
    @Test
    fun `a content ID that is too short`() {
        val expected = mapOf(9 to "The content ID UP0002-PP has 9 instead of 36 characters.", 35 to "The content ID UP0002-PPSA54321_00-SAMPLEGAME00000 has 35 instead of 36 characters.", 0 to "The package has no content ID.")
        for ((length, text) in expected) {
            val data = TestData.read("ps5.pkg").copyOf().also { it[0xD0000 + 0x40 + length] = 0 }
            for (contentId in listOf("", "UP0002-PPSA54321_00-SAMPLEGAME000005")) {
                val report = Ps5Package.open(MemorySource(data), "ps5.pkg").use { Ps5PackageCheck.run(it, contentId, withContent = false, Operation()) }
                assertEquals(CheckState.Wrong to "A console cannot install this package.", report.state to report.summary)
                assertEquals(listOf(text), report.lines.filter { it.name == "Content ID" }.map { it.text })
            }
        }
    }

    @Test
    fun `split packages and disc backups`() {
        val disc = SplitSamples.disc()
        damage("app.json", disc.getValue("app.json")) { source ->
            val file = MemoryFile("app.json", source.toBytes())
            val folder = object : CountingFolder() {
                override fun list() = disc.map { (name, data) -> MemoryFile(name, data) }
            }
            Ps5DiscBackup.isList(file)
            Ps5DiscBackup.open(file, folder).run {
                readContentId()
                check(Operation())
            }
        }
        val parts = SplitSamples.packages()
        for (name in listOf("x_0.pkg", "x_sc.pkg", "y_0.pkg")) damage(name, parts.getValue(name), listOf(0..0x100, 0x400..0x440)) { source ->
            val files = parts.map { (part, data) -> MemoryFile(part, if (part == name) source.toBytes() else data) }
            PackageMerger.find(files).sets.filter { it.problem == null }.forEach { PackageMerger.merge(it, CountingFolder(), Operation()) }
        }
    }

    @Test
    fun `program files of the PSP`() {
        damage("EBOOT.PBP", TestData.read("EBOOT.PBP"), listOf(0..0x27, 0..0x200)) { source ->
            readAll(source, "EBOOT.PBP")
            PbpFile.open(source, "EBOOT.PBP").use {
                it.content
                it.discId
                it.extract(CountingFolder(), Operation())
            }
        }
    }

    @Test
    fun `programs of the PS5`() {
        for (name in listOf("eboot.bin", "libc.prx")) damage(name, TestData.read(name), listOf(0..0x200)) { source ->
            val file = MemoryFile(name, source.toBytes())
            Ps5Executables.identify(file)
            Ps5Executables.canStart(file)
            Ps5Programs.inspectPacked(name, source.toBytes())
        }
    }

    @Test
    fun trophies() {
        val ps3 = NpPackage.open(MemorySource(TestData.read("ps3.pkg")), "ps3.pkg").use { it.readFile("TROPDIR/NPWR01234_00/TROPHY.TRP")!! }
        val ps4 = Ps4Package.open(MemorySource(TestData.read("ps4.pkg")), "ps4.pkg").use { it.readFile("trophy/trophy00.trp")!! }
        val ps5 = Ps5Package.open(MemorySource(TestData.read("ps5.pkg")), "ps5.pkg").use { it.readFile("trophy2/trophy00.ucp")!! }
        for ((name, data) in listOf("ps3.trp" to ps3, "ps4.trp" to ps4, "ps5.ucp" to ps5)) damage(name, data) { source -> TrophySet.tryRead(source.toBytes())?.let { Dump.of(it) } }
    }

    @Test
    fun `texts of packages`() {
        val pack = Ps5Package.open(MemorySource(TestData.read("ps5.pkg")), "ps5.pkg")
        damage("pfsimage.xml", Ps5PackageTables.readConfiguration(pack)!!.toByteArray()) { source -> Ps5PackageTables.parse(String(source.toBytes())) }
        damage("param.json", pack.paramJson!!.toByteArray()) { source ->
            Ps5ParamInfo.parse(String(source.toBytes())).run { check(listOf(title, contentId, contentVersion, categoryText, requiredFirmware, deeplinkUri, toJson()).size == 7) }
        }
    }

    @Test
    fun `texts with very many levels`() {
        val json = "{\"a\":".repeat(100_000) + "1" + "}".repeat(100_000)
        assertEquals("param.json is damaged.", describe(assertThrows(UserException::class.java) { Ps5ParamInfo.parse(json) }).substringBefore('\n'))
        val xml = "<dir name=\"a\">".repeat(100_000) + "</dir>".repeat(100_000)
        assertEquals("The configuration in the package is damaged.", describe(assertThrows(UserException::class.java) { Ps5PackageTables.parse("<a><pfs-image><root>$xml</root></pfs-image></a>") }))
    }

    @Test
    fun pictures() {
        for ((name, data) in PictureSamples.textures()) damage(name, data, listOf(0..147), ROUNDS / 3) { source ->
            val bytes = source.toBytes()
            Pictures.sizeOf(bytes)
            // Large sizes are allowed, but they would only make the test slow.
            if (DdsImage.sizeOf(bytes).run { width.toLong() * height } < 1 shl 20) DdsImage.decode(bytes).toPng()
        }
        for ((name, data) in PictureSamples.files()) damage(name, data, listOf(0..63)) { source -> Pictures.sizeOf(source.toBytes()) }
    }

    private companion object {
        const val ROUNDS = 200
    }
}
