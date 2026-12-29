package com.psmultitools.core.packages

import com.psmultitools.core.io.toHex
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test
import java.security.MessageDigest
import java.util.zip.CRC32C

/** Android 8 has neither SHA-3 nor CRC-32C, so both are written out. The classes of the PC show whether they are right. */
class ChecksumsTest {
    @Test
    fun `calculates SHA3-256 like Java`() {
        val data = TestData.noise(3, 3000)
        // A block has 136 bytes, so its borders are the interesting places.
        for (size in (0..300) + listOf(407, 408, 409, 1000, 3000)) {
            assertEquals("$size", MessageDigest.getInstance("SHA3-256").digest(data.copyOf(size)).toHex(), Sha3.hash(data, 0, size).toHex())
        }
        val expected = MessageDigest.getInstance("SHA3-256").digest(data.copyOfRange(7, 2900)).toHex()
        assertEquals(expected, Sha3.hash(data.copyOfRange(7, 100), data.copyOfRange(100, 101), ByteArray(0), data.copyOfRange(101, 2900)).toHex())
        val hash = Sha3()
        for (at in 7 until 2900 step 11) hash.update(data, at, minOf(11, 2900 - at))
        assertEquals(expected, hash.digest().toHex())
    }

    @Test
    fun `calculates CRC-32C like Java`() {
        val data = TestData.noise(4, 70_000)
        for ((start, count) in (0..40).map { it to 40 - it } + listOf(0 to 70_000, 1 to 65_536, 3 to 64_001, 70_000 to 0)) {
            val expected = CRC32C().apply { update(data, start, count) }.value.toInt()
            assertEquals("$start $count", expected, Crc32C.of(data, start, count))
        }
    }

    @Test
    fun `is fast enough for large packages`() {
        val data = TestData.noise(5, 16 shl 20)
        fun speed(name: String, block: () -> Unit): Double {
            block()
            val start = System.nanoTime()
            block()
            return (16 / ((System.nanoTime() - start) / 1e9)).also { println("$name: ${it.toInt()} MB/s") }
        }
        assertTrue(speed("SHA3-256") { check(Sha3.hash(data, 0, data.size).size == Sha3.SIZE) } > 20)
        assertTrue(speed("CRC-32C") { check(Crc32C.of(data, 0, data.size) != 0) } > 100)
    }
}
