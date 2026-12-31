package com.psmultitools.core.ps3

import com.psmultitools.core.io.AesEcb
import com.psmultitools.core.io.DiskFile
import com.psmultitools.core.io.DiskFolder
import com.psmultitools.core.io.MemorySource
import com.psmultitools.core.io.Operation
import com.psmultitools.core.io.RandomSource
import com.psmultitools.core.io.UserException
import com.psmultitools.core.io.putI32be
import com.psmultitools.core.io.putI32le
import com.psmultitools.core.io.readAll
import com.psmultitools.core.io.readAt
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertSame
import org.junit.Assert.assertThrows
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import java.io.EOFException
import java.io.File
import java.util.concurrent.CancellationException
import java.util.zip.GZIPInputStream
import kotlin.random.Random

/** Test data for the server and its disc images. */
internal object DiscSamples {
    private fun resource(name: String): ByteArray = DiscSamples::class.java.getResource("/ps3/$name")!!.readBytes()

    val sfo: ByteArray get() = resource("disc.sfo")

    /** The image that the desktop program makes of the folder of [createGame]. */
    val image: ByteArray get() = GZIPInputStream(resource("disc.iso.gz").inputStream()).readBytes()

    fun content(size: Int) = ByteArray(size) { (it * 7 + size + it / 251).toByte() }

    /** Creates the same game folder as the reference program, with the same times. */
    fun createGame(folder: File): File {
        val game = File(folder, "Game")
        for (line in resource("disc-files.txt").toString(Charsets.UTF_8).lines().map { it.trim() }.filter { it.isNotEmpty() }) {
            val (path, size) = line.split('|')
            val file = File(game, path)
            if (size == "folder") {
                file.mkdirs()
                continue
            }
            file.parentFile!!.mkdirs()
            file.writeBytes(if (size == "sfo") sfo else content(size.toInt()))
        }
        val start = 1_580_702_706_000L
        game.walk().sortedByDescending { it.path.replace('\\', '/').uppercase() }.forEachIndexed { i, file -> check(file.setLastModified(start + i * 61 * 60_000L)) }
        return game
    }

    /** An image with the file system of a disc, enough to find the main program. */
    fun discWithProgram(sectors: Int, program: Int): ByteArray {
        val image = ByteArray(sectors * 2048)
        fun record(sector: Int, position: Int, target: Int, size: Int, name: String): Int {
            val start = sector * 2048 + position
            val length = (33 + name.length + 1) / 2 * 2
            image[start] = length.toByte()
            image.putI32le(start + 2, target)
            image.putI32le(start + 10, size)
            if (';' !in name) image[start + 25] = 2
            image[start + 32] = name.length.toByte()
            name.toByteArray().copyInto(image, start + 33)
            return position + length
        }
        image[16 * 2048] = 1
        "CD001".toByteArray().copyInto(image, 16 * 2048 + 1)
        record(16, 156, 20, 2048, "\u0000")
        record(20, record(20, 0, 20, 2048, "\u0000"), 21, 2048, "PS3_GAME")
        record(21, record(21, 0, 21, 2048, "\u0000"), 22, 4096, "USRDIR")
        // The entry is in the second sector of the folder.
        record(22, 0, 22, 4096, "\u0000")
        record(23, 0, program, 100, "EBOOT.BIN;1")
        "SCE\u0000".toByteArray().copyInto(image, program * 2048)
        return image
    }

    /** Encrypts the areas between the plain ones as on a real disc. [plain] has the first and last sector of each plain area. */
    fun encrypt(image: ByteArray, key: ByteArray, plain: List<IntRange>): ByteArray {
        val result = image.copyOf()
        result.putI32be(0, plain.size)
        plain.forEachIndexed { i, area ->
            result.putI32be(8 + i * 8, area.first)
            result.putI32be(12 + i * 8, area.last)
        }
        val cipher = AesEcb(key, decrypt = false)
        for (sector in 0 until image.size / 2048) {
            if (plain.any { sector in it } || sector > plain.last().last || (sector * 2048 until (sector + 1) * 2048).all { image[it] == 0.toByte() }) continue
            val last = ByteArray(16)
            last.putI32be(12, sector)
            for (block in 0 until 128) {
                val at = sector * 2048 + block * 16
                for (i in 0 until 16) last[i] = (last[i].toInt() xor result[at + i].toInt()).toByte()
                cipher.process(last, 0, 16, last, 0)
                last.copyInto(result, at)
            }
        }
        return result
    }

