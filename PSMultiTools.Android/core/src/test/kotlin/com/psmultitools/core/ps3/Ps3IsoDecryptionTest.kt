package com.psmultitools.core.ps3

import com.psmultitools.core.discs.Neighbours
import com.psmultitools.core.discs.Samples
import com.psmultitools.core.discs.Samples.attempt
import com.psmultitools.core.discs.Samples.with
import com.psmultitools.core.io.DiskFile
import com.psmultitools.core.io.DiskFolder
import com.psmultitools.core.io.Operation
import com.psmultitools.core.io.parseHex
import com.psmultitools.core.io.putI32be
import java.io.File
import javax.crypto.Cipher
import javax.crypto.spec.IvParameterSpec
import javax.crypto.spec.SecretKeySpec
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder

class Ps3IsoDecryptionTest {
    @get:Rule
    val temporary = TemporaryFolder()

    private val expected = Samples.expected("ps3keys.txt")
    private val key = "00112233445566778899AABBCCDDEEFF"
    private val folder get() = DiskFolder(temporary.root)

    /** An image with the regions of a disc. The desktop program has made the same one, and ps3dec decrypts it. */
    private val plain by lazy {
        val game = Ps3Samples.writeGame("game", temporary.newFolder())
        val image = (Ps3IsoBuilder.create(game, folder, "game.iso", false, Operation()).single() as DiskFile).file.readBytes()
        image.fill(0, 0, 0x840)
        "PlayStation3".toByteArray().copyInto(image, 2048)
        image.putI32be(0, regions.size)
        regions.forEachIndexed { i, region ->
            image.putI32be(8 + i * 8, region.first)
            image.putI32be(12 + i * 8, region.last)
        }
        image
    }

    private val regions = expected.getValue("regions").split(',').map { it.substringBefore('-').toInt()..it.substringAfter('-').toInt() }

    private fun encrypt(image: ByteArray): ByteArray {
        val result = image.copyOf()
        for (sector in 0 until image.size / 2048) {
            if (regions.any { sector in it }) continue
            val cipher = Cipher.getInstance("AES/CBC/NoPadding")
            cipher.init(Cipher.ENCRYPT_MODE, SecretKeySpec(parseHex(key)!!, "AES"), IvParameterSpec(ByteArray(16).also { it.putI32be(12, sector) }))
            cipher.doFinal(image, sector * 2048, 2048, result, sector * 2048)
        }
        return result
    }

    @Test
    fun `decrypts an image`() {
        val encrypted = encrypt(plain)
        assertEquals(expected["encrypted"], Ps3Samples.masked(encrypted))
        assertEquals(expected["plain"], Ps3Samples.masked(plain))
        val iso = DiskFile(temporary.root.with("Game.iso", encrypted))
        assertEquals(expected["check"], Ps3IsoDecryption.check(iso))
        assertEquals(true, Ps3IsoDecryption.isRightKey(iso, Neighbours.None, key))
        val result = Ps3IsoDecryption.decrypt(iso, Neighbours.None, key.lowercase(), folder, Ps3IsoDecryption.suggestName(iso.name), Operation()) as DiskFile
        assertEquals("Game_decrypted.iso", result.name)
        assertArrayEquals(plain, result.file.readBytes())
    }

    @Test
    fun `decrypts split images and leaves empty sectors alone`() {
        val encrypted = encrypt(plain)
        val wanted = plain.copyOf()
        // Sectors that were never written, in the middle of an encrypted region.
        for (data in listOf(encrypted, wanted)) data.fill(0, 170 * 2048, 172 * 2048)
        val parts = temporary.newFolder("parts")
        parts.with("Game.iso.0", encrypted.copyOf(200_001))
        parts.with("Game.iso.1", encrypted.copyOfRange(200_001, encrypted.size))
        val first = DiskFile(File(parts, "Game.iso.0"))
        val result = Ps3IsoDecryption.decrypt(first, Neighbours(DiskFolder(parts)), key, folder, "result.iso", Operation()) as DiskFile
        assertArrayEquals(wanted, result.file.readBytes())
    }

    @Test
    fun `refuses wrong keys and images`() {
        val iso = DiskFile(temporary.root.with("Game.iso", encrypt(plain)))
        fun decrypt(file: DiskFile, key: String, name: String = "x.iso") = attempt { Ps3IsoDecryption.decrypt(file, Neighbours.None, key, folder, name, Operation()).name }
        assertEquals("! The key does not belong to this image. The game files are still not readable after decrypting them.", decrypt(iso, "1".repeat(32)))
        assertEquals("! This is not a disc key. A key has 32 characters from 0 to 9 and A to F.", decrypt(iso, "1".repeat(31)))
        assertEquals("! The new files would have the same names as the source files. Choose another name or folder.", decrypt(iso, key, "game.ISO"))
        assertEquals(expected["checkplain"], decrypt(DiskFile(temporary.root.with("plain.iso", plain)), key))
        assertEquals(expected["checkcut"], decrypt(DiskFile(temporary.root.with("cut.iso", iso.file.readBytes().copyOf(plain.size - 2048))), key))
        assertEquals(expected["checkother"], decrypt(DiskFile(temporary.root.with("other.iso", Samples.resource("ps1.iso.gz"))), key))
        val noTable = iso.file.readBytes().also { it.fill(0, 0, 4) }
        assertEquals("! The image has no list of encrypted regions. It is not a complete copy of a PS3 disc.", decrypt(DiskFile(temporary.root.with("none.iso", noTable)), key))
        assertEquals(false, temporary.root.list()!!.any { it.startsWith("x.iso") || it.endsWith(".part") })
        assertEquals(expected["names"], listOf("Game.iso", "Game.v1.ISO", "Game").joinToString("|") { Ps3IsoDecryption.suggestName(it) })
    }
}
