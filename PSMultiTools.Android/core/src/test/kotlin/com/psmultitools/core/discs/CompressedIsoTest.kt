package com.psmultitools.core.discs

import com.psmultitools.core.discs.Samples.attempt
import com.psmultitools.core.discs.Samples.with
import com.psmultitools.core.io.DiskFile
import com.psmultitools.core.io.DiskFolder
import com.psmultitools.core.io.FormatException
import com.psmultitools.core.io.MemorySource
import com.psmultitools.core.io.Operation
import com.psmultitools.core.io.i32le
import com.psmultitools.core.io.putI32le
import com.psmultitools.core.io.putU16le
import com.psmultitools.core.io.readAll
import com.psmultitools.core.io.readAt
import java.io.File
import java.util.concurrent.CancellationException
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertThrows
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder

class CompressedIsoTest {
    @get:Rule
    val temporary = TemporaryFolder()

    private val expected = Samples.expected("packed.txt")
    private val data = Samples.mixed(1, 12 * 2048 + 700)
    private val folder get() = DiskFolder(temporary.root)
    private val small get() = DiskFile(temporary.root.with("small.iso", data))

    @Test
    fun `writes the same ZSO files as the desktop program`() {
        val large = DiskFile(temporary.root.with("large.iso", Samples.mixed(2, 3_000_000)))
        for ((key, value) in expected) {
            val (kind, name, level, size) = key.split('.').takeIf { it.size == 4 && it[0] == "zso" } ?: continue
            val file = CompressedIso.compress(if (name == "small") small else large, folder, "x.$kind", Operation(), CompressedIsoFormat.Zso, level.toInt(), size.toInt())
            assertEquals(key, value, "${file.size} ${Samples.sha1(file.open())}")
        }
    }

    @Test
    fun `reads CSO and DAX files of the desktop program`() {
        for (name in listOf("small.cso", "small2.cso", "small.dax", "small0.dax")) {
            val file = DiskFile(temporary.root.with(name, Samples.resource(name)))
            assertArrayEquals(name, data, CompressedIso.decompress(file, folder, "out.iso", Operation()).let { File(temporary.root, "out.iso").readBytes() })
            // Small and large pieces at any place
            CompressedIsoSource(file.open()).use { source ->
                for (position in listOf(0, 1, 2047, 2048, 5000, 8191, 8192, 20000, data.size - 1)) {
                    for (count in listOf(1, 100, 2048, 9000)) {
                        val end = minOf(data.size, position + count)
                        assertArrayEquals("$name $position $count", data.copyOfRange(position, end), source.readAt(position.toLong(), end - position))
                    }
                }
                assertEquals(-1, source.read(data.size.toLong(), ByteArray(10), 0, 10))
            }
        }
    }

    /** The checksum behind each block of a DAX file has to be compared, also in the last block, which can have more data than the image needs. */
    @Test
    fun `finds wrong checksums in DAX files`() {
        for (size in listOf(8192, 8191, 5000, 1)) {
            for (noise in listOf(0, 100, 8100, 8192)) {
                val image = ByteArray(8192).also { kotlin.random.Random(noise).nextBytes(noise).copyInto(it) }
                val deflater = java.util.zip.Deflater(9).apply { setInput(image) }.apply { finish() }
                val packed = ByteArray(9000).let { it.copyOf(deflater.deflate(it)) }
                fun open(block: ByteArray): CompressedIsoSource {
                    val head = ByteArray(38)
                    "DAX".toByteArray().copyInto(head)
                    head.putI32le(4, size)
                    head.putI32le(32, 38)
                    head.putU16le(36, block.size)
                    return CompressedIsoSource(MemorySource(head + block))
                }
                assertArrayEquals(image.copyOf(size), open(packed).readAt(0, size))
                packed[packed.size - 1] = (packed.last() + 1).toByte()
                assertEquals("$size $noise", "The compressed image is damaged in block 0.", assertThrows(FormatException::class.java) { open(packed).readAt(0, size) }.message)
            }
        }
    }