    /** Puts the data into complete CD sectors. */
    fun cdImage(data: ByteArray, size: Int, start: Int): ByteArray {
        val random = Random(size + start)
        return ByteArray(data.size / 2048 * size).also { image ->
            random.nextBytes(image)
            for (i in 0 until data.size / 2048) data.copyInto(image, i * size + start, i * 2048, (i + 1) * 2048)
        }
    }
}

class DiscSourcesTest {
    @get:Rule
    val folder = TemporaryFolder()

    /** Reads with many different positions and sizes and compares the result. */
    private fun compare(expected: ByteArray, source: RandomSource) {
        assertEquals(expected.size.toLong(), source.size)
        assertArrayEquals(expected, source.readAll())
        val random = Random(5)
        repeat(300) {
            val position = random.nextInt(expected.size)
            val count = minOf(random.nextInt(1, 9000), expected.size - position)
            assertArrayEquals("$position, $count", expected.copyOfRange(position, position + count), source.readAt(position.toLong(), count))
        }
        assertEquals(-1, source.read(expected.size.toLong(), ByteArray(10)))
    }

    @Test
    fun `a game folder is the same disc as the image of the desktop program`() {
        val game = DiscSamples.createGame(folder.root)
        val disc = FolderDisc.create(listOf(DiskFolder(game)), "Game", isGame = null)
        val expected = DiscSamples.image
        val image = disc.readAll()
        // The data of the disc key is made up, and the date of the image is the one of the folder.
        assertTrue(image.copyOfRange(0x840, 0xA00).any { it != 0.toByte() })
        for (data in listOf(expected, image)) {
            data.fill(0, 0x840, 0xA00)
            for (sector in 16..17) data.fill(0, sector * 2048 + 813, sector * 2048 + 829)
        }
        for (i in expected.indices) if (expected[i] != image[i]) throw AssertionError("Byte $i of sector ${i / 2048} is ${image[i]} instead of ${expected[i]}")
        assertEquals(expected.size, image.size)
        disc.close()
        // The same folder gives the same image again, also when files were closed.
        val second = FolderDisc.create(listOf(DiskFolder(game)), "Game", isGame = true)
        compare(disc.readAll(), second)
        disc.close()
        second.close()
    }

    @Test
    fun `other folders become a plain data disc`() {
        val source = folder.newFolder("Übung 1")
        File(source, "VIDEO_TS").mkdir()
        File(source, "VIDEO_TS/VIDEO_TS.IFO").writeBytes(DiscSamples.content(3000))
        val folders = listOf(DiskFolder(source))
        FolderDisc.create(folders, source.name, isGame = false).use { disc ->
            val image = disc.readAll()
            assertTrue(image.copyOf(16 * 2048).all { it == 0.toByte() })
            assertEquals("_BUNG_1 ", String(image, 16 * 2048 + 40, 8, Charsets.US_ASCII))
            assertEquals("Übung 1", String(image, 17 * 2048 + 40, 14, Charsets.UTF_16BE))
            assertArrayEquals(DiscSamples.content(3000), image.copyOfRange(image.size - 4096, image.size - 1096))
        }
        val error = assertThrows(UserException::class.java) { FolderDisc.create(folders, "Movie", isGame = true).close() }
        assertTrue(error.message!!.startsWith("Movie is not a disc game."))
        FolderDisc.create(listOf(DiskFolder(folder.newFolder("empty"))), "empty", isGame = null).use { assertEquals(34L * 2048, it.size) }
        // Long names and letters with a longer capital form stay in their place.
        FolderDisc.create(folders, "ß".repeat(16), isGame = false).use { disc ->
            val image = disc.readAll()
            assertEquals("S".repeat(32) + "\u0000", String(image, 16 * 2048 + 40, 33, Charsets.US_ASCII))
            assertEquals("ß".repeat(16), String(image, 17 * 2048 + 40, 32, Charsets.UTF_16BE))
        }
        FolderDisc.create(folders, "ΐ".repeat(16), isGame = false).use { assertEquals("_".repeat(32) + "\u0000", String(it.readAt(16L * 2048 + 40, 33), Charsets.US_ASCII)) }
    }

