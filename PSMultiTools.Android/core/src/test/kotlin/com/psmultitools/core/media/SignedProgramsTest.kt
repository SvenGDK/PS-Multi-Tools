package com.psmultitools.core.media

import com.psmultitools.core.OutcomeState
import com.psmultitools.core.io.MemorySource
import com.psmultitools.core.io.Operation
import com.psmultitools.core.packages.Ps5ExecutableKind
import com.psmultitools.core.packages.Ps5Executables
import com.psmultitools.core.ps5.FakeSigner
import com.psmultitools.core.ps5.SignedPrograms
import kotlinx.coroutines.CancellationException
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertThrows
import org.junit.Assert.assertTrue
import org.junit.Test
import java.io.ByteArrayOutputStream

class SignedProgramsTest {
    private val program = resource("program.elf")
    private val library = resource("library.prx")
    private val signed = byteArrayOf(0x4F, 0x15, 0x3D, 0x1D)

    private fun signatureOf(data: ByteArray): ByteArray = ByteArrayOutputStream().also { FakeSigner.sign(MemorySource(data), it, Operation()) }.toByteArray()

    private fun game(): MemoryFolder = MemoryFolder("game").apply {
        put("eboot.bin", program)
        put("data.bin", ByteArray(100))
        (folder("sce_module") as MemoryFolder).apply {
            put("libc.prx", library)
            put("signed.sprx", signed)
        }
    }

    private fun countsOf(folder: MemoryFolder) = SignedPrograms.read(folder, Operation()).let { listOf(it.decrypted, it.signed, it.backups, it.older) }

    @Test
    fun `signs a game and brings the originals back`() {
        val game = game()
        assertEquals(listOf(2, 1, 0, 0), countsOf(game))
        val log = ArrayList<String>()
        val result = SignedPrograms.sign(game, true, false, Operation(log::add))
        assertEquals("2 programs were signed.", result.message)
        assertEquals(OutcomeState.Good, result.state)
        assertEquals(listOf("Signed eboot.bin", "Signed sce_module/libc.prx"), log)
        assertArrayEquals(signatureOf(program), game.file("eboot.bin").data)
        assertArrayEquals(program, game.file("eboot.bin.esbak").data)
        assertArrayEquals(library, game.file("sce_module/libc.prx.esbak").data)
        assertArrayEquals(signed, game.file("sce_module/signed.sprx").data)
        assertEquals(listOf(0, 3, 2, 0), countsOf(game))
        assertEquals(
            "There are no decrypted programs in this folder. Signed ones do not have to be signed again.",
            errorOf { SignedPrograms.sign(game, true, false, Operation()) },
        )

        assertEquals("2 programs were restored.", SignedPrograms.restore(game, Operation()).message)
        assertArrayEquals(program, game.file("eboot.bin").data)
        assertArrayEquals(library, game.file("sce_module/libc.prx").data)
        assertEquals(listOf(2, 1, 0, 0), countsOf(game))
        assertEquals("There are no backups (.esbak) in this folder.", errorOf { SignedPrograms.restore(game, Operation()) })
    }

    @Test
    fun `keeps or replaces older originals`() {
        for (replaces in listOf(false, true)) {
            val game = game()
            val old = byteArrayOf(1, 2, 3)
            game.put("eboot.bin.esbak", old)
            assertEquals(listOf(2, 1, 1, 1), countsOf(game))
            SignedPrograms.sign(game, true, replaces, Operation())
            assertArrayEquals(if (replaces) program else old, game.file("eboot.bin.esbak").data)
            assertEquals(Ps5ExecutableKind.Signed, Ps5Executables.identify(game.file("eboot.bin")))
        }
        val game = game()
        SignedPrograms.sign(game, false, false, Operation())
        assertEquals(listOf(0, 3, 0, 0), countsOf(game))
    }

    /** A file that only has the ending as its name is no original. The others have to come back all the same. */
    @Test
    fun `leaves out a file without a name`() {
        val game = game()
        (game.folder("sce_module") as MemoryFolder).put(".esbak", signed)
        (game.folder("x") as MemoryFolder).put("y.prx.esbak", library)
        assertEquals(listOf(2, 1, 1, 0), countsOf(game))
        assertEquals("1 program was restored.", SignedPrograms.restore(game, Operation()).message)
        assertArrayEquals(library, game.file("x/y.prx").data)
        assertArrayEquals(signed, game.file("sce_module/.esbak").data)
    }

    @Test
    fun `leaves a damaged program unchanged`() {
        val game = game()
        val broken = library.clone().also { it[0x39] = 0x7F }
        (game.folder("sce_module") as MemoryFolder).put("libc.prx", broken)
        val result = SignedPrograms.sign(game, true, false, Operation())
        assertEquals("1 program was signed. 1 program could not be signed and is unchanged. See the log.", result.message)
        assertEquals(OutcomeState.Warning, result.state)
        assertArrayEquals(broken, game.file("sce_module/libc.prx").data)
        assertEquals(setOf("libc.prx", "signed.sprx"), (game.folder("sce_module") as MemoryFolder).entries.keys)

        val onlyBroken = MemoryFolder().apply { put("a.prx", broken) }
        assertEquals(OutcomeState.Bad, SignedPrograms.sign(onlyBroken, true, false, Operation()).state)
    }

    @Test
    fun `stops when the user cancels`() {
        val game = game()
        val operation = Operation()
        operation.cancel()
        assertThrows(CancellationException::class.java) { SignedPrograms.sign(game, true, false, operation) }
        assertThrows(CancellationException::class.java) { SignedPrograms.restore(game.apply { put("eboot.bin.esbak", program) }, operation) }
        assertArrayEquals(program, game.file("eboot.bin").data)
        assertTrue(game.entries.keys.none { it.endsWith(".part") })
    }
}
