package com.psmultitools.core.archives

import com.psmultitools.core.io.DiskFile
import com.psmultitools.core.io.DiskFolder
import com.psmultitools.core.io.Operation
import com.psmultitools.core.io.UserException
import org.apache.commons.compress.archivers.sevenz.SevenZMethod
import org.apache.commons.compress.archivers.sevenz.SevenZOutputFile
import org.apache.commons.compress.archivers.tar.TarArchiveEntry
import org.apache.commons.compress.archivers.tar.TarArchiveOutputStream
import org.apache.commons.compress.archivers.tar.TarConstants
import org.apache.commons.compress.archivers.zip.ZipArchiveEntry
import org.apache.commons.compress.archivers.zip.ZipArchiveOutputStream
import org.apache.commons.compress.compressors.bzip2.BZip2CompressorOutputStream
import org.apache.commons.compress.compressors.xz.XZCompressorOutputStream
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertThrows
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import java.io.ByteArrayOutputStream
import java.io.File
import java.io.OutputStream
import java.util.concurrent.CancellationException
import java.util.zip.GZIPOutputStream

class ArchiveExtractorTest {
    @get:Rule
    val temporary = TemporaryFolder()

    private val operation = Operation()
    private val files = linkedMapOf("Tool/readme.txt" to "Read me".toByteArray(), "Tool/data/größe 日本.bin" to ByteArray(700_000) { (it * it / 7).toByte() }, "empty.dat" to ByteArray(0))
    private val target get() = File(temporary.root, "out")

    private fun file(name: String, write: (OutputStream) -> Unit) = DiskFile(File(temporary.root, name).also { file -> file.outputStream().use(write) })

    private fun extract(archive: DiskFile): Int = ArchiveExtractor.extract(archive, DiskFolder(target), operation)

    private fun check(count: Int) {
        assertEquals(files.size, count)
        files.forEach { (name, data) -> assertArrayEquals(name, data, File(target, name).readBytes()) }
        assertEquals(files.keys, target.walk().filter { it.isFile }.map { it.relativeTo(target).invariantSeparatorsPath }.toSet())
    }

    private fun zip(name: String, entries: Map<String, ByteArray>, change: (ZipArchiveEntry) -> Unit = {}) = file(name) { output ->
        ZipArchiveOutputStream(output).run {
            entries.forEach { (path, data) ->
                putArchiveEntry(ZipArchiveEntry(path).also { it.time = 1_700_000_000_000; change(it) })
                write(data)
                closeArchiveEntry()
            }
            finish()
        }
    }

    private fun tar(output: OutputStream, prefix: String = "") = TarArchiveOutputStream(output, "UTF-8").run {
        setLongFileMode(TarArchiveOutputStream.LONGFILE_POSIX)
        putArchiveEntry(TarArchiveEntry("${prefix}Tool/"))
        closeArchiveEntry()
        files.forEach { (path, data) ->
            putArchiveEntry(TarArchiveEntry(prefix + path).also { it.size = data.size.toLong() })
            write(data)
            closeArchiveEntry()
        }
        putArchiveEntry(TarArchiveEntry("link", TarConstants.LF_SYMLINK).also { it.linkName = "/etc/passwd" })
        closeArchiveEntry()
        finish()
    }

    @Test
    fun `extracts a zip archive with its times`() {
        check(extract(zip("Tool.zip", files)))
        assertEquals(1_700_000_000_000, File(target, "Tool/readme.txt").lastModified())
    }

    @Test
    fun `extracts 7z archives with every usual method`() {
        for (method in listOf(SevenZMethod.LZMA2, SevenZMethod.LZMA, SevenZMethod.BZIP2, SevenZMethod.DEFLATE, SevenZMethod.COPY)) {
            val archive = File(temporary.root, "Tool $method.7z")
            SevenZOutputFile(archive).use { output ->
                output.setContentCompression(method)
                files.forEach { (path, data) ->
                    output.putArchiveEntry(output.createArchiveEntry(File(temporary.root, "missing"), path))
                    output.write(data)
                    output.closeArchiveEntry()
                }
            }
            check(extract(DiskFile(archive)))
            assertTrue(target.deleteRecursively())
        }
    }

    @Test
    fun `extracts tar archives without their links`() {
        val plain = ByteArrayOutputStream().also { tar(it, "./") }.toByteArray()
        val archives = listOf(
            file("a.tar") { it.write(plain) },
            file("a.tar.gz") { output -> GZIPOutputStream(output).use { it.write(plain) } },
            file("a.TGZ") { output -> GZIPOutputStream(output).use { it.write(plain) } },
            file("a.tar.bz2") { output -> BZip2CompressorOutputStream(output).use { it.write(plain) } },
            file("a.txz") { output -> XZCompressorOutputStream(output).use { it.write(plain) } },
        )
        for (archive in archives) {
            check(extract(archive))
            assertTrue(target.deleteRecursively())
        }
    }

    @Test
    fun `extracts a single file`() {
        val data = ByteArray(300_000) { (it / 100).toByte() }
        assertEquals(1, extract(file("backup.bin.gz") { output -> GZIPOutputStream(output).use { it.write(data) } }))
        assertArrayEquals(data, File(target, "backup.bin").readBytes())
    }

    @Test
    fun `refuses paths outside of the folder`() {
        val error = assertThrows(UserException::class.java) { extract(zip("bad.zip", mapOf("../../evil.txt" to byteArrayOf(1)))) }
        assertTrue(error.message!!, "outside" in error.message!!)
        assertFalse(File(temporary.root, "evil.txt").exists())
    }

    @Test
    fun `damaged and unknown archives have a reason and leave no partial files`() {
        val data = zip("Tool.zip", files).file.readBytes()
        for (i in 2000 until 40_000) data[i] = 0x33
        assertThrows(UserException::class.java) { extract(file("damaged.zip") { it.write(data) }) }
        assertFalse(File(target, "Tool/data/größe 日本.bin").exists())
        for (name in listOf("text.zip", "text.7z", "text.tar.gz", "text.xz")) {
            val error = assertThrows(name, UserException::class.java) { extract(file(name) { it.write("no archive".repeat(100).toByteArray()) }) }
            assertEquals("$name is damaged or uses an unknown compression method.", error.message)
        }
        assertThrows(UserException::class.java) { extract(file("text.rar") { it.write(1) }) }
    }

    @Test
    fun `a cancelled extraction stops`() {
        val cancelled = Operation().also { it.cancel() }
        assertThrows(CancellationException::class.java) { ArchiveExtractor.extract(zip("Tool.zip", files), DiskFolder(target), cancelled) }
    }

    @Test
    fun `knows archives by their names`() {
        assertEquals(listOf(true, true, true, true, false, false), listOf("a.zip", "a.7z", "a.tar.gz", "a.XZ", "a.rar", "a.pkg").map(ArchiveExtractor::isArchive))
        assertEquals(listOf("a.b", "Tool", "x"), listOf("a.b.zip", "Tool.tar.gz", "x.gz").map(ArchiveExtractor::folderName))
    }
}