    /** Lists can join folders from different drives. */
    @Test
    fun `several folders become one disc`() {
        val game = DiscSamples.createGame(folder.root)
        val other = folder.newFolder("Other")
        for ((path, size) in listOf("ps3_game/USRDIR/eboot.bin" to 5, "ps3_game/USRDIR/more.dat" to 6, "more/last.bin" to 7, "PS3_DISC.SFB/no folder here.txt" to 8)) {
            File(other, path).apply { parentFile!!.mkdirs() }.writeBytes(ByteArray(size))
        }
        fun open(vararg folders: File) = Ps3Iso.open("disc", FolderDisc.create(folders.map { DiskFolder(it) }, "Game", isGame = true))
        val count = open(game).use { it.allEntries().size }
        assertTrue(File(game, "PS3_DISC.SFB").isFile)
        open(game, other).use { iso ->
            val files = iso.allEntries()
            assertEquals(files.size, files.distinctBy { it.path.lowercase() }.size)
            // Of files with the same name the first one counts, as in the listings of the server.
            assertEquals(10_000L, iso.find("PS3_GAME/USRDIR/EBOOT.BIN")?.size)
            assertEquals(6L, iso.find("PS3_GAME/USRDIR/more.dat")?.size)
            assertEquals(7L, iso.find("more/last.bin")?.size)
            assertEquals(count + 3, files.size)
        }
    }

    @Test
    fun `a game folder that changes while it is read stops the transfer`() {
        val game = DiscSamples.createGame(folder.root)
        val disc = FolderDisc.create(listOf(DiskFolder(game)), "Game", isGame = null)
        File(game, "PS3_GAME/USRDIR/EBOOT.BIN").writeBytes(ByteArray(10))
        assertThrows(EOFException::class.java) { assertEquals(0, disc.readAll().size) }
        disc.close()
        val job = Operation().apply { cancel() }
        assertThrows(CancellationException::class.java) { FolderDisc.create(listOf(DiskFolder(game)), "Game", isGame = null, job).close() }
        File(game, "PS3_GAME/PARAM.SFO").writeBytes(ByteArray(10))
        assertThrows(UserException::class.java) { FolderDisc.create(listOf(DiskFolder(game)), "Game", isGame = null).close() }
    }

    @Test
    fun `finds the files inside of all kinds of CD sectors`() {
        val data = Random(3).nextBytes(40 * 2048)
        byteArrayOf(1).copyInto(data, 16 * 2048)
        "CD001".toByteArray().copyInto(data, 16 * 2048 + 1)
        for ((size, start) in listOf(2352 to 24, 2352 to 16, 2048 to 0, 2336 to 8, 2448 to 24, 2448 to 16, 2340 to 12, 2368 to 24, 2328 to 0)) {
            val image = MemorySource(DiscSamples.cdImage(data, size, start))
            val layout = SectorLayout.of(image)
            assertEquals(SectorLayout(size, start), layout)
            val target = ByteArray(5 + 20 * 2048)
            layout.read(image, 13, 20, target, 5)
            assertArrayEquals(data.copyOfRange(13 * 2048, 33 * 2048), target.copyOfRange(5, target.size))
            assertThrows(EOFException::class.java) { layout.read(image, 39, 2, target, 0) }
        }
        assertEquals(SectorLayout.usual, SectorLayout.of(MemorySource(ByteArray(100))))
        // Large requests are read in pieces.
        val large = ByteArray(1200 * 2048) { (it / 2048 * 3 + it).toByte() }
        val target = ByteArray(1100 * 2048)
        SectorLayout.usual.read(MemorySource(DiscSamples.cdImage(large, 2352, 24)), 50, 1100, target, 0)
        assertArrayEquals(large.copyOfRange(50 * 2048, 1150 * 2048), target)
    }

    @Test
    fun `decrypts disc images while they are read`() {
        val key = Random(7).nextBytes(16)
        val plain = DiscSamples.discWithProgram(sectors = 120, program = 45)
        Random(8).nextBytes(plain, 46 * 2048, plain.size)
        // Sectors that were never written stay empty on an encrypted disc.
        plain.fill(0, 70 * 2048, 73 * 2048)
        val areas = listOf(0..30, 50..60, 100..119)
        val encrypted = DiscSamples.encrypt(plain, key, areas)
        val expected = plain.copyOf()
        encrypted.copyInto(expected, 0, 0, 2048)
        assertTrue(!encrypted.copyOfRange(45 * 2048, 46 * 2048).contentEquals(plain.copyOfRange(45 * 2048, 46 * 2048)))
        val source = EncryptedDisc.open(MemorySource(encrypted), key)
        assertTrue(source is EncryptedDisc)
        compare(expected, source)

        // An image that is decrypted already keeps the list of its areas.
        val done = MemorySource(expected)
        assertSame(done, EncryptedDisc.open(done, key))
        // Without encrypted areas there is nothing to do.
        val whole = MemorySource(DiscSamples.encrypt(plain, key, listOf(0..119)))
        assertSame(whole, EncryptedDisc.open(whole, key))
        val small = MemorySource(ByteArray(100))
        assertSame(small, EncryptedDisc.open(small, key))
    }

