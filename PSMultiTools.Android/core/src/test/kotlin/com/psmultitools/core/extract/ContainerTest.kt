package com.psmultitools.core.extract

import com.psmultitools.core.io.MemorySource
import com.psmultitools.core.io.RandomSource
import com.psmultitools.core.io.UserException
import com.psmultitools.core.io.i64le
import com.psmultitools.core.io.putI32le
import com.psmultitools.core.io.putI64le
import com.psmultitools.core.io.readFully
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertThrows
import org.junit.Assert.assertTrue
import org.junit.Test
import java.io.EOFException
import java.util.Random
import java.util.zip.Deflater

class ContainerTest {
    private val works = Pool { KrakenWork() }

    private fun open(data: ByteArray) = KrakenImage.open(MemorySource(data), works)
    private fun RandomSource.all() = ByteArray(size.toInt()).also { readFully(0, it) }
    private fun messageOf(action: () -> Unit): String = assertThrows(DamagedImageException::class.java) { action() }.message!!

    /** Reads parts of all sizes and compares them. */
    private fun checkParts(expected: ByteArray, image: RandomSource) {
        val random = Random(3)
        val buffer = ByteArray(expected.size + 5)
        repeat(200) {
            val position = random.nextInt(expected.size)
            val count = minOf(expected.size - position, if (it % 4 == 0) random.nextInt(expected.size) else 1 + random.nextInt(3000))
            image.readFully(position.toLong(), buffer, 5, count)
            assertArrayEquals("$position $count", expected.copyOfRange(position, position + count), buffer.copyOfRange(5, 5 + count))
        }
        assertEquals(-1, image.read(expected.size.toLong(), buffer, 0, 1))
        assertThrows(EOFException::class.java) { image.read(-1, buffer, 0, 1) }
    }

    @Test
    fun `reads containers of version 2 and 3`() {
        for (version in 2..3) {
            val image = open(TestPackages.container(version))
            val data = image.all()
            assertEquals(TestPackages.list("container-$version").single(), "${TestPackages.hash(data)} ${data.size} data")
            checkParts(data, open(TestPackages.container(version)))
        }
    }

    @Test
    fun `restores the order of the bytes`() {
        val container = TestPackages.container(3)
        val plain = open(container).all()
        val table = tableOf(container)
        for (pattern in 1..12) {
            // The second block has the usual order.
            for (block in listOf(0, 2)) container.putI64le(table + block * 16, container.i64le(table + block * 16) and (15L shl 44).inv() or (pattern.toLong() shl 44))
            val expected = plain.copyOf()
            for (start in listOf(0, 0x80000)) ByteOrders.restore(plain.copyOfRange(start, minOf(start + 0x40000, plain.size)), minOf(0x40000, plain.size - start), pattern, expected, start)
            assertArrayEquals("pattern $pattern", expected, open(container).all())
            if (pattern == 6) checkParts(expected, open(container))
        }
        container.putI64le(table, container.i64le(table) or (15L shl 44))
        assertEquals("Block 0 in the table of the compression container is damaged.", messageOf { open(container) })
    }

    @Test
    fun `restores the order of stored blocks`() {
        // A container with one stored block of 1000 bytes, written by hand.
        val content = TestPackages.random(1000)
        val container = ByteArray(0x400 + 1000)
        container.putI32le(0, ZlibImage.MAGIC)
        container[4] = 3
        container[6] = 2
        container.putI32le(8, 0x40000)
        container.putI64le(0x18, 1000)
        container[0x48] = 3
        container.putI32le(0x4A, 0x100)
        container.putI32le(0x52, 32)
        container[0x58] = 7
        container.putI32le(0x5A, 0x400)
        container.putI64le(0x100, 5L shl 44)
        container.putI64le(0x110, 1000)
        container.putI64le(0x118, 1000)
        content.copyInto(container, 0x400)
        val expected = ByteArray(1000).also { ByteOrders.restore(content, 1000, 5, it, 0) }
        assertArrayEquals(expected, open(container).all())
        checkParts(expected, open(container))
    }

    @Test
    fun `tells what is wrong with a container`() {
        val good = TestPackages.container(3)
        val old = TestPackages.container(2)
        val table = tableOf(good)
        assertEquals("This is not a PFS compression container of version 2 or 3.", messageOf { open(good.copyOf().also { it[4] = 1 }) })
        assertEquals("This is not a PFS compression container of version 2 or 3.", messageOf { open(good.copyOf(80)) })
        assertEquals("The blocks of the compression container are too large.", messageOf { open(good.copyOf().also { it.putI32le(8, 0x40001) }) })
        assertEquals("The compression container has no block table.", messageOf { open(good.copyOf().also { it[6] = 0 }) })
        assertEquals("The blocks of the compression container do not have all of its data.", messageOf { open(good.copyOf().also { it.putI64le(0x18, 533_288) }) })
        assertEquals("The header of the compression container is damaged.", messageOf { open(good.copyOf().also { it.putI64le(0x18, -1) }) })
        assertEquals("The header of the compression container is damaged.", messageOf { open(old.copyOf().also { it.putI64le(0x18, 1L shl 50) }) })
        assertEquals("Block 1 in the table of the compression container is damaged.", messageOf { open(good.copyOf().also { it.putI64le(table + 24, it.i64le(table + 24) - 1) }) })

        // The first block starts with its literals.
        val damaged = good.copyOf().also { it.fill(-1, 0x400, 0x420) }
        val image = open(damaged)
        assertEquals("Block 0 is damaged (Malformed).", messageOf { image.all() })
        val last = ByteArray(100)
        image.readFully(0x80000, last)
        assertArrayEquals(open(good).all().copyOfRange(0x80000, 0x80000 + 100), last)
    }

