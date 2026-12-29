package com.psmultitools.core.extract

import com.psmultitools.core.io.MemorySource
import com.psmultitools.core.io.Operation
import com.psmultitools.core.io.putI32le
import com.psmultitools.core.io.putI64le
import com.psmultitools.core.io.readFully
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertThrows
import org.junit.Test
import java.io.EOFException
import java.util.Random

class PfsImageTest {
    private enum class Kind { Small, Signed, Large }

    /**
     * Writes images by hand with files whose blocks lie in a mixed order. The libraries only write files in one piece, but the publishing tools can
     * also spread them.
     */
    private class Writer(private val kind: Kind, private val version: Long, private val listBlocks: Int = 0) {
        class File(val path: String, val data: ByteArray, val isSpread: Boolean = true, val isShort: Boolean = false)

        private val blocks = ArrayList<ByteArray>()
        private val nodes = ArrayList<ByteArray>()
        private val random = Random(12)
        private val nodeSize = when (kind) { Kind.Small -> 0xA8; Kind.Signed -> 0x2C8; Kind.Large -> 0x310 }

        fun write(files: List<File>, emptyFolder: String? = null): ByteArray {
            val folders = LinkedHashSet<String>()
            folders.add("")
            for (path in files.map { it.path.substringBeforeLast('/', "") } + listOfNotNull(emptyFolder)) {
                val parts = path.split('/').filter { it.isNotEmpty() }
                for (i in 1..parts.size) folders.add(parts.take(i).joinToString("/"))
            }
            // Node 0 is the root of the image, then come the folders and the files.
            val names = folders.toList()
            val fileNode = names.size + 1
            val nodeBlocks = (fileNode + files.size + BLOCK / nodeSize - 1) / (BLOCK / nodeSize)
            repeat(1 + listBlocks + nodeBlocks) { blocks.add(ByteArray(BLOCK)) }

            addNode(listOf(Entry(0, 4, "."), Entry(0, 5, ".."), Entry(99, 2, "flat_path_table"), Entry(1, 3, "uroot")).toBytes(), isSpread = false)
            for (folder in names) {
                fun isInside(path: String) = path.isNotEmpty() && path.substringBeforeLast('/', "") == folder
                val list = names.withIndex().filter { isInside(it.value) }.map { Entry(it.index + 1, 3, it.value.substringAfterLast('/')) } +
                    files.withIndex().filter { isInside(it.value.path) }.map { Entry(fileNode + it.index, 2, it.value.path.substringAfterLast('/')) }
                addNode((listOf(Entry(0, 4, "."), Entry(0, 5, "..")) + list).toBytes(), isSpread = false)
            }
            for (file in files) addNode(file.data, file.isSpread, file.isShort)

            for ((i, node) in nodes.withIndex()) node.copyInto(blocks[1 + listBlocks + i / (BLOCK / nodeSize)], i % (BLOCK / nodeSize) * nodeSize)
            val head = blocks[0]
            head.putI64le(0, version)
            head.putI64le(8, 20130315)
            head[0x1C] = when (kind) { Kind.Small -> 0; Kind.Signed -> 1; Kind.Large -> 3 }
            head.putI32le(0x20, BLOCK)
            head.putI64le(0x30, nodes.size.toLong())
            head.putI64le(0x40, nodeBlocks.toLong())
            for (i in 0 until listBlocks) head.putI32le(0x50 + 0x248 + i * 40 + 32, 1 + i)
            return blocks.fold(ByteArray(0)) { all, block -> all + block }
        }

        private fun addNode(data: ByteArray, isSpread: Boolean, isShort: Boolean = false) {
            val count = maxOf(1, (data.size + BLOCK - 1) / BLOCK)
            // Some other blocks lie between the files.
            val places = (0 until count + if (isSpread) 3 else 0).map { blocks.size + it }.let { if (isSpread) it.shuffled(random).take(count) else it }
            repeat(count + if (isSpread) 3 else 0) { blocks.add(ByteArray(BLOCK) { 0x33 }) }
            for ((i, place) in places.withIndex()) blocks[place] = data.copyOfRange(minOf(data.size, i * BLOCK), minOf(data.size, (i + 1) * BLOCK)).copyOf(BLOCK)

            val node = ByteArray(nodeSize)
            node.putI64le(8, data.size.toLong())
            node.putI64le(0x10, data.size.toLong())
            node.putI32le(0x60, count)
            val (first, step) = when (kind) { Kind.Small -> 0x64 to 4; Kind.Signed -> 0x64 + 32 to 36; Kind.Large -> 0x68 + 32 to 40 }
            if (isShort) {
                node.putI32le(first, places[0])
                for (i in 1 until 17) node.putI32le(first + i * step, -1)
            } else {
                for (i in 0 until minOf(12, count)) node.putI32le(first + i * step, places[i])
                val perList = BLOCK / 36
                if (count > 12) node.putI32le(first + 12 * step, addList(places.drop(12).take(perList)))
                if (count > 12 + perList) node.putI32le(first + 13 * step, addList(places.drop(12 + perList).chunked(perList).map { addList(it) }))
            }
            nodes.add(node)
        }

