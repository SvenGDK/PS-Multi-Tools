package com.psmultitools.core.media

import com.psmultitools.core.OutcomeState
import com.psmultitools.core.formats.BpsPatch
import com.psmultitools.core.io.DiskFolder
import com.psmultitools.core.io.MemorySource
import com.psmultitools.core.io.Operation
import com.psmultitools.core.io.putI32le
import com.psmultitools.core.io.write
import com.psmultitools.core.packages.Ps5ExecutableKind
import com.psmultitools.core.packages.Ps5Executables
import com.psmultitools.core.ps5.Backport
import com.psmultitools.core.ps5.FakeSigner
import com.psmultitools.core.ps5.LibraryPatcher
import com.psmultitools.core.ps5.Ps5Sdk
import com.psmultitools.core.ps5.Ps5SdkChange
import com.psmultitools.core.ps5.Ps5SdkPatch
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertThrows
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import java.io.ByteArrayOutputStream
import java.util.concurrent.CancellationException

/** The programs, patches and hashes were made by the desktop version. */
class PatchTest {
    @get:Rule
    val temporary = TemporaryFolder()

    private val original = resource("original.prx")
    private val changed = resource("changed.prx")
    private val patch = resource("changed.bps")
    private val hashes = table("patches.txt").associate { it[0] to it.drop(1) }

    @Test
    fun `creates and applies the same patches as the desktop version`() {
        assertArrayEquals(patch, BpsPatch.create(original, changed, "made by the desktop version"))
        val file = BpsPatch.parse(patch)
        assertEquals("made by the desktop version", file.metadata)
        assertEquals(5000, file.sourceSize)
        assertArrayEquals(changed, file.apply(original))
        for ((source, target) in listOf(ByteArray(0) to original, original to ByteArray(0), original to original, ByteArray(3) to ByteArray(100_000))) {
            assertArrayEquals(target, BpsPatch.parse(BpsPatch.create(source, target)).apply(source))
        }
    }

    @Test
    fun `applies patches of other tools to files`() {
        val folder = DiskFolder(temporary.root)
        val source = folder.write("a.prx", original)
        val file = BpsPatch.open(folder.write("a.bps", resource("random.bps")))
        assertEquals("<note>ä</note>", file.metadata)
        val result = folder.create("b.prx").use { output ->
            source.open().use { file.apply(it, output.target, Operation()) }
            output.commit()
        }
        assertEquals(120_000, result.size)
        assertEquals(hashes.getValue("random.bps")[0], shortHash(result.bytes()))
    }

    @Test
    fun `tells which file a patch needs`() {
        val file = BpsPatch.parse(patch)
        val needed = "Needed: 5,000 bytes with CRC-32 ${BpsPatch.crcText(file.sourceCrc)}."
        val used = "Chosen: ${"%,d".format(changed.size)} bytes with CRC-32 ${BpsPatch.crcText(file.targetCrc)}."
        assertEquals("The patch is made for another file. It is already patched. $needed $used", errorOf { file.apply(changed) })
        assertEquals("The patch is made for another file. $needed Chosen: 1 byte with CRC-32 D202EF8D.", errorOf { file.apply(ByteArray(1)) })
        assertTrue(file.fits(MemorySource(original)))
        assertFalse(file.fits(MemorySource(changed)))
        assertEquals("a file with 5,000 bytes and CRC-32 ${BpsPatch.crcText(file.sourceCrc)}", LibraryPatcher.describe(MemoryFile("a.bps", patch)))
    }

    /** Gives a changed patch its right checksum again, so the damage gets to the parts behind the check. */
    private fun withChecksum(data: ByteArray): ByteArray = data.also { if (it.size >= 4) it.putI32le(it.size - 4, com.psmultitools.core.io.crc32(it, 0, it.size - 4).toInt()) }

    @Test
    fun `answers damaged patches with an error`() {
        assertEquals("This is not a BPS patch.", errorOf { BpsPatch.parse(ByteArray(50)) })
        assertEquals("The patch file is damaged. Its checksum is wrong.", errorOf { BpsPatch.parse(patch.clone().also { it[30] = 0 }) })
        for (name in listOf("changed.bps", "random.bps")) checkDamaged(resource(name), 1500) { BpsPatch.parse(withChecksum(it)).apply(original) }
    }