    @Test
    fun `writes CSO files with the same table as the desktop program`() {
        for ((name, format, size, level) in listOf(Written("small.cso", CompressedIsoFormat.Cso, 2048, 9), Written("small2.cso", CompressedIsoFormat.Cso2, 4096, 5))) {
            val file = CompressedIso.compress(small, folder, name, Operation(), format, level, size)
            val own = File(temporary.root, name).readBytes()
            val other = Samples.resource(name)
            assertArrayEquals("header", other.copyOf(24), own.copyOf(24))
            // The libraries for deflate do not find exactly the same matches, so only the marks of the blocks are equal.
            val blocks = (data.size + size - 1) / size
            for (i in 0..blocks) assertEquals("block $i", other.i32le(24 + 4 * i) < 0, own.i32le(24 + 4 * i) < 0)
            assertEquals(own.size, own.i32le(24 + 4 * blocks))
            assertArrayEquals(data, CompressedIsoSource(file.open()).use { it.readAll() })
        }
    }

    private data class Written(val name: String, val format: CompressedIsoFormat, val blockSize: Int, val level: Int)

    @Test
    fun `converts between the formats`() {
        val sizes = listOf(2048, 16384, 262144)
        var file = small as com.psmultitools.core.io.StorageFile
        for ((i, format) in listOf(CompressedIsoFormat.Cso, CompressedIsoFormat.Zso, CompressedIsoFormat.Cso2, CompressedIsoFormat.Cso, CompressedIsoFormat.Cso2).withIndex()) {
            file = CompressedIso.compress(file, folder, "step$i${format.extension}", Operation(), format, 1 + i * 2, sizes[i % 3])
            assertArrayEquals(data, CompressedIsoSource(file.open()).use { it.readAll() })
        }
    }

    @Test
    fun `refuses wrong block sizes and empty files`() {
        for (size in listOf(0, 1000, 3000, 524288)) assertEquals(expected["blocksize.$size"], attempt { CompressedIso.compress(small, folder, "y.cso", Operation(), blockSize = size).name })
        val empty = DiskFile(temporary.root.with("empty.iso", ByteArray(0)))
        assertEquals(expected["empty"], attempt { CompressedIso.compress(empty, folder, "y.cso", Operation()).name })
        assertEquals(listOf("empty.iso", "small.iso"), temporary.root.list()?.sorted())
    }

    @Test
    fun `tells what is wrong with damaged files`() {
        for ((key, value) in expected.filterKeys { it.startsWith("damage ") }) {
            val parts = key.split(' ')
            var bytes = Samples.resource(parts[1])
            if (parts[2] == "cut") bytes = bytes.copyOf(parts[3].toInt()) else parts[2].split(',').forEach { change -> change.split(':').let { bytes[it[0].toInt()] = it[1].toInt().toByte() } }
            val file = DiskFile(temporary.root.with("damaged.cso", bytes))
            val result = attempt { Samples.describe(listOf(CompressedIso.decompress(file, folder, "out.iso", Operation()))) }
            // The desktop program does not always name the file.
            assertEquals(key, value.replace("! The compressed image is damaged in", "! damaged.cso: The compressed image is damaged in"), result)
        }
        val bytes = Samples.resource("small0.dax").also { it.fill(0, 4, 8) }
        assertEquals("! The header of the compressed image is damaged.", attempt { CompressedIsoSource(MemorySource(bytes)).format.label })
    }

    @Test
    fun `leaves nothing behind when it is cancelled`() {
        val large = DiskFile(temporary.root.with("large.iso", Samples.mixed(2, 8_000_000)))
        val packed = CompressedIso.compress(large, folder, "large.zso", Operation(), CompressedIsoFormat.Zso, 1)
        val operation = Operation().apply { cancel() }
        assertThrows(CancellationException::class.java) { CompressedIso.compress(large, folder, "stopped.cso", operation) }
        assertThrows(CancellationException::class.java) { CompressedIso.decompress(packed, folder, "stopped.iso", operation) }
        assertEquals(listOf("large.iso", "large.zso"), temporary.root.list()?.sorted())
    }

    @Test
    fun `packs LZ4 blocks that can be read again`() {
        for (size in listOf(0, 1, 5, 12, 13, 14, 100, 2048, 65536, 262144)) {
            for (level in listOf(1, 5, 9)) {
                val plain = Samples.mixed(6, size)
                val packed = ByteArray(size + size / 200 + 32)
                val length = Lz4Encoder(maxOf(1, size), level).compress(plain, 0, size, packed, 0, packed.size)
                assertTrue("$size $level", length > 0 || size == 0)
                val back = ByteArray(size)
                assertEquals(size, Lz4Block.decompress(packed, 0, length, back, 0, size))
                assertArrayEquals(plain, back)
            }
        }
    }
}