        private class Entry(val node: Int, val type: Int, val name: String) {
            var size = (16 + name.length + 1 + 7) / 8 * 8
        }

        /** An entry never crosses the border of a block. The one in front of it takes the rest of the block. */
        private fun List<Entry>.toBytes(): ByteArray {
            var end = 0
            for ((i, entry) in withIndex()) {
                val free = BLOCK - end % BLOCK
                if (entry.size >= free) {
                    this[i - 1].size += free
                    end += free
                }
                end += entry.size
            }
            val list = ByteArray((end + BLOCK - 1) / BLOCK * BLOCK)
            var at = 0
            for (entry in this) {
                list.putI32le(at, entry.node)
                list.putI32le(at + 4, entry.type)
                list.putI32le(at + 8, entry.name.length)
                list.putI32le(at + 12, entry.size)
                entry.name.toByteArray().copyInto(list, at + 16)
                at += entry.size
            }
            return list
        }

        private fun addList(places: List<Int>): Int {
            val list = ByteArray(BLOCK)
            for ((i, place) in places.withIndex()) list.putI32le(i * 36 + 32, place)
            blocks.add(list)
            return blocks.size - 1
        }
    }

    private fun read(data: ByteArray, version: Long = PfsSuperblock.PS5): PfsImage {
        val image = MemorySource(data)
        return PfsImage.read(image, PfsSuperblock.read(image, 0, version), Operation())
    }

    private fun check(files: List<Writer.File>, data: ByteArray, version: Long) {
        val tree = read(data, version)
        assertEquals(files.map { it.path }.sorted(), tree.files.map { it.path }.sorted())
        val random = Random(2)
        for (file in files) {
            val found = tree.file(file.path)!!
            assertEquals(file.data.size.toLong(), found.size)
            val content = found.open(MemorySource(data))
            val result = ByteArray(file.data.size)
            content.readFully(0, result)
            assertArrayEquals(file.path, file.data, result)
            if (result.isNotEmpty()) repeat(20) {
                val position = random.nextInt(result.size)
                val count = 1 + random.nextInt(result.size - position)
                content.readFully(position.toLong(), result, 0, count)
                assertArrayEquals(file.data.copyOfRange(position, position + count), result.copyOf(count))
            }
        }
    }

    private val spread = listOf(
        Writer.File("a.bin", TestPackages.random(5 * BLOCK - 7)),
        Writer.File("b/list.bin", TestPackages.random(30 * BLOCK, 800)),
        Writer.File("b/c/lists.bin", TestPackages.random(250 * BLOCK + 1, 1600)),
        Writer.File("b/c/one.bin", TestPackages.random(12 * BLOCK, 80)),
        Writer.File("b/piece.bin", TestPackages.random(20 * BLOCK, 2400), isSpread = false),
        Writer.File("b/short.bin", TestPackages.random(9 * BLOCK, 3200), isSpread = false, isShort = true),
        Writer.File("empty", ByteArray(0)),
    )

    @Test
    fun `reads files whose blocks are spread`() {
        for (kind in listOf(Kind.Signed, Kind.Large)) for (version in listOf(PfsSuperblock.PS4, PfsSuperblock.PS5)) for (listBlocks in listOf(0, 2)) {
            check(spread, Writer(kind, version, listBlocks).write(spread), version)
        }
        // Files of images without signatures are always in one piece.
        val few = listOf(spread[5], spread[6], Writer.File("tiny", ByteArray(100) { 5 }))
        check(few, Writer(Kind.Small, PfsSuperblock.PS4).write(few), PfsSuperblock.PS4)
        val message = assertThrows(DamagedImageException::class.java) { read(Writer(Kind.Small, PfsSuperblock.PS4).write(spread.take(1)), PfsSuperblock.PS4) }.message
        assertEquals("The file system of the package is damaged.", message)
    }

