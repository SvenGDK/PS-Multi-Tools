package com.psmultitools.core.extract

import com.psmultitools.core.io.MemorySource
import com.psmultitools.core.io.Operation
import com.psmultitools.core.io.RandomSource
import com.psmultitools.core.io.i64le
import com.psmultitools.core.io.putI64le
import com.psmultitools.core.io.readFully
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertThrows
import org.junit.Assert.assertTrue
import org.junit.Test
import java.util.Random

class InnerImageTest {
    private val works = Pool { KrakenWork() }

    /** The inner image and the block table of a package that is not encrypted. */
    private class Parts(package_: ByteArray) {
        val image: ByteArray
        val table: ByteArray

        init {
            val size = package_.i64le(0x18)
            val stored = ImageRange(MemorySource(package_), 0x10000, size)
            val place = package_.i64le(0x20) - 0x10000
            val outer = if (place > 0) OuterImage(stored, size, place / 0x10000, null, null) else stored
            val tree = PfsImage.read(outer, PfsSuperblock.read(outer, place, PfsSuperblock.PS5), Operation(), place, if (place > 0) PfsLayout.FirstBlock else PfsLayout.Blocks)
            image = tree.file("pfs_image.dat")!!.open(outer).all()
            table = tree.file("naps_pkg_layout.dat")!!.open(outer).all()
        }
    }

    private fun open(image: ByteArray, table: ByteArray) = InnerImage(MemorySource(image), BlockTable.read(MemorySource(table)), works, Operation())
    private fun messageOf(action: () -> Unit): String = assertThrows(DamagedImageException::class.java) { action() }.message!!
    private fun messageOf(table: ByteArray): String = messageOf { BlockTable.read(MemorySource(table)) }

    @Test
    fun `reads parts of files`() {
        val parts = Parts(TestPackages.ps5App)
        val inner = open(parts.image, parts.table)
        val random = Random(9)
        for (file in inner.tree.files) {
            val content = inner.open(file)
            val data = content.all()
            assertEquals(file.path, 1, TestPackages.list("ps5-app").count { it == "${TestPackages.hash(data)} ${file.size} ${file.path}" })
            val buffer = ByteArray(data.size + 3)
            if (data.isNotEmpty()) repeat(20) {
                val position = random.nextInt(data.size)
                val count = 1 + random.nextInt(data.size - position)
                content.readFully(position.toLong(), buffer, 3, count)
                assertArrayEquals(data.copyOfRange(position, position + count), buffer.copyOfRange(3, 3 + count))
            }
            assertEquals(-1, content.read(file.size, buffer, 0, 1))
        }
    }

    @Test
    fun `restores the order of the bytes`() {
        val parts = Parts(TestPackages.ps5App)
        val table = BlockTable.read(MemorySource(parts.table))
        assertFalse(table.isOld)
        val inner = open(parts.image, parts.table)
        val file = inner.tree.files.single { it.name == "blocks and one.bin" }
        val plain = inner.open(file).all()
        assertEquals(0x40001, plain.size)

        for (pattern in listOf(1, 4, 6, 12)) {
            val changed = withPattern(parts.table, table.find(file.start), pattern)
            val expected = plain.copyOf()
            ByteOrders.restore(plain, 0x40000, pattern, expected, 0)
            assertArrayEquals("$pattern", expected, open(parts.image, changed).let { it.open(it.tree.files.single { one -> one.path == file.path }).all() })
        }
        // The table has to describe the pattern, and in the known way.
        val changed = withPattern(parts.table, 3, 12)
        val patterns = 16 + (parts.table.i64le(8) and 0xFFFFFF).toInt() * 8
        changed[patterns + 11 * 8]++
        assertEquals("The block table (naps_pkg_layout.dat) cannot be read: it has blocks with the unknown pattern 12.", messageOf(changed))
        assertEquals("The block table (naps_pkg_layout.dat) cannot be read: it has blocks with the unknown pattern 13.", messageOf(withPattern(parts.table, 3, 13)))
    }