    @Test
    fun `reads cut off and damaged encrypted images without a crash`() {
        val key = ByteArray(16)
        val encrypted = DiscSamples.encrypt(DiscSamples.discWithProgram(60, 45), key, listOf(0..30, 50..59))
        for (size in listOf(17 * 2048, 21 * 2048 + 100, 40 * 2048 + 1000, 45 * 2048 + 3)) {
            val source = EncryptedDisc.open(MemorySource(encrypted.copyOf(size)), key)
            assertEquals(size, source.readAll().size)
        }
        val random = Random(9)
        repeat(300) {
            val damaged = encrypted.copyOf()
            repeat(20) { damaged[random.nextInt(24 * 2048)] = random.nextInt().toByte() }
            damaged[3] = random.nextInt(1, 40).toByte()
            assertEquals(damaged.size, EncryptedDisc.open(MemorySource(damaged), key).readAll().size)
        }
    }

    @Test
    fun `finds keys next to the image and in the folder for keys`() {
        val root = folder.newFolder("share")
        for (path in listOf("PS3ISO/Sport", "REDKEY/Sport", "PS3ISO/REDKEY")) File(root, path).mkdirs()
        val tree = SharedTree(NetServerShare(DiskFolder(root)))
        fun key(vararg path: String) = SharedKeys.find(tree.also { it.forget() }, path.toList())?.let { bytes -> bytes[0].toInt() }
        assertEquals(null, key("PS3ISO", "Sport", "A.iso"))
        File(root, "PS3ISO/REDKEY/B.dkey").writeText("no key")
        File(root, "REDKEY/A.dkey").writeText("\uFEFF\n 0101 0101-01010101 0101010101010101 \nmore")
        assertEquals(1, key("PS3ISO", "Sport", "A.iso"))
        File(root, "REDKEY/Sport/A.key").writeBytes(ByteArray(16) { 2 })
        assertEquals(2, key("PS3ISO", "Sport", "A.iso.0"))
        File(root, "PS3ISO/Sport/a.DKEY").writeText("03".repeat(16))
        assertEquals(3, key("PS3ISO", "Sport", "A.iso"))
        assertEquals(null, key("PS3ISO", "B.iso"))
    }

    @Test
    fun `joins the parts of split files`() {
        val root = folder.newFolder("parts")
        for ((name, size) in listOf("Game.iso.0" to 3000, "Game.iso.1" to 3000, "Game.iso.2" to 500, "Game.iso.4" to 9, "data.66600" to 10, "data.66601" to 5, "single.iso.0" to 7, "gap.66600" to 3, "gap.66602" to 3,
            "lone.66601" to 6, "lone.iso.1" to 8, "two.iso.00" to 4, "two.iso.0" to 3, "two.iso.1" to 2, "plain.0" to 1)) File(root, name).writeBytes(DiscSamples.content(size))
        val tree = SharedTree(NetServerShare(DiskFolder(root)))
        fun size(name: String) = tree.open(listOf(name))?.source?.use { it.size }
        assertEquals(6500L, size("Game.iso.0"))
        assertEquals(6500L, size("game.ISO"))
        assertEquals(3000L, size("Game.iso.1"))
        assertEquals(15L, size("data.66600"))
        assertEquals(15L, size("data"))
        assertEquals(7L, size("single.iso"))
        assertEquals(null, size("Game"))
        // An image tells the console how large it is. For other files a missing part would not be noticed.
        for (name in listOf("gap", "gap.66600")) assertEquals("Part gap.66601 is missing.", assertThrows(UserException::class.java) { size(name) }.message)
        // Parts behind a gap and parts without a first one are files of their own.
        assertEquals(listOf(3L, 9L, 6L, null, 8L, null), listOf("gap.66602", "Game.iso.4", "lone.66601", "lone", "lone.iso.1", "lone.iso").map(::size))
        // This name does not belong to the parts with one digit.
        assertEquals(4L, size("two.iso.00"))
        assertEquals(5L, size("two.iso.0"))
        // Only images have parts with this ending.
        assertEquals(listOf(1L, null), listOf("plain.0", "plain").map(::size))
        assertEquals(listOf("a.iso.0", "a.iso.1"), SharedTree.partNames("a.iso.0").take(2).toList())
        assertEquals("a.66699", SharedTree.partNames("a.66600").last())
        assertEquals("a.iso.66601", SharedTree.partNames("a.iso.66600").elementAt(1))
        for (name in listOf("a.iso", "a.iso.1", "a.66601", "a.iso.100")) assertEquals(0, SharedTree.partNames(name).count())
        assertEquals(DiskFile(File(root, "data.66600")), tree.find(listOf("DATA.66600"))?.file)
    }
}
