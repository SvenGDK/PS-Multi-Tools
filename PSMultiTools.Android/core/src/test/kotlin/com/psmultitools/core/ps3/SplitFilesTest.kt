package com.psmultitools.core.ps3

import com.psmultitools.core.discs.Neighbours
import com.psmultitools.core.discs.Samples
import com.psmultitools.core.discs.Samples.attempt
import com.psmultitools.core.discs.Samples.with
import com.psmultitools.core.io.DiskFile
import com.psmultitools.core.io.DiskFolder
import com.psmultitools.core.io.Operation
import com.psmultitools.core.io.putI32le
import com.psmultitools.core.io.readAll
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import java.io.File

/** The parts of a file become one file on the disc, and all other files stay as they are. Nothing gets lost without a word. */
class SplitFilesTest {
    @get:Rule
    val temporary = TemporaryFolder()

    private val folder get() = DiskFolder(temporary.root)

    private val sizes = mapOf(
        "a.66600" to 10, "a.66601" to 11, "a.66602" to 12, "whole" to 5, "whole.66600" to 31, "whole.66602" to 32, "done" to 6, "done.66603" to 33, "Mixed.66600" to 41, "mixed.66601" to 42,
        "single.66600" to 51, "image.iso.0" to 61, "image.iso.2" to 62, "image.iso.66600" to 63, "image.iso.66605" to 64, "other.iso.3" to 65, "normal.dat" to 7, "zero.66600" to 0, "zero.66601" to 1,
        "place.66600" to 34, "UPPER" to 8, "Upper.66600" to 35,
    )

    /** The names on the disc and their sizes. */
    private val wanted = mapOf(
        "a" to 33L, "whole" to 5L, "whole.66600" to 31L, "whole.66602" to 32L, "done" to 6L, "done.66603" to 33L, "Mixed" to 83L, "single" to 51L, "image.iso.0" to 61L, "image.iso.2" to 62L,
        "image.iso.66600" to 63L, "image.iso.66605" to 64L, "other.iso.3" to 65L, "normal.dat" to 7L, "zero" to 1L, "place.66600" to 34L, "UPPER" to 8L, "Upper.66600" to 35L,
    )

    private fun createGame(): File = temporary.newFolder("game").also { game ->
        game.with("PS3_GAME/PARAM.SFO", Samples.resource("ps3/PARAM.SFO"))
        for ((name, size) in sizes) game.with("PS3_GAME/USRDIR/$name", Samples.noise(size + 1, size))
        // A folder and a file with the same name are not possible on a disc, either.
        game.with("PS3_GAME/USRDIR/place/file", byteArrayOf(1))
    }

    private fun check(image: Ps3Iso, game: File) {
        val files = image.allEntries().filter { !it.isFolder && it.path.substringBeforeLast('/') == "PS3_GAME/USRDIR" }
        assertEquals(wanted.toSortedMap().toString(), files.associate { it.name to it.size }.toSortedMap().toString())
        // All bytes of the folder are in the image.
        assertEquals(sizes.values.sum().toLong(), files.sumOf { it.size })
        for ((name, parts) in mapOf("a" to listOf("a.66600", "a.66601", "a.66602"), "whole.66602" to listOf("whole.66602"), "Mixed" to listOf("Mixed.66600", "mixed.66601"), "whole" to listOf("whole"))) {
            assertArrayEquals(name, parts.map { File(game, "PS3_GAME/USRDIR/$it").readBytes() }.reduce { a, b -> a + b }, image.openFile(image.find("PS3_GAME/USRDIR/$name")!!).readAll())
        }
    }

    @Test
    fun `an image has every part`() {
        val game = createGame()
        val file = Ps3IsoBuilder.create(DiskFolder(game), folder, "game.iso", false, Operation()).single()
        val target = temporary.newFolder("files")
        fun names() = target.walk().filter { it.isFile }.map { it.relativeTo(target).invariantSeparatorsPath }.sorted().toList()
        Ps3Iso.open(file).use { iso ->
            check(iso, game)
            // The second time the files are there already. Those of the image stay, and parts of an earlier image go.
            val count = Ps3IsoTools.extract(iso, DiskFolder(target), true, Operation())
            val names = names()
            assertEquals((wanted.keys + "place/file").sorted(), names.filter { it.startsWith("PS3_GAME/USRDIR/") }.map { it.substringAfter("USRDIR/") }.sorted())
            target.with("PS3_GAME/USRDIR/a.66603", byteArrayOf(1))
            target.with("PS3_GAME/USRDIR/NORMAL.DAT.66600", byteArrayOf(1))
            // Files that have nothing to do with the image stay.
            target.with("PS3_GAME/USRDIR/mine.dat.66600", byteArrayOf(1))
            target.with("other/normal.dat.66600", byteArrayOf(1))
            assertEquals(count, Ps3IsoTools.extract(iso, DiskFolder(target), true, Operation()))
            assertEquals((names + "PS3_GAME/USRDIR/mine.dat.66600" + "other/normal.dat.66600").sorted(), names())
        }
    }

    @Test
    fun `a folder as disc has every part`() {
        val game = createGame()
        // A plain data disc has the same files.
        for (isGame in listOf(true, false)) Ps3Iso.open("game", FolderDisc.create(listOf(DiskFolder(game)), "game", isGame)).use { check(it, game) }
    }

    @Test
    fun `joins an image that is complete without the rest`() {
        // A new image has replaced a larger one, which left a part behind.
        val image = DiscSamples.discWithProgram(sectors = 60, program = 45)
        fun join(sectors: Int): String {
            val data = image.copyOf().also { it.putI32le(16 * 2048 + 80, sectors) }
            val first = DiskFile(temporary.root.with("game.iso.0", data.copyOf(70_000)))
            temporary.root.with("game.iso.1", data.copyOfRange(70_000, data.size))
            return attempt { "${SplitFiles.join(first, Neighbours(folder), folder, "game.iso", Operation()).size}" }
        }
        val old = temporary.root.with("game.iso.4", ByteArray(10))
        assertEquals("${image.size}", join(60))
        // The file system says that something is missing, or nothing at all.
        for (sectors in listOf(61, 90, 0)) assertEquals("! Part game.iso.2 is missing.", join(sectors))
        // Without a file system nothing tells whether the parts are complete.
        val other = DiskFile(temporary.root.with("other.iso.0", ByteArray(70_000)))
        temporary.root.with("other.iso.2", ByteArray(10))
        assertEquals("! Part other.iso.1 is missing.", attempt { SplitFiles.join(other, Neighbours(folder), folder, "other.iso", Operation()).name })
        // Without a part behind the gap nobody can tell what is missing, so the parts are joined.
        check(old.delete())
        assertEquals("${image.size}", join(90))
    }

    /** "game.iso.00" is another name than "game.iso.0", so it has nothing to do with these parts. */
    @Test
    fun `a name with another number of digits is a file of its own`() {
        val names = listOf("game.iso.0" to 3, "game.iso.1" to 2, "game.iso.00" to 4, "game.iso.01" to 5)
        for ((name, size) in names) temporary.root.with(name, ByteArray(size))
        fun parts(name: String) = SplitFiles.partsOf(DiskFile(File(temporary.root, name)), Neighbours(folder)).map { it.name }
        assertEquals(listOf("game.iso.00"), parts("game.iso.00"))
        assertEquals(listOf("game.iso.01"), parts("game.iso.01"))
        assertEquals(listOf("game.iso.0", "game.iso.1"), parts("game.iso.1"))
    }
}