    /** Adds the descriptions of all patterns to a table and gives one block a pattern. */
    private fun withPattern(table: ByteArray, block: Int, pattern: Int): ByteArray {
        val patterns = ByteArray(12 * 8)
        for (i in 1..12) for ((j, part) in ByteOrders.partsOf(i).withIndex()) patterns[(i - 1) * 8 + j] = part.toByte()
        val at = 16 + (table.i64le(8) and 0xFFFFFF).toInt() * 8
        val result = table.copyOf(at) + patterns + table.copyOfRange(at, table.size)
        result.putI64le(0, result.i64le(0) or (12L shl 28))
        val starts = (table.i64le(0) and 0xFFFFFF).toInt() + 1
        val units = (table.i64le(0) ushr 32).toInt()
        var record = (at + patterns.size + starts * 6 + (units / 8 + 1) * 10 + 7) / 8 * 8
        var number = -1
        while (true) {
            if (result.i64le(record) and (1L shl 18) == 0L && ++number == block) break
            record += 9
        }
        result[record + 8] = (pattern shl 4).toByte()
        return result
    }

    @Test
    fun `reads old tables`() {
        val parts = Parts(TestPackages.ps5Old)
        val table = BlockTable.read(MemorySource(parts.table))
        assertTrue(table.isOld)
        assertEquals(14, table.count)
        // A stored file in one record, and a packed one whose further blocks are missing.
        assertTrue(table.hasPart(352_848, 270_000))
        assertFalse(table.hasPart(352_848, 270_001))
        assertFalse(table.hasPart(52_848, 300_000))
        val inner = open(parts.image, parts.table)
        assertThrows(UnreadableFileException::class.java) { inner.open(inner.tree.file("level/one/map.bin")!!) }
        val packed = inner.open(inner.tree.file("level/two/b.txt")!!)
        assertThrows(UnreadableFileException::class.java) { packed.all() }
        assertEquals(200_000, inner.open(inner.tree.file("level/two/c.txt")!!).all().size)
    }

    @Test
    fun `tells what is wrong with a table`() {
        val parts = Parts(TestPackages.ps5App)
        val good = parts.table
        fun changed(change: (ByteArray) -> Unit) = good.copyOf().also(change)
        val text = "The block table (naps_pkg_layout.dat) cannot be read: "
        val starts = 16 + (good.i64le(8) and 0xFFFFFF).toInt() * 8
        assertEquals(text + "it is too short.", messageOf(good.copyOf(15)))
        assertEquals(text + "its header does not fit to its size.", messageOf(changed { it[2] = 9 }))
        assertEquals(text + "its header does not fit to its size.", messageOf(changed { it.fill(0, 0, 3) }))
        assertEquals(text + "its header does not fit to its size.", messageOf(changed { it[10] = 1 }))
        assertEquals(text + "the starts of its files are not in order.", messageOf(changed { it[starts + 4] = 1 }))
        assertEquals(text + "its records do not fit to its files.", messageOf(good.copyOf(good.size - 40)))
        assertEquals(text + "its records do not fit to its files.", messageOf(changed { it[starts + 6]++ }))

        // A place behind the end of the image is only a problem of its file.
        val inner = open(parts.image, good)
        val table = BlockTable.read(MemorySource(good))
        val last = inner.tree.files.filter { it.size > 0 }.maxBy { it.start }
        val short = parts.image.copyOf((table.place(table.find(last.start)) + 5).toInt())
        assertEquals("The file system of the package is damaged. The package is damaged or not complete.", messageOf { open(short, good) })
        val noise = inner.tree.file("data/text.txt")!!
        val image = parts.image.copyOf().also { it.fill(-1, table.place(table.find(noise.start)).toInt(), table.place(table.find(noise.start)).toInt() + 20) }
        assertEquals("'data/text.txt' is damaged. A packed block is damaged.", messageOf { open(image, good).let { it.open(it.tree.file("data/text.txt")!!).all() } })
        assertEquals(330_001, open(image, good).let { it.open(it.tree.file("data/random.bin")!!).all().size })
    }

    @Test
    fun `never fails in an unclear way when a table is damaged`() {
        val random = Random(6)
        for (package_ in listOf(TestPackages.ps5App, TestPackages.ps5Old)) {
            val parts = Parts(package_)
            repeat(1500) {
                val table = parts.table.copyOf()
                repeat(1 + random.nextInt(3)) { table[random.nextInt(table.size)] = random.nextInt(256).toByte() }
                try {
                    val inner = open(parts.image, table)
                    val file = inner.tree.files[random.nextInt(inner.tree.files.size)]
                    inner.open(file).all()
                } catch (_: DamagedImageException) {
                    // The messages are checked above.
                } catch (_: UnreadableFileException) {
                    // The message is written where the names of all files are known.
                }
            }
        }
    }

    private companion object {
        fun RandomSource.all() = ByteArray(size.toInt()).also { readFully(0, it) }
    }
}