    @Test
    fun `patches a library and keeps the original`() {
        val folder = MemoryFolder()
        val library = MemoryFile("lib.prx", original)
        val log = ArrayList<String>()
        val result = LibraryPatcher.applyPatch(library, MemoryFile("a.bps", patch), folder, true, Operation(log::add))
        assertEquals("lib.prx was patched.", result.message)
        assertArrayEquals(changed, folder.file("lib.prx").data)
        assertArrayEquals(original, folder.file("lib.prx_unpatched.bak").data)
        assertTrue(log[0].startsWith("Patch for CRC-32 "))
        // The library itself is replaced in its own folder. The first original stays.
        folder.file("lib.prx_unpatched.bak").data = ByteArray(1)
        folder.put("lib.prx", original)
        LibraryPatcher.applyPatch(folder.file("lib.prx"), MemoryFile("a.bps", patch), folder, true, Operation(log::add))
        assertArrayEquals(changed, folder.file("lib.prx").data)
        assertEquals(1, folder.file("lib.prx_unpatched.bak").data.size)
        assertEquals("lib.prx_unpatched.bak already exists and is kept.", log.last())

        val signed = MemoryFile("a.sprx", byteArrayOf(0x54, 0x14, 0xF5.toByte(), 0xEE.toByte(), 1))
        assertEquals("a.sprx is signed. Only decrypted libraries can be patched.", errorOf { LibraryPatcher.applyPatch(signed, MemoryFile("a.bps", patch), folder, true, Operation()) })
        val created = LibraryPatcher.createPatch(library, MemoryFile("new.prx", changed), folder, "new.bps", Operation())
        assertTrue(created.message, created.message.startsWith("The patch was saved ("))
        assertArrayEquals(changed, BpsPatch.open(folder.file("new.bps")).apply(original))
    }

    @Test
    fun `names new patches`() {
        for ((name, wanted) in listOf("" to "libc.bps", "  " to "libc.bps", ".bps" to "libc.bps", "fix" to "fix.bps", " fix.bps " to "fix.bps", "a/b" to "a-b.bps")) {
            assertEquals(wanted, LibraryPatcher.patchName(name, "libc.prx"))
        }
    }

    @Test
    fun `changes the import of libc`() {
        val missing = "4h6F1LLbTiw#A#B".toByteArray()
        val replacement = "IWIBBdTHit4#A#B".toByteArray()
        // The second place goes over the end of a block that is read at once.
        val library = ByteArray(300_000)
        for (place in intArrayOf(100, 115, (1 shl 18) - 7)) missing.copyInto(library, place)
        val folder = MemoryFolder()
        val log = ArrayList<String>()
        assertEquals("libc was patched.", LibraryPatcher.applyLibcPatch(MemoryFile("libc.prx", library), folder, false, Operation(log::add)).message)
        assertEquals("3 places changed.", log[0])
        for (place in intArrayOf(100, 115, (1 shl 18) - 7)) replacement.copyInto(library, place)
        assertArrayEquals(library, folder.file("libc.prx").data)
        assertEquals(1, folder.entries.size)
        assertEquals("This library is already patched.", errorOf { LibraryPatcher.applyLibcPatch(folder.file("libc.prx"), folder, true, Operation()) })
        assertEquals(
            "This library does not contain the function that the patch changes. Choose the libc.prx of the game.",
            errorOf { LibraryPatcher.applyLibcPatch(MemoryFile("libc.prx", ByteArray(20)), folder, true, Operation()) },
        )
        assertEquals(1, folder.entries.size)
    }

    @Test
    fun `changes SDK versions like the desktop version`() {
        for (name in listOf("program.elf", "library.prx")) {
            val file = MemoryFile(name, resource(name))
            val result = Ps5SdkPatch.apply(file, Ps5Sdk.default)
            assertEquals(Ps5SdkChange.Changed, result.change)
            assertEquals(hashes.getValue(name)[1], shortHash(file.data))
            assertEquals(Ps5SdkChange.Same, Ps5SdkPatch.apply(file, Ps5Sdk.default).change)
        }
        assertEquals(0x09000040, Ps5SdkPatch.apply(MemoryFile("a", resource("program.elf")), Ps5Sdk.default).oldPs5)
        assertEquals(Ps5SdkChange.NoVersion, Ps5SdkPatch.apply(MemoryFile("a", ByteArray(5)), Ps5Sdk.default).change)
        assertEquals("PS5 SDK 07000038, PS4 SDK 10590001", Ps5Sdk.default.detail)
        checkDamaged(resource("program.elf"), 600) { Ps5SdkPatch.apply(MemoryFile("a", it), Ps5Sdk.default) }
    }

    @Test
    fun `signs programs like the desktop version`() {
        for (name in listOf("program.elf", "library.prx")) {
            val folder = MemoryFolder()
            val signed = FakeSigner.sign(MemoryFile(name, resource(name)), folder, "signed.bin", Operation())
            assertEquals(hashes.getValue(name)[0], shortHash(signed.bytes()))
            assertEquals(Ps5ExecutableKind.Signed, Ps5Executables.identify(signed))
            assertTrue(Ps5Executables.canStart(signed))
        }
        assertEquals("This is not an ELF file.", errorOf { FakeSigner.sign(MemorySource(ByteArray(99)), ByteArrayOutputStream(), Operation()) })
        checkDamaged(resource("program.elf"), 600) { FakeSigner.sign(MemorySource(it), ByteArrayOutputStream(), Operation()) }
    }