    @Test
    fun `never fails in an unclear way when a container is damaged`() {
        val random = Random(8)
        val target = ByteArray(40_000)
        for (version in 2..3) {
            val good = TestPackages.container(version)
            val places = (0 until 0x88).toList() + (if (version == 2) 0x400 until 0x440 else tableOf(good) until tableOf(good) + 64)
            for (place in places) repeat(6) {
                val data = good.copyOf()
                data[place] = random.nextInt(256).toByte()
                try {
                    val image = open(data)
                    if (image.size > 0) image.read(random.nextInt(minOf(image.size, 540_000).toInt()).toLong(), target, 0, target.size)
                } catch (_: DamagedImageException) {
                    // The message has been checked above.
                } catch (_: EOFException) {
                    // The size in the header can be wrong, too.
                }
            }
        }
    }

    /** A container with blocks of 64 KB: packed with zlib, stored, and marked as empty. */
    private fun zlib(data: ByteArray, kinds: String): ByteArray {
        val blockSize = 0x10000
        val places = LongArray(kinds.length + 1)
        val start = 0x400
        val blocks = java.io.ByteArrayOutputStream()
        for ((i, kind) in kinds.withIndex()) {
            places[i] = start + blocks.size().toLong()
            val block = data.copyOfRange(i * blockSize, minOf((i + 1) * blockSize, data.size)).copyOf(blockSize)
            when (kind) {
                'p' -> {
                    val packed = ByteArray(blockSize * 2)
                    val deflater = Deflater()
                    deflater.setInput(block)
                    deflater.finish()
                    blocks.write(packed, 0, deflater.deflate(packed))
                    deflater.end()
                }
                's' -> blocks.write(block)
                else -> blocks.write(ByteArray(blockSize + 1))
            }
        }
        places[kinds.length] = start + blocks.size().toLong()
        val container = ByteArray(start) + blocks.toByteArray()
        container.putI32le(0, ZlibImage.MAGIC)
        container.putI32le(0x0C, blockSize)
        container.putI64le(0x10, blockSize.toLong())
        container.putI64le(0x18, 0x100)
        container.putI64le(0x20, start.toLong())
        container.putI64le(0x28, data.size.toLong())
        for ((i, place) in places.withIndex()) container.putI64le(0x100 + i * 8, place)
        return container
    }

    @Test
    fun `reads containers with zlib blocks`() {
        val data = TestPackages.random(11 * 0x10000 + 777)
        // Packed blocks need something that repeats, and empty ones have only zeros.
        val kinds = "ppsspspeessp"
        for ((i, kind) in kinds.withIndex()) {
            val end = minOf((i + 1) * 0x10000, data.size)
            if (kind == 'p') for (at in i * 0x10000 + 5000 until end) data[at] = data[at - 4999]
            if (kind == 'e') data.fill(0, i * 0x10000, end)
        }
        val container = zlib(data, kinds)
        ZlibImage.openPs5(MemorySource(container)).use { image ->
            assertArrayEquals(data, image.all())
            checkParts(data, image)
        }
        ZlibImage.openPs4(MemorySource(container)).use { checkParts(data, it) }

        val damaged = container.copyOf().also { it.fill(-1, 0x500, 0x600) }
        ZlibImage.openPs5(MemorySource(damaged)).use { image -> assertEquals("The block 0 of the PFSC container is damaged.", messageOf { image.all() }) }
        ZlibImage.openPs4(MemorySource(damaged)).use { image ->
            assertEquals("The package is damaged: a block of the image cannot be unpacked.", assertThrows(UserException::class.java) { image.all() }.message)
        }
        // The last block is cut off.
        ZlibImage.openPs5(MemorySource(container.copyOf(container.size - 10))).use { image -> assertEquals("The block 11 of the PFSC container is damaged.", messageOf { image.all() }) }
    }

    @Test
    fun `refuses damaged headers of containers with zlib blocks`() {
        val good = zlib(TestPackages.random(0x30000), "sss")
        val damages = listOf<(ByteArray) -> Unit>(
            { it[0] = 0 }, { it.putI32le(4, 1) }, { it.putI32le(0x0C, 0x1000000) }, { it.putI32le(0x0C, 0x800) }, { it.putI64le(0x18, -8) }, { it.putI64le(0x18, 1L shl 40) },
            { it.putI64le(0x20, 1L shl 40) }, { it.putI64le(0x20, 0x110) }, { it.putI64le(0x28, -1) }, { it.putI64le(0x28, Long.MAX_VALUE) }, { it.putI64le(0x28, 1L shl 40) },
        )
        for ((i, damage) in damages.withIndex()) {
            assertEquals("$i", "The header of the compression container is damaged.", messageOf { ZlibImage.openPs5(MemorySource(good.copyOf().also(damage))) })
        }
        assertThrows(DamagedImageException::class.java) { ZlibImage.openPs5(MemorySource(good.copyOf(20))) }
        // A place inside of the table that goes back.
        val image = ZlibImage.openPs5(MemorySource(good.copyOf().also { it.putI64le(0x108, 5) }))
        assertThrows(DamagedImageException::class.java) { image.all() }
        assertTrue(ZlibImage.openPs5(MemorySource(good)).all().contentEquals(TestPackages.random(0x30000)))
    }

    /** Place of the block table in a container of version 3. */
    private fun tableOf(container: ByteArray): Int {
        val section = (0x48 until 0x200 step 16).first { container[it].toInt() == 3 }
        return (container.i64le(section + 2) and 0xFFFFFFFFFFFF).toInt()
    }
}
