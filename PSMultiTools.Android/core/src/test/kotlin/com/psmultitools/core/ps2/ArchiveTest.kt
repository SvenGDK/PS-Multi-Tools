package com.psmultitools.core.ps2

import com.psmultitools.core.discs.Samples
import com.psmultitools.core.discs.Samples.attempt
import com.psmultitools.core.discs.Samples.with
import com.psmultitools.core.io.DiskFile
import com.psmultitools.core.io.DiskFolder
import com.psmultitools.core.io.Operation
import com.psmultitools.core.io.StorageFile
import java.io.File
import java.util.concurrent.CancellationException
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertThrows
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder

/** PAK and STAR archives are the same as those of the desktop program, byte for byte. */
class ArchiveTest {
    @get:Rule
    val temporary = TemporaryFolder()

    private val expected = Samples.expected("ps2.txt.gz")
    private val folder get() = DiskFolder(temporary.root)

    // --- PAK ---

    @Test
    fun `creates and reads PAK archives`() {
        for ((name, key) in mapOf("one" to "pak", "up" to "pakup")) {
            val root = writeFiles("files $name", expected.getValue("$key.files"))
            val manifest = DiskFile(temporary.root.with("$name.txt", PakArchive.encodeManifest(expected.getValue("$key.manifest"))))
            val (operation, log) = Samples.logged()
            // The names of the second archive start in the folder "start", which is found by itself.
            val archive = PakArchive.create(PakArchive.readManifest(manifest), root, folder, "$name.pak", operation)
            assertEquals(name, expected["pak.$name.created"], Samples.describe(listOf(archive)))
            assertEquals(name, expected["pak.$name.log"], log.joinToString("\n"))
            check(name, archive)
        }
        check("plain", DiskFile(temporary.root.with("plain.pak", Samples.resource("plain.pak"))))
    }

    private fun check(name: String, archive: StorageFile) = PakArchive.open(archive).use { pak ->
        val entries = pak.entries.joinToString("\n") { "${it.path}|${it.ident}|${it.offset}|${it.size}|${it.crc32Text}|${if (it.isEncrypted) "True" else "False"}" }
        assertEquals(name, expected["pak.$name.entries"], "${pak.blockSize}\n$entries")
        assertEquals(name, expected["pak.$name.manifest"], pak.createManifest())
        assertEquals(name, expected["pak.$name.base"], pak.baseFolder.ifEmpty { "." })
        assertEquals(name, expected["pak.$name.targets"], pak.targets().joinToString("\n"))
        val target = temporary.newFolder("target $name")
        val (operation, log) = Samples.logged()
        val errors = pak.extract(DiskFolder(target), operation, if (name == "one") setOf(0, 3, 4, 9, 10) else null)
        assertEquals(name, expected["pak.$name.extracted"], "$errors\n${listing(target)}\n${log.joinToString("\n")}")
    }

    @Test
    fun `reads manifests`() {
        val root = writeFiles("root", "a.bin|1|10\nb.bin|2|20")
        for (i in generateSequence(0) { it + 1 }.takeWhile { "manifest.$it.text" in expected }) {
            val file = DiskFile(temporary.root.with("list.txt", PakArchive.encodeManifest(expected.getValue("manifest.$i.text"))))
            assertEquals(expected["manifest.$i.read"], attempt { PakArchive.readManifest(file).joinToString("|") { "${it.path}>${it.ident}" } })
            val created = attempt { Samples.sha1(PakArchive.create(PakArchive.readManifest(file), root, folder, "x.pak", Operation()).open()) }
            assertEquals("manifest $i", expected["manifest.$i.create"], created.replace(root.location, "ROOT"))
        }
        val text = "Ümläut.bin;ABCD\nb.bin;EFGH"
        val texts = mapOf(
            "utf8" to ("\uFEFF" + text).toByteArray(), "utf16" to byteArrayOf(-1, -2) + text.toByteArray(Charsets.UTF_16LE),
            "utf16be" to byteArrayOf(-2, -1) + text.toByteArray(Charsets.UTF_16BE),
        )
        for ((name, data) in texts) {
            assertEquals(name, expected["manifest.$name"], PakArchive.readManifest(DiskFile(temporary.root.with("list.txt", data))).joinToString("|") { "${it.path}>${it.ident}" })
        }
    }

    @Test
    fun `tells what is wrong with damaged PAK archives`() {
        for ((key, value) in expected.filterKeys { it.startsWith("pakbad ") }) {
            val file = DiskFile(temporary.root.with("damaged.pak", damage("plain.pak", key.substringAfter(' '))))
            val target = temporary.newFolder()
            val result = attempt { PakArchive.open(file).use { "${it.extract(DiskFolder(target), Operation())} ${listing(target)}" } }
            assertEquals(key, value, result)
        }
    }

