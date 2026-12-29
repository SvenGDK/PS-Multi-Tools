package com.psmultitools.core.ps3

import com.psmultitools.core.discs.MissingFilesException
import com.psmultitools.core.discs.Neighbours
import com.psmultitools.core.discs.Samples
import com.psmultitools.core.discs.Samples.attempt
import com.psmultitools.core.discs.Samples.with
import com.psmultitools.core.io.DiskFile
import com.psmultitools.core.io.DiskFolder
import com.psmultitools.core.io.Operation
import java.io.File
import java.util.concurrent.CancellationException
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertThrows
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder

class Ps3IsoJobsTest {
    @get:Rule
    val temporary = TemporaryFolder()

    private val folder get() = DiskFolder(temporary.root)

    @Test
    fun `creates, extracts and patches a game`() {
        val game = Ps3Samples.writeGame("game", temporary.newFolder("game"))
        val summary = Ps3IsoJobs.readGame(game)
        val name = Ps3IsoJobs.imageName(summary)
        assertEquals("Test Game_ The _Unicode_ Edition-BLES-01234.iso", name)
        val created = Ps3IsoJobs.create(game, folder, name, false, Operation())
        assertEquals("The ISO file was created.", created.message)
        val image = created.files.single() as DiskFile

        val target = folder.folder(Ps3IsoJobs.folderName(image.name)) as DiskFolder
        assertNull(Ps3IsoJobs.questionBeforeExtracting(target))
        val extracted = Ps3IsoJobs.extract(image, Neighbours.None, target, true, Operation())
        assertEquals("82 files were extracted.", extracted.message)
        assertFalse(extracted.isWarning)
        assertEquals("${target.location} already contains files. Files with the same name are replaced.", Ps3IsoJobs.questionBeforeExtracting(target))

        val (operation, log) = Samples.logged()
        val patched = Ps3IsoJobs.patch(image, Neighbours.None, "4.21", operation)
        assertEquals("The game asks for firmware 4.21 now. 2 programs were changed.", patched.message)
        assertEquals(listOf("Changed PS3_GAME/USRDIR/EBOOT.BIN", "Changed PS3_GAME/USRDIR/lib.sprx"), log.takeLast(2))
        assertEquals(listOf(image), patched.files)
        assertEquals("Nothing had to be changed. The game already starts on firmware 4.21.", Ps3IsoJobs.patch(image, Neighbours.None, "4.21", Operation()).message)
        assertEquals("4.21", Ps3IsoJobs.readGame(image).firmware)
    }

    @Test
    fun `warns after extracting an encrypted image`() {
        val image = createGame()
        val position = Ps3Iso.open(image).use { it.find("PS3_GAME/USRDIR/EBOOT.BIN")!!.firstSector * 2048 }
        image.edit().use { it.write(position, ByteArray(4)) }
        val result = Ps3IsoJobs.extract(image, Neighbours.None, DiskFolder(temporary.newFolder()), false, Operation())
        assertEquals("82 files were extracted. The image is encrypted, so the game files cannot be used until the image is decrypted.", result.message)
        assertTrue(result.isWarning)
        assertEquals("! The image is encrypted. Decrypt it first, then change the firmware version.", attempt { Ps3IsoJobs.patch(image, Neighbours.None, "4.21", Operation()).message })
        assertEquals("No key was found for BLES01234. Enter it, or choose the .dkey file that belongs to this disc.", Ps3IsoJobs.findKey(image, Neighbours(folder)).second)
        temporary.root.with("original.dkey", "00112233445566778899AABBCCDDEEFF".toByteArray())
        val (key, text) = Ps3IsoJobs.findKey(image, Neighbours(folder))
        assertEquals("00112233445566778899AABBCCDDEEFF", key?.key)
        assertEquals("Found in ${File(temporary.root, "original.dkey").path}.", text)
    }

