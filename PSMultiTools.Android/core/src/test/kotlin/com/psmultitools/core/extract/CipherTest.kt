package com.psmultitools.core.extract

import com.psmultitools.core.io.AesXts
import com.psmultitools.core.io.MemorySource
import com.psmultitools.core.io.readFully
import com.psmultitools.core.io.toHex
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test
import java.security.MessageDigest
import java.util.Random

class CipherTest {
    private val dataKey = TestPackages.random(16, 800)
    private val tweakKey = TestPackages.random(16, 1600)

    @Test
    fun `calculates SHA3 like the system`() {
        assertEquals("A7FFC6F8BF1ED76651C14756A061D662F580FF4DE43B49FA82D80A4B80F8434A", Sha3.of(ByteArray(0)).toHex())
        assertEquals("3A985DA74FE225B2045C172D6BD390BD855F086E3E9D525B46BFE24511431532", Sha3.of("ab".toByteArray(), "c".toByteArray()).toHex())
        val data = TestPackages.random(70_000)
        val hasher = Sha3()
        val result = ByteArray(Sha3.SIZE)
        for (count in (0..300) + listOf(65_536, 69_990)) {
            hasher.hash(data, 7, count, result)
            assertEquals("$count bytes", MessageDigest.getInstance("SHA3-256").apply { update(data, 7, count) }.digest().toHex(), result.toHex())
        }
    }

    @Test
    fun `decrypts sectors like the shared cipher`() {
        val plain = TestPackages.random(0x60000)
        val shared = AesXts(dataKey, tweakKey, decrypt = false)
        val cipher = SectorCipher(dataKey, tweakKey)
        for (size in listOf(0x1000, 0x10000)) {
            val first = 0x800000000005L
            val data = plain.copyOf()
            for (at in data.indices step size) shared.process(first + at / size, data, at, size)
            val input = ByteArray(5) + data
            val output = ByteArray(plain.size + 3)
            cipher.decrypt(first, size, input, 5, plain.size, output, 3)
            assertArrayEquals("$size", plain, output.copyOfRange(3, output.size))
        }
    }

    @Test
    fun `reads parts of an encrypted image`() {
        // The image ends inside of a sector. The missing bytes count as zeros, so the last sector is only right up to there.
        val plain = TestPackages.random(1_500_000)
        val shared = AesXts(dataKey, tweakKey, decrypt = false)
        val stored = plain.copyOf(1_503_232)
        for (sector in 16 until stored.size / 0x1000) shared.process(sector.toLong(), stored, sector * 0x1000, 0x1000)
        val image = EncryptedImage(MemorySource(stored), dataKey, tweakKey, 16)
        val random = Random(5)
        val buffer = ByteArray(1_200_000)
        repeat(300) {
            val position = random.nextInt(plain.size)
            val count = minOf(plain.size - position, if (it % 10 == 0) random.nextInt(1_100_000) else random.nextInt(20_000))
            image.readFully(position.toLong(), buffer, 9, count)
            assertArrayEquals(plain.copyOfRange(position, position + count), buffer.copyOfRange(9, 9 + count))
        }
        assertEquals(-1, image.read(stored.size.toLong(), buffer, 0, 10))
    }

    @Test
    fun `knows the names of entries like the C# libraries`() {
        fun hash(name: (Long) -> String?) = TestPackages.hash((0L..0xFFFF).mapNotNull { id -> name(id)?.let { "${id.toString(16)} $it\n" } }.joinToString("").toByteArray())
        assertEquals("5d9fa94b94bfb4131c1cae13d0b3564acbea36fc7c0e8772c1557dbdfe1ad56d", hash(EntryNames::ofPs4))
        assertEquals("83f1c05317b82c66d7337c05a81f4c3b2ebb915df808600d55fba6f8dc9c85c4", hash(EntryNames::ofPs5))
        assertNull(EntryNames.ofPs4(0xFFFFFFFF))
    }
}
