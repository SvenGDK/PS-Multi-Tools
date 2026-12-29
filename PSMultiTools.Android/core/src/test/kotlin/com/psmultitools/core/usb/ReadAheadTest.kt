package com.psmultitools.core.usb

import com.psmultitools.core.io.MemorySource
import com.psmultitools.core.io.RandomSource
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertThrows
import org.junit.Test
import java.io.ByteArrayOutputStream
import java.io.EOFException
import kotlin.random.Random

/** Reading in a second thread. */
class ReadAheadTest {
    @Test
    fun `hands over all pieces in their order`() {
        for (size in listOf(0, 1, 999, 1000, 1001, 25_000)) {
            val data = Random(size).nextBytes(size)
            val result = ByteArrayOutputStream()
            ReadAhead(MemorySource(data), 1000).use { pieces ->
                pieces.forEach {
                    assertEquals(result.size().toLong(), it.position)
                    result.write(it.data, 0, it.count)
                }
            }
            assertArrayEquals(data, result.toByteArray())
        }
    }

    @Test
    fun `passes on errors after the pieces before them`() {
        val source = object : RandomSource by MemorySource(ByteArray(2500)) {
            override val size = 5000L
        }
        var count = 0
        assertThrows(EOFException::class.java) { ReadAhead(source, 1000).use { pieces -> pieces.forEach { count++ } } }
        assertEquals(2, count)
    }

    @Test
    fun `ends its thread when nobody wants more`() {
        var reader: Thread? = null
        val source = object : RandomSource {
            override val size = 1_000_000L

            override fun read(position: Long, buffer: ByteArray, offset: Int, count: Int): Int {
                reader = Thread.currentThread()
                return count
            }
        }
        assertThrows(IllegalStateException::class.java) { ReadAhead(source, 1000).use { pieces -> pieces.forEach { error("enough") } } }
        reader!!.join(20_000)
        assertFalse(reader.isAlive)
    }
}
