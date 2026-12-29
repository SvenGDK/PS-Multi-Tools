package com.psmultitools.core.extract

import com.psmultitools.core.io.i32le
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test
import java.security.MessageDigest
import java.util.zip.GZIPInputStream

class KrakenDecoderTest {
    private val decoder = KrakenDecoder()

    /** The blocks lie between some bytes that must not change. */
    private val target = ByteArray(KrakenDecoder.BLOCK_SIZE + 2 * MARGIN)

    /** Blocks that the C# program packed in all forms of the format, with the first bytes of their checksum. Behind each of them are damaged forms of it. */
    private class Blocks {
        private val data = GZIPInputStream(TestPackages.resource("kraken-blocks.gz").inputStream()).use { it.readBytes() }
        private var at = 0

        fun number(): Int = data.i32le(at).also { at += 4 }
        fun byte(): Byte = data[at++]
        fun bytes(count: Int): ByteArray = data.copyOfRange(at, at + count).also { at += count }
    }

    private fun decode(packed: ByteArray, packedSize: Int, firstSize: Int, flags: Int, size: Int): Pair<KrakenResult, ByteArray> {
        packed.copyInto(decoder.packed)
        target.fill(0x55)
        val result = decoder.decode(packedSize, firstSize, flags, target, MARGIN, size)
        assertTrue((0 until MARGIN).all { target[it] == 0x55.toByte() && target[MARGIN + size + it] == 0x55.toByte() })
        return result to MessageDigest.getInstance("SHA-256").apply { update(target, MARGIN, size) }.digest().copyOf(8)
    }

    @Test
    fun `decompresses good and damaged blocks like the C# program`() {
        val blocks = Blocks()
        val count = blocks.number()
        var good = 0
        var damaged = 0
        repeat(count) { number ->
            val packedSize = blocks.number()
            val firstSize = blocks.number()
            val flags = blocks.number()
            val size = blocks.number()
            val expected = blocks.bytes(8)
            val packed = blocks.bytes(packedSize)
            val kinds = blocks.number() to blocks.number()
            val (result, hash) = decode(packed, packedSize, firstSize, flags, size)
            assertEquals("block $number", KrakenResult.Success, result)
            assertArrayEquals("block $number", expected, hash)

            // Old packages do not have the flags.
            val first = if (size > KrakenDecoder.HALF_SIZE) firstSize else packedSize
            assertEquals("block $number", kinds.first, decoder.findFlags(0, first, minOf(size, KrakenDecoder.HALF_SIZE), isFirst = true))
            if (first < packedSize) assertEquals("block $number", kinds.second, decoder.findFlags(first, packedSize, size - KrakenDecoder.HALF_SIZE, isFirst = false))

            repeat(blocks.number()) { variant ->
                val changed = packed.copyOf()
                repeat(blocks.number()) { changed[blocks.number()] = blocks.byte() }
                val end = blocks.number()
                val (damagedResult, damagedHash) = decode(changed, end, blocks.number(), blocks.number(), blocks.number())
                val status = KrakenResult.entries[blocks.number()]
                val wanted = blocks.bytes(8)
                assertEquals("block $number, form $variant", status, damagedResult)
                if (status == KrakenResult.Success) assertArrayEquals("block $number, form $variant", wanted, damagedHash) else damaged++
            }
            good++
        }
        assertEquals(72, good)
        assertEquals(465, damaged)
    }

    @Test
    fun `refuses sizes that no block has`() {
        val sizes = listOf(0 to 1, 1 to 0, -1 to 1, 5 to 0x40001, 0x40001 to 0x40000, 5 to -1)
        for ((packedSize, size) in sizes) assertEquals("$packedSize $size", KrakenResult.Malformed, decoder.decode(packedSize, 3, 2, target, 0, size))
        // The first half cannot be empty or larger than both together.
        for (firstSize in listOf(0, -5, 101)) assertEquals("$firstSize", KrakenResult.Malformed, decoder.decode(100, firstSize, 0x22, target, 0, 0x30000))
        assertEquals(KrakenResult.Success, decoder.decode(0, 0, 0, target, 0, 0))
    }

    @Test
    fun `brings the bytes of all patterns back into their order`() {
        val expected = listOf(
            "f3d6db1abb482da5", "55aba0dcd7e4df82", "6ac7ee8bc71e746d", "1e014189789cc175", "77223c85c007076a", "0c1b083ef2c2645e",
            "4e00cdab32afec59", "8803f21e34684842", "54286eefb2458411", "ce216d70d5b6664d", "662bcaee67ce46b6", "785c010f09933685",
        )
        for ((i, hash) in expected.withIndex()) {
            val digest = MessageDigest.getInstance("SHA-256")
            for (size in listOf(0x40000, 0x10000 + 1003, 77)) {
                ByteOrders.restore(TestPackages.random(size), size, i + 1, target, MARGIN)
                digest.update(target, MARGIN, size)
            }
            assertEquals("pattern ${i + 1}", hash, digest.digest().joinToString("") { "%02x".format(it) }.take(16))
        }
        assertTrue(ByteOrders.isKnown(0) && ByteOrders.isKnown(12) && !ByteOrders.isKnown(13) && !ByteOrders.isKnown(-1))
        val data = TestPackages.random(100)
        ByteOrders.restore(data, 100, 0, target, 3)
        assertArrayEquals(data, target.copyOfRange(3, 103))
    }

    private companion object {
        const val MARGIN = 32
    }
}