    /** A damaged archive can have a file without a name. Its path is the one of a folder, also when the archive has names above its folder. */
    @Test
    fun `names archives with files without a name`() {
        for ((other, name) in listOf("b.bin" to "", "b.bin" to "/", "b.bin" to "a/..", "../FONT/b.bin" to "", "../FONT/b.bin" to "\\", "../FONT/b.bin" to "..")) {
            val data = Samples.resource("plain.pak")
            for ((i, path) in listOf(name, other).withIndex()) {
                val place = 16 + i * 0x120 + 0x20
                data.fill(0, place, place + 0x100)
                data[place] = path.length.toByte()
                path.toByteArray().copyInto(data, place + 1)
            }
            val file = DiskFile(temporary.root.with("damaged.pak", data))
            val target = temporary.newFolder()
            PakArchive.open(file).use { archive ->
                assertEquals(listOf(name, other), archive.entries.take(2).map { it.path })
                assertEquals("$other, $name", "! The list of files in damaged.pak is damaged.", attempt { archive.extract(DiskFolder(target), Operation()).toString() })
            }
            assertEquals(0, target.list()!!.size)
        }
    }

    @Test
    fun `finds the files of a manifest with names above their folder`() {
        val sources = listOf(PakSource("main.bin", "MAIN"), PakSource("..\\FONT\\A.FNT", "FONT"))
        val root = writeFiles("root", "Other/main.bin|1|5\nDisc/main.bin|2|6\nDisc2/FONT/A.FNT|3|7")
        fun create(name: String) = attempt { PakArchive.open(PakArchive.create(sources, root, folder, name, Operation())).use { pak -> pak.entries.joinToString { it.size.toString() } } }
        assertEquals("! Some names in the manifest begin with \"..\". Choose the folder that contains all files.", create("Disc.pak"))
        root.file.with("font/a.fnt", ByteArray(8))
        // The folder with the name of the archive counts first, then the others.
        assertEquals("6, 8", create("Disc.pak"))
        assertTrue(create("Third.pak") in listOf("5, 8", "6, 8"))
        val above = listOf(PakSource("../".repeat(9) + "a", "ABCD"))
        assertEquals("! Third.pak contains names that point outside of the target folder.", attempt { PakArchive.create(above, root, folder, "Third.pak", Operation()).name })
    }

    // --- STAR ---

    @Test
    fun `creates, reads and extracts STAR packages`() {
        val root = writeFiles("star", expected.getValue("star.files"))
        val (operation, log) = Samples.logged()
        val (star, count) = StarArchive.create(root, folder, "Update.star", operation)
        assertEquals(expected["star.created"], "$count\n${Samples.describe(listOf(star))}\n${log.joinToString("\n")}")
        assertEquals(expected["star.entries"], StarArchive.read(star).joinToString("\n") { "${it.path}|${it.offset}|${it.size}|${it.sha1}" })
        log.clear()
        val target = temporary.newFolder()
        val extracted = StarArchive.extract(star, DiskFolder(target), operation, setOf(0, 2, 5, 6, 15))
        assertEquals(expected["star.extracted"], "$extracted\n${listing(target)}\n${log.joinToString("\n")}")
    }

    @Test
    fun `tells what is wrong with damaged STAR packages`() {
        for ((key, value) in expected.filterKeys { it.startsWith("starbad ") }) {
            val file = DiskFile(temporary.root.with("damaged.star", damage("small.star", key.substringAfter(' '))))
            val target = temporary.newFolder()
            val entries = attempt { StarArchive.read(file).joinToString("\n") { "${it.path}|${it.size}" } }
            assertEquals(key, value, entries + "\n" + attempt { "${StarArchive.extract(file, DiskFolder(target), Operation())} ${listing(target)}" })
        }
    }

    @Test
    fun `refuses long paths and leaves the package itself out`() {
        fun create(length: Int): String {
            val root = temporary.newFolder()
            root.with("a".repeat(120) + "/" + "b".repeat(length), ByteArray(1))
            return attempt { StarArchive.create(DiskFolder(root), folder, "long.star", Operation()).second.toString() }
        }
        assertEquals(expected["star.long"], create(127))
        assertEquals(expected["star.longest"], create(126))
        val root = DiskFolder(temporary.newFolder("root"))
        assertEquals(expected["star.empty"], attempt { StarArchive.create(root, folder, "x.star", Operation()).first.name }.replace(root.location, "FOLDER"))
        root.file.with("a.bin", ByteArray(5))
        val first = Samples.sha1(StarArchive.create(root, root, "Root.star", Operation()).first.open())
        assertEquals(first, Samples.sha1(StarArchive.create(root, root, "Root.star", Operation()).first.open()))
    }

    // --- Both ---