    /** A game with a decrypted program, a library that has a patch, and a signed one. */
    private fun game(): Pair<MemoryFolder, Map<String, BpsPatch>> {
        val game = MemoryFolder("game")
        game.put("eboot.bin", resource("program.elf"))
        game.put("data.bin", ByteArray(100))
        val modules = game.folder("sce_module") as MemoryFolder
        val library = resource("library.prx")
        modules.put("libSceAgc.prx", library)
        modules.put("signed.sprx", byteArrayOf(0x4F, 0x15, 0x3D, 0x1D))
        modules.put("broken.prx", library.clone().also { it[0x39] = 0x7F })
        val patched = library.clone().also { it[0x1000] = 77 }
        return game to mapOf("libSceAgc" to BpsPatch.parse(BpsPatch.create(library, patched)))
    }

    @Test
    fun `lowers the SDK version of a game and patches its libraries`() {
        val (game, patches) = game()
        val library = resource("library.prx")
        val log = ArrayList<String>()
        val result = Backport.run(game, Ps5Sdk.default, true, patches, Operation(log::add))
        assertEquals("2 programs were changed for 7.xx. 1 library was saved in fakelib. 1 program could not be changed. See the log.", result.message)
        assertEquals(OutcomeState.Warning, result.state)
        assertEquals(
            listOf(
                "fakelib/libSceAgc.prx was patched and signed.",
                "eboot.bin: PS5 SDK 0x09000040 to 0x07000038, PS4 SDK 0x11590001 to 0x10590001",
                "sce_module/broken.prx: broken.prx is damaged. Its list of segments is outside of the file.",
                "sce_module/libSceAgc.prx: PS5 SDK 0x08000041 to 0x07000038, PS4 SDK 0x11090001 to 0x10590001",
                "sce_module/signed.sprx is signed and was left out.",
            ),
            log,
        )
        assertEquals(hashes.getValue("program.elf")[1], shortHash(game.file("eboot.bin").data))
        assertArrayEquals(resource("program.elf"), game.file("eboot.bin.bak").data)
        assertArrayEquals(library, game.file("sce_module/libSceAgc.prx.bak").data)
        val expected = ByteArrayOutputStream().also { FakeSigner.sign(MemorySource(library.clone().also { data -> data[0x1000] = 77 }), it, Operation()) }.toByteArray()
        assertArrayEquals(expected, game.file("fakelib/libSceAgc.prx").data)

        // The second run takes the unchanged library from the backup and does not touch "fakelib" as program.
        log.clear()
        assertEquals("0 programs were changed for 7.xx. 1 library was saved in fakelib. 1 program could not be changed. See the log.", Backport.run(game, Ps5Sdk.default, true, patches, Operation(log::add)).message)
        assertEquals("eboot.bin already has this SDK version.", log[1])
        assertEquals(5, log.size)
    }

    @Test
    fun `explains why libraries were not patched`() {
        val (game, _) = game()
        val log = ArrayList<String>()
        val other = BpsPatch.parse(patch)
        Backport.run(game, Ps5Sdk.all[5], false, mapOf("LIBSCEAGC" to other), Operation(log::add))
        assertEquals("libSceAgc.prx is not the version the patch is made for (CRC-32 ${BpsPatch.crcText(other.sourceCrc)}). It was left out.", log[0])
        assertNull(game.entries["fakelib"])
        assertNull(game.entries["eboot.bin.bak"])
        log.clear()
        Backport.run(game, Ps5Sdk.all[5], false, mapOf("b" to other, "a" to other), Operation(log::add))
        assertEquals("The folder has none of the libraries that need a patch: a, b", log[0])

        val signed = MemoryFolder().also { it.put("a.sprx", byteArrayOf(0x4F, 0x15, 0x3D, 0x1D)) }
        assertEquals("All programs are signed. Decrypt them on the console first.", Backport.run(signed, Ps5Sdk.default, true, emptyMap(), Operation()).message)
        assertEquals("There are no programs or libraries in this folder.", errorOf { Backport.run(MemoryFolder(), Ps5Sdk.default, true, emptyMap(), Operation()) })
    }

    @Test
    fun `has patches for two firmwares`() {
        assertEquals(7, Backport.patches(Ps5Sdk.all.first { it.firmware == 6 }).size)
        assertEquals(5, Backport.patches(Ps5Sdk.all.first { it.firmware == 7 }).size)
        assertEquals(listOf("6.xx", "7.xx"), Ps5Sdk.all.filter { Backport.hasPatches(it) }.map { it.label })
        assertTrue(Backport.patches(Ps5Sdk.all[4]).isEmpty())
    }

    @Test
    fun `stops when the job is cancelled`() {
        val operation = Operation()
        operation.cancel()
        val folder = MemoryFolder()
        assertThrows(CancellationException::class.java) { LibraryPatcher.applyPatch(MemoryFile("a", original), MemoryFile("b", patch), folder, true, operation) }
        assertThrows(CancellationException::class.java) { LibraryPatcher.createPatch(MemoryFile("a", original), MemoryFile("b", changed), folder, "c", operation) }
        assertThrows(CancellationException::class.java) { FakeSigner.sign(MemoryFile("a", resource("program.elf")), folder, "d", operation) }
        assertThrows(CancellationException::class.java) { Backport.run(game().first, Ps5Sdk.default, true, emptyMap(), operation) }
        assertTrue(folder.entries.isEmpty())
    }
}