    @Test
    fun `reads folders`() {
        val files = (0 until 700).map { Writer.File("many/file $it", ByteArray(1) { 7 }, isSpread = false) } + Writer.File("x/y/z", ByteArray(3), isSpread = false)
        val tree = read(Writer(Kind.Signed, PfsSuperblock.PS5).write(files, "x/nothing/here"))
        assertEquals(701, tree.files.size)
        assertEquals(setOf("many", "x", "x/y", "x/nothing", "x/nothing/here"), tree.folders.toSet())
        assertEquals(listOf("x/nothing/here"), tree.emptyFolders)
        assertEquals("z", tree.file("x/y/z")!!.name)
        assertNull(tree.file("x/y"))
    }

    @Test
    fun `tells what is wrong with an image`() {
        val good = Writer(Kind.Signed, PfsSuperblock.PS5).write(spread)
        fun messageOf(change: (ByteArray) -> Unit) = assertThrows(DamagedImageException::class.java) { read(good.copyOf().also(change)) }.message
        assertEquals("This is not a PFS image.", messageOf { it[0] = 1 })
        assertEquals("This is not a PFS image.", messageOf { it[9] = 1 })
        for (size in listOf(0, 0x800, 0x1001, 0x2000000)) assertEquals("The superblock of the image is damaged.", messageOf { it.putI32le(0x20, size) })
        for (count in listOf(0L, -1, 1L shl 40, 60)) assertEquals("The superblock of the image is damaged.", messageOf { it.putI64le(0x30, count) })
        assertEquals("The image is damaged. It has no node 200.", messageOf { it.putI32le(folderOf(it, 1) + entryOf(it, folderOf(it, 1), "a.bin"), 200) })
        assertEquals("The image has no root folder.", messageOf { it[folderOf(it, 0) + entryOf(it, folderOf(it, 0), "uroot") + 16] = 'x'.code.toByte() })
        // A folder that contains itself, and one behind the end of the image.
        assertEquals("The image is damaged. The folder with the node 1 cannot be read.", messageOf { it.putI32le(folderOf(it, 1) + entryOf(it, folderOf(it, 1), "b"), 1) })
        assertEquals("The image is damaged. The folder with the node 2 cannot be read.", messageOf { it.putI32le(BLOCK + 2 * 0x2C8 + 0x64 + 32, 1_000_000) })
        assertEquals("The file system of the package is damaged.", messageOf { it[folderOf(it, 1) + entryOf(it, folderOf(it, 1), "empty") + 16] = 0 })
        assertEquals("The file system of the package is damaged.", messageOf { it.putI64le(BLOCK + 4 * 0x2C8 + 8, -1) })

        // A list with a place outside of the image only matters when the file is read.
        val data = good.copyOf().also { it.putI32le(BLOCK + 4 * 0x2C8 + 0x64 + 32 + 3 * 36, 1_000_000) }
        val file = read(data).file("a.bin")!!.open(MemorySource(data))
        file.readFully(0, ByteArray(3 * BLOCK))
        assertThrows(EOFException::class.java) { file.readFully(0, ByteArray(4 * BLOCK)) }
    }

    @Test
    fun `never fails in an unclear way when an image is damaged`() {
        val random = Random(1)
        val kinds = listOf(Kind.Small, Kind.Signed, Kind.Large)
        val images = kinds.map { Writer(it, PfsSuperblock.PS4, if (it == Kind.Small) 0 else 1).write(if (it == Kind.Small) spread.takeLast(2) else spread) }
        repeat(6000) { number ->
            val data = images[number % 3].copyOf()
            repeat(1 + random.nextInt(4)) { data[random.nextInt(if (random.nextInt(3) == 0) data.size else 7 * BLOCK)] = random.nextInt(256).toByte() }
            try {
                val tree = read(data, PfsSuperblock.PS4)
                for (file in tree.files) file.open(MemorySource(data)).readFully(0, ByteArray(minOf(file.size, 50_000).toInt()))
            } catch (_: DamagedImageException) {
                // The messages are checked above.
            } catch (_: EOFException) {
                // The extraction tells which file is not complete.
            }
        }
    }

    /** Place of the content of a folder in an image with signatures. */
    private fun folderOf(data: ByteArray, node: Int): Int = BLOCK * (data[BLOCK + node * 0x2C8 + 0x64 + 32].toInt() and 0xFF)

    /** Place of an entry in a folder. */
    private fun entryOf(data: ByteArray, folder: Int, name: String): Int = (0 until BLOCK step 8).first { String(data, folder + it + 16, name.length) == name }

    private companion object {
        const val BLOCK = 0x1000
    }
}