    @Test
    fun `joins parts and needs to know their folder`() {
        val image = createGame().file.readBytes()
        val parts = temporary.newFolder("parts")
        parts.with("Game.iso.0", image.copyOf(100_000))
        parts.with("Game.iso.1", image.copyOfRange(100_000, image.size))
        val first = DiskFile(File(parts, "Game.iso.0"))
        val near = Neighbours(DiskFolder(parts))
        assertEquals("BLES01234", Ps3IsoJobs.readGame(first, near).titleId)
        val result = Ps3IsoJobs.join(first, near, folder, SplitFiles.joinedName(first.name), Operation())
        assertEquals("The parts were joined.", result.message)
        assertEquals(Samples.sha1(image), Samples.sha1((result.files.single() as DiskFile).open()))
        // The two files can also be chosen together.
        val second = DiskFile(File(parts, "Game.iso.1"))
        assertEquals("BLES01234", Ps3IsoJobs.readGame(second, Neighbours(files = listOf(second, first))).titleId)

        val missing = assertThrows(MissingFilesException::class.java) { Ps3IsoJobs.readGame(first) }
        assertEquals("The app cannot see the files next to Game.iso.0. Choose its folder, or choose all files that belong together.", missing.message)
        assertEquals(listOf("Game.iso.1"), missing.names)
        assertEquals(listOf("Game.iso.0"), assertThrows(MissingFilesException::class.java) { Ps3IsoJobs.readGame(second) }.names)
        assertEquals("! The new files would have the same names as the source files. Choose another name or folder.", attempt { SplitFiles.join(first, near, DiskFolder(parts), "game.iso.1", Operation()).name })
        assertEquals("${"Game.iso.0"} is already in ${parts.path}. The parts will be written again.", Ps3IsoJobs.questionBeforeSplitting(DiskFolder(parts), "Game.iso"))
        assertNull(Ps3IsoJobs.questionBeforeSplitting(folder, "Game.iso"))
    }

    @Test
    fun `chooses the task for a file`() {
        val part = DiskFile(temporary.root.with("Game.iso.0", ByteArray(0)))
        val iso = DiskFile(temporary.root.with("Game.iso", ByteArray(0)))
        assertEquals(Ps3IsoTask.Create, Ps3IsoJobs.taskFor(folder, Ps3IsoTask.Patch))
        assertEquals(Ps3IsoTask.Join, Ps3IsoJobs.taskFor(part, Ps3IsoTask.Patch))
        assertEquals(Ps3IsoTask.Extract, Ps3IsoJobs.taskFor(iso, Ps3IsoTask.Create))
        assertEquals(Ps3IsoTask.Extract, Ps3IsoJobs.taskFor(iso, Ps3IsoTask.Join))
        assertEquals(Ps3IsoTask.Decrypt, Ps3IsoJobs.taskFor(iso, Ps3IsoTask.Decrypt))
        assertEquals("! This folder is not a disc game. Choose the folder that contains PS3_GAME.", attempt { Ps3IsoJobs.readGame(folder).title })
        assertEquals("! Game.iso is not a readable disc image. It has no ISO 9660 file system.", attempt { Ps3IsoJobs.readGame(iso).title })
        assertEquals("! This is not a PS3 disc image.", attempt { Ps3IsoJobs.readGame(DiskFile(temporary.root.with("ps1.iso", Samples.resource("ps1.iso.gz")))).title })
    }

    @Test
    fun `leaves nothing behind when it is cancelled`() {
        val game = Ps3Samples.writeGame("game", temporary.newFolder("game"))
        val target = temporary.newFolder("target")
        // Stops in the middle, when the third file is logged.
        var lines = 0
        lateinit var operation: Operation
        operation = Operation { if (++lines == 3) operation.cancel() }
        assertThrows(CancellationException::class.java) { Ps3IsoJobs.create(game, DiskFolder(target), "Game.iso", false, operation) }
        assertEquals(0, target.list()!!.size)
        assertThrows(CancellationException::class.java) { Ps3IsoJobs.patch(createGame(), Neighbours.None, "4.21", Operation().apply { cancel() }) }
    }

    @Test
    fun `refuses folders without a title ID and names that are too long`() {
        val game = temporary.newFolder("game")
        assertEquals(
            "! ${game.path} is not a disc game. Choose the folder that contains PS3_GAME with the file PARAM.SFO.",
            attempt { Ps3IsoJobs.create(DiskFolder(game), folder, "x.iso", false, Operation()).message },
        )
        game.with("PS3_GAME/PARAM.SFO", Samples.resource("ps3/PARAM.SFO"))
        val name = "n".repeat(110)
        game.with("PS3_GAME/$name", ByteArray(1))
        assertEquals("! The name $name is too long for a disc image. At most about 100 characters are possible.", attempt { Ps3IsoJobs.create(DiskFolder(game), folder, "x.iso", false, Operation()).message })
    }

    private fun createGame(): DiskFile = Ps3IsoBuilder.create(Ps3Samples.writeGame("game", temporary.newFolder()), folder, "original.iso", false, Operation()).single() as DiskFile
}
