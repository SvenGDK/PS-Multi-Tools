package com.psmultitools.core.io

import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import kotlin.random.Random

class SmallFirstTargetTest {
    @get:Rule
    val temporary = TemporaryFolder()

    private val border = 1 shl 20

    private fun names(): List<String> = temporary.root.list()!!.sorted()

    @Test
    fun `behaves like a file`() {
        for (seed in 1..60) {
            val random = Random(seed)
            val file = temporary.root.resolve("$seed.part")
            val expected = FileTarget(temporary.root.resolve("$seed.expected"), writable = true)
            val target = SmallFirstTarget(file)
            // Every third run stays small, the others cross the border between memory and file.
            val most = if (seed % 3 == 0) 5_000 else border + 200_000
            repeat(80) {
                val position = random.nextInt(most)
                val count = random.nextInt(minOf(most - position, 70_000) + 1)
                when (random.nextInt(8)) {
                    in 0..4 -> {
                        val data = random.nextBytes(count + 7)
                        target.write(position.toLong(), data, 7, count)
                        expected.write(position.toLong(), data, 7, count)
                    }
                    5 -> {
                        target.truncate(position.toLong())
                        expected.truncate(position.toLong())
                    }
                    else -> {
                        val buffer = ByteArray(count + 3)
                        val other = ByteArray(count + 3)
                        assertEquals(expected.read(position.toLong(), other, 3, count), target.read(position.toLong(), buffer, 3, count))
                        assertArrayEquals(other, buffer)
                    }
                }
                assertEquals(expected.size, target.size)
            }
            assertArrayEquals(expected.readAll(), target.readAll())
            assertTrue(file.exists() || target.size <= border)
            val saved = temporary.root.resolve("$seed.saved")
            assertEquals(!file.exists(), target.saveTo(saved))
            if (saved.exists()) assertArrayEquals(expected.readAll(), saved.readBytes())
            target.saveToFile()
            target.close()
            assertArrayEquals(expected.readAll(), file.readBytes())
            expected.close()
        }
    }

    @Test
    fun `small files need no temporary file`() {
        val folder = DiskFolder(temporary.root)
        folder.create("small.bin").use { file ->
            file.target.write(0, ByteArray(border))
            assertEquals(emptyList<String>(), names())
            assertEquals(border.toLong(), file.commit().size)
        }
        folder.create("empty.bin").use { it.commit() }
        folder.create("canceled.bin").use { it.target.write(0, ByteArray(9)) }
        assertEquals(listOf("empty.bin", "small.bin"), names())
        assertEquals(0L, temporary.root.resolve("empty.bin").length())
    }

    @Test
    fun `large files get their name at the end`() {
        val folder = DiskFolder(temporary.root)
        val data = Random(1).nextBytes(border + 1)
        folder.create("large.bin").use { file ->
            file.target.write(0, data)
            assertFalse("large.bin" in names())
            assertEquals(1, names().size)
            val saved = file.commit()
            assertArrayEquals(data, saved.open().use { it.readAll() })
        }
        folder.create("canceled.bin").use { it.target.write(border.toLong(), data) }
        assertEquals(listOf("large.bin"), names())
    }

    @Test
    fun `several threads can write`() {
        val file = temporary.root.resolve("threads.part")
        val data = Random(2).nextBytes(3 shl 20)
        val target = SmallFirstTarget(file)
        val piece = 1000
        val threads = (0 until 8).map { number ->
            Thread {
                for (at in number * piece until data.size step 8 * piece) target.write(at.toLong(), data, at, minOf(piece, data.size - at))
            }.apply { start() }
        }
        threads.forEach { it.join() }
        assertArrayEquals(data, target.readAll())
        target.close()
    }
}
