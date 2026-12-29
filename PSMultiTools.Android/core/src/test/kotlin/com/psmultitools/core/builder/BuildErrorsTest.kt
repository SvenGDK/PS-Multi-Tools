package com.psmultitools.core.builder

import com.psmultitools.core.io.MemorySource
import com.psmultitools.core.io.Operation
import com.psmultitools.core.io.PendingFile
import com.psmultitools.core.io.RandomSource
import com.psmultitools.core.io.RandomTarget
import com.psmultitools.core.io.StorageFile
import com.psmultitools.core.io.StorageFolder
import com.psmultitools.core.io.UserException
import com.psmultitools.core.io.describe
import com.psmultitools.core.media.MemoryFile
import com.psmultitools.core.media.MemoryFolder
import com.psmultitools.core.media.errorOf
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertThrows
import org.junit.Assert.assertTrue
import org.junit.Test
import java.io.IOException
import java.util.concurrent.CancellationException
import java.util.concurrent.atomic.AtomicInteger

/** What happens when a build cannot come to its end. In all cases no file may be left. */
class BuildErrorsTest {
    /** A folder on a drive that gets full after some bytes. */
    private class FullFolder(private val folder: MemoryFolder, private val limit: Long) : StorageFolder by folder {
        override fun create(name: String): PendingFile {
            val file = folder.create(name)
            return object : PendingFile by file {
                override val target = object : RandomTarget by file.target {
                    override fun write(position: Long, buffer: ByteArray, offset: Int, count: Int) {
                        if (position + count > limit) throw IOException("write failed: ENOSPC (No space left on device)")
                        file.target.write(position, buffer, offset, count)
                    }
                }
            }
        }
    }

    /** A file that is not what its size says, or that cannot be read. It counts how often it is open. */
    private class OddFile(override val name: String, override val size: Long, private val open: AtomicInteger, private val read: (Long) -> Unit) :
        StorageFile by MemoryFile(name, ByteArray(0)) {
        override fun open(): RandomSource {
            open.incrementAndGet()
            val source = MemorySource(ByteArray(size.toInt()))
            return object : RandomSource by source {
                override fun read(position: Long, buffer: ByteArray, offset: Int, count: Int): Int {
                    read(position)
                    return if (position + count > END) -1 else source.read(position, buffer, offset, count)
                }

                override fun close() {
                    open.decrementAndGet()
                }
            }
        }
    }

    private val source = BuildData.folderOf(BuildData.case("mixed"))
    private val files = Ps5AppFiles.of(source, Operation())
    private val target = MemoryFolder().apply { put(NAME, byteArrayOf(1, 2, 3)) }

    private fun build(files: Ps5AppFiles, folder: StorageFolder, isPacked: Boolean, operation: Operation) =
        Ps5PackageBuilder.build(files, folder, NAME, Ps5PackageOptions(isPacked = isPacked), operation, BuildData::encrypt)

    /** The package of an earlier build is still there, and nothing else. */
    private fun checkFolder() {
        assertEquals(setOf(NAME), target.entries.keys)
        assertArrayEquals(byteArrayOf(1, 2, 3), target.file(NAME).data)
        val threads = Thread.getAllStackTraces().keys.filter { it.name == "package-builder" && it.isAlive }
        threads.forEach { it.join(5000) }
        assertFalse("Threads are left.", threads.any { it.isAlive })
    }

    @Test
    fun `cancelling ends the build at every step`() {
        val steps = listOf("Reading the files...", "Fake-signed", "Packing the files...", "Packed 30 %", "Writing the container", "Checking the package...")
        for (step in steps) {
            for (isPacked in listOf(true, false)) {
                lateinit var operation: Operation
                operation = Operation { if (it.startsWith(step)) operation.cancel() }
                assertThrows(step, CancellationException::class.java) { build(files, target, isPacked, operation) }
                checkFolder()
            }
        }
    }

    @Test
    fun `cancelling ends the work on large pictures at once`() {
        val shortcut = Ps5Shortcut().apply { link = "https://example.org"; background = SamplePng.make("1920:1080:soft:2:8:0", 1) }
        lateinit var operation: Operation
        var start = 0L
        operation = Operation {
            if (it.startsWith("Writing the container")) {
                start = System.nanoTime()
                Thread { Thread.sleep(100); operation.cancel() }.start()
            }
        }
        assertThrows(CancellationException::class.java) {
            shortcut.build(target, NAME, Ps5PackageOptions(), { _, _, _ -> throw AssertionError() }, operation, BuildData::encrypt)
        }
        assertTrue("The build ended after ${(System.nanoTime() - start) / 1_000_000} ms.", System.nanoTime() - start < 3_000_000_000)
        checkFolder()
    }

    @Test
    fun `a full drive is reported`() {
        val size = build(files, MemoryFolder(), false, Operation()).file.size
        for (isPacked in listOf(true, false)) {
            for (limit in listOf(0, 65_536, 700_000, if (isPacked) 900_000 else size - 1)) {
                val error = assertThrows("$limit", IOException::class.java) { build(files, FullFolder(target, limit), isPacked, Operation()) }
                assertEquals("The drive is full.", describe(error))
                checkFolder()
            }
        }
    }

    @Test
    fun `a build without packing needs space for all files`() {
        val folder = MemoryFolder().apply { free = files.size - 1 }
        val message = errorOf { build(files, folder, false, Operation()) }
        assertTrue(message, message.contains("space"))
        // Packed files can need less.
        build(files, folder, true, Operation())
    }

    @Test
    fun `a file that changes or cannot be read ends the build`() {
        for (isPacked in listOf(true, false)) {
            val open = AtomicInteger()
            fun app(read: (Long) -> Unit) = Ps5AppFiles.of(MemoryFolder().also { folder ->
                folder.put("eboot.bin", source.file("eboot.bin").data)
                (folder.folder("sce_sys") as MemoryFolder).put("param.json", source.file(Ps5AppFiles.PARAM).data)
                (folder.folder("data") as MemoryFolder).entries["movie.bin"] = OddFile("movie.bin", 4_000_000, open, read)
            }, Operation())
            assertEquals("'data/movie.bin' got smaller during the build.", errorOf { build(app {}, target, isPacked, Operation()) })
            checkFolder()
            val error = assertThrows(IOException::class.java) { build(app { if (it > 500_000) throw IOException("The drive was removed.") }, target, isPacked, Operation()) }
            assertEquals("The drive was removed.", error.message)
            checkFolder()
            assertEquals("Files are still open.", 0, open.get())
        }
    }

    @Test
    fun `wrong options are refused before anything is written`() {
        fun message(options: Ps5PackageOptions) = errorOf { Ps5PackageBuilder.build(files, target, NAME, options, Operation()) }
        assertEquals("The passcode needs 32 characters. It has 31.", message(Ps5PackageOptions("0".repeat(31))))
        assertEquals("The passcode can only contain digits, letters without accents, - and _.", message(Ps5PackageOptions("ä" + "0".repeat(31))))
        assertEquals(
            "The key of an add-on needs 32 hexadecimal digits (0 to 9 and a to f).", message(Ps5PackageOptions(isAddOn = true, entitlementKey = "0x" + "0".repeat(31))),
        )
        assertThrows(UserException::class.java) { Ps5PackageBuilder.build(files, target, NAME, Ps5PackageOptions(isAddOn = true, entitlementKey = "g".repeat(32)), Operation()) }
        checkFolder()
    }

    private companion object {
        const val NAME = "Test.pkg"

        /** The odd file ends here. */
        const val END = 1_000_000
    }
}
