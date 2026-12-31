package com.psmultitools.core.ps3

import com.psmultitools.core.discs.FakeFile
import com.psmultitools.core.discs.FakeFolder
import com.psmultitools.core.discs.Samples
import com.psmultitools.core.discs.ZeroSource
import com.psmultitools.core.io.JoinedSource
import com.psmultitools.core.io.MemorySource
import com.psmultitools.core.io.Operation
import com.psmultitools.core.io.RandomSource
import com.psmultitools.core.io.StorageFile
import com.psmultitools.core.io.StorageFolder
import com.psmultitools.core.io.UserException
import com.psmultitools.core.io.at
import java.io.ByteArrayOutputStream
import org.junit.Assert.assertEquals
import org.junit.Assert.assertThrows
import org.junit.Assert.assertTrue
import org.junit.Test

/** Images with files over 4 GB and with very many files. Nothing of them is on a drive. */
class LargeImageTest {
    private val expected = Samples.expected("ps3.txt")

    @Test
    fun `writes the same tables for large files as the desktop program`() {
        val game = Ps3Samples.fakeGame("large")
        val (size, checksum, sectors) = expected.getValue("large.head").split(' ')
        val head = head(game)
        assertEquals("$size $checksum", Ps3Samples.masked(head))

        // The entries of a file with several parts belong together again.
        val image = Ps3Iso.open("large.iso", JoinedSource(listOf<RandomSource>(MemorySource(head), ZeroSource(sectors.toLong() * 2048 - head.size))))
        assertTrue(image.isComplete)
        val files = image.allEntries().filter { !it.isFolder }.associate { it.path to it.size }
        assertEquals(8589935496, files["PS3_GAME/USRDIR/data/two parts and more.psarc"])
        assertEquals(4L * 0x40000000 + 77, files["PS3_GAME/USRDIR/split.dat"])
        assertEquals(listOf(4294965247, 4294965248, 4294965249), listOf("less", "exact", "one more").map { files["PS3_GAME/USRDIR/data/$it.bin"] })
        assertEquals(8, files.size)
    }

    @Test
    fun `writes large images and large files in parts`() {
        val game = FakeFolder("game")
        game.folder("PS3_GAME").entries["PARAM.SFO"] = FakeFile("PARAM.SFO", Samples.resource("ps3/PARAM.SFO"))
        game.folder("PS3_GAME").folder("USRDIR").entries["big.dat"] = FakeFile("big.dat") { ZeroSource(SplitFiles.GAME_FILE_LIMIT) }
        val target = FakeFolder("target")
        val parts = Ps3IsoBuilder.create(game, target, "Game.iso", true, Operation())
        assertEquals(listOf("Game.iso.0", "Game.iso.1"), parts.map { it.name })
        assertEquals(SplitFiles.ISO_PART_SIZE, parts[0].size)

        val head = head(game)
        val image = Ps3Iso.open("Game.iso", JoinedSource(listOf<RandomSource>(MemorySource(head), ZeroSource(parts.sumOf { it.size } - head.size))))
        // What an earlier extraction has left of the same files would be read with the new ones.
        val folder = target.folder("PS3_GAME").folder("USRDIR")
        fun FakeFolder.put(name: String) = entries.put(name, FakeFile(name, onDelete = { entries.remove(name) }) { ZeroSource(9) })
        for (name in listOf("big.dat", "big.dat.66603", "big.dat.66604", "big.dat.66650", "other.dat.66600", "big.dat.iso.7")) folder.put(name)
        target.folder("PS3_GAME").put("PARAM.SFO.66600")
        assertEquals(2, Ps3IsoTools.extract(image, target, true, Operation()))
        fun files() = (target.at("PS3_GAME/USRDIR") as StorageFolder).list().associate { it.name to (it as StorageFile).size }.toSortedMap()
        val others = mapOf("other.dat.66600" to 9L, "big.dat.iso.7" to 9L)
        val new = mapOf("big.dat.66600" to 0x40000000L, "big.dat.66601" to 0x40000000L, "big.dat.66602" to 0x40000000L, "big.dat.66603" to 0x3FFF0001L)
        assertEquals((new + others).toSortedMap(), files())
        assertEquals(listOf("USRDIR", "PARAM.SFO"), target.folder("PS3_GAME").list().map { it.name })

        // Without parts the complete file takes their place.
        for (name in new.keys) folder.put(name)
        assertEquals(2, Ps3IsoTools.extract(image, target, false, Operation()))
        assertEquals((mapOf("big.dat" to SplitFiles.GAME_FILE_LIMIT) + others).toSortedMap(), files())
    }

    /** A disc image has at most 0xFFFFFFFF sectors. */
    @Test
    fun `refuses a folder that is too large`() {
        val game = FakeFolder("game")
        game.folder("PS3_GAME").entries["PARAM.SFO"] = FakeFile("PARAM.SFO", Samples.resource("ps3/PARAM.SFO"))
        game.folder("PS3_GAME").folder("USRDIR").entries["big.dat"] = FakeFile("big.dat") { ZeroSource(0x100000000L * 2048) }
        val message = "The folder is too large for a disc image."
        assertEquals(message, assertThrows(UserException::class.java) { Ps3IsoBuilder.create(game, FakeFolder("target"), "Game.iso", true, Operation()) }.message)
        assertEquals(message, assertThrows(UserException::class.java) { FolderDisc.create(listOf(game), "Game", isGame = true).close() }.message)
    }

    @Test
    fun `creates images with more than a hundred thousand files`() {
        val game = FakeFolder("game")
        game.folder("PS3_GAME").entries["PARAM.SFO"] = FakeFile("PARAM.SFO", Samples.resource("ps3/PARAM.SFO"))
        val names = ArrayList<String>()
        for (i in 0 until 300) {
            val folder = game.folder("PS3_GAME").folder("USRDIR").folder("part ${i % 7}").folder("folder number $i")
            for (n in 0 until 400) {
                val name = "a file with a normal name $n.dat"
                folder.entries[name] = FakeFile(name) { ZeroSource((i * n % 5000).toLong()) }
                names += "PS3_GAME/USRDIR/part ${i % 7}/folder number $i/$name"
            }
        }
        val head = head(game)
        val image = Ps3Iso.open("many.iso", JoinedSource(listOf<RandomSource>(MemorySource(head), ZeroSource(4L shl 30))))
        val files = image.allEntries().filter { !it.isFolder }
        assertEquals((names + "PS3_GAME/PARAM.SFO").sorted(), files.map { it.path }.sorted())
        // All files stand one after the other, without a hole.
        var next = head.size / 2048L
        for (file in files.filter { it.size > 0 }.sortedBy { it.firstSector }) {
            assertEquals(file.path, next, file.firstSector)
            next += (file.size + 2047) / 2048
        }
        assertEquals(image.expectedSize, next * 2048)
    }

    private fun head(game: StorageFolder): ByteArray = ByteArrayOutputStream().also { output -> Ps3IsoBuilder.read(game, Operation()).writeHead { output.write(it) } }.toByteArray()
}