    @Test
    fun `suggests names and tells the results`() {
        val star = DiskFile(temporary.root.with("Update.star", Samples.resource("small.star")))
        val pak = DiskFile(temporary.root.with("Disc.pak", Samples.resource("plain.pak")))
        assertEquals("Update_extracted", StarJobs.folderName(star.name))
        assertEquals("Update.star", StarJobs.archiveName("Update_extracted"))
        assertEquals("_extracted.star", StarJobs.archiveName("_extracted"))
        assertEquals("Disc_extracted Disc.txt Disc.pak", "${PakJobs.folderName(pak.name)} ${PakJobs.manifestName(pak.name)} ${PakJobs.archiveName("Disc.txt")}")
        assertEquals(listOf("a.bin", "b/c.bin", "metadata.xml"), StarJobs.read(star).map { it.path })
        assertEquals(listOf("KIN0", "KIN1", "KIN2"), PakJobs.read(pak).map { it.kind })

        val target = DiskFolder(temporary.newFolder("target"))
        assertNull(StarJobs.existing(star, target, null, Operation()))
        assertEquals("1 file was extracted and checked.", StarJobs.extract(star, target, setOf(1), Operation()).message)
        assertEquals("c.bin is already in the output folder.", StarJobs.existing(star, target, null, Operation())?.question)
        assertNull(StarJobs.existing(star, target, setOf(0, 2), Operation()))
        assertEquals("3 files were extracted and checked.", StarJobs.extract(star, target, null, Operation()).message)
        assertEquals("3 of these files are already in ${target.location}.", StarJobs.existing(star, target, null, Operation())?.question)
        assertEquals("again.star with 3 files was created.", StarJobs.create(target, folder, "again.star", Operation()).message)
        assertEquals(Samples.sha1(star.open()), Samples.sha1(DiskFile(File(temporary.root, "again.star")).open()))

        val result = PakJobs.extract(pak, target, null, Operation())
        assertEquals("3 files were extracted. 1 of them has a wrong checksum. The archive is damaged. The log shows which one.", result.message)
        assertTrue(result.isWarning)
        assertEquals("1 file was extracted.", PakJobs.extract(pak, target, setOf(0), Operation()).message)
        assertEquals("Disc.txt was saved.", PakJobs.saveManifest(pak, folder, "Disc.txt").message)
        assertEquals("file0.bin;KIN0\nfile1.bin;KIN1\n/abs/né:w.bin;KIN2\n", File(temporary.root, "Disc.txt").readText(Charsets.ISO_8859_1))
        val manifest = DiskFile(temporary.root.with("New.txt", "file0.bin;KIN0\nfile1.bin;KIN1\n".toByteArray()))
        assertEquals("New.pak with 2 files was created.", PakJobs.create(manifest, target, folder, "New.pak", Operation()).message)
    }

    @Test
    fun `does not replace the archive with one of its files`() {
        val root = temporary.newFolder("root").also { it.with("Same.star", ByteArray(3)) }
        val star = StarArchive.create(DiskFolder(root), folder, "Same.star", Operation()).first
        assertEquals("! The new files would have the same names as the source files. Choose another name or folder.", attempt { StarArchive.extract(star, folder, Operation()).toString() })
        root.with("Same.pak", ByteArray(3))
        val pak = PakArchive.create(listOf(PakSource("Same.pak", "ABCD")), DiskFolder(root), folder, "Same.pak", Operation())
        assertEquals("! The new files would have the same names as the source files. Choose another name or folder.", attempt { PakArchive.open(pak).use { it.extract(folder, Operation()) }.toString() })
    }

    @Test
    fun `leaves nothing behind when it is cancelled`() {
        val root = writeFiles("root", "a.bin|1|10\nb.bin|2|600000")
        val target = temporary.newFolder("target")
        val sources = listOf(PakSource("a.bin", "AAAA"), PakSource("b.bin", "BBBB"))
        for (work in listOf<(Operation) -> Unit>({ StarArchive.create(root, DiskFolder(target), "x.star", it) }, { PakArchive.create(sources, root, DiskFolder(target), "x.pak", it) })) {
            lateinit var operation: Operation
            operation = Operation { operation.cancel() }
            assertThrows(CancellationException::class.java) { work(operation) }
            assertEquals(0, target.list()!!.size)
        }
    }

    /** Creates files from lines "path|seed|size". */
    private fun writeFiles(name: String, list: String): DiskFolder {
        val root = temporary.newFolder(name)
        for (line in list.split('\n')) line.split('|').let { root.with(it[0], Samples.noise(it[1].toInt(), it[2].toInt())) }
        return DiskFolder(root)
    }

    private fun damage(name: String, change: String): ByteArray {
        val bytes = Samples.resource(name)
        if (change.startsWith("cut")) return bytes.copyOf(change.substringAfter(' ').toInt())
        for (one in change.split(',')) one.split(':').let { bytes[it[0].toInt()] = it[1].toInt().toByte() }
        return bytes
    }

    private fun listing(root: File): String = root.walkTopDown().filter { it.isFile }.map { it.relativeTo(root).invariantSeparatorsPath to it }.sortedBy { it.first }
        .joinToString("\n") { (path, file) -> "$path|${file.length()}|${Samples.sha1(file.readBytes()).take(12)}" }
}
