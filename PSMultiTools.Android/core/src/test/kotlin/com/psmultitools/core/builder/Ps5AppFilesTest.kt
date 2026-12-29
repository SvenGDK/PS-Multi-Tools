package com.psmultitools.core.builder

import com.psmultitools.core.io.Operation
import com.psmultitools.core.media.MemoryFolder
import com.psmultitools.core.media.errorOf
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertThrows
import org.junit.Test
import java.util.concurrent.CancellationException

class Ps5AppFilesTest {
    private val param = """{ "contentId": "UP9000-PPSA00000_00-PROSPERO00000000", "contentVersion": "01.002.003" }"""

    /** Files as "path=content". Without a content it is some text, and "/" at the end stands for a folder. */
    private fun folder(vararg files: String): MemoryFolder {
        val root = MemoryFolder("App")
        for (file in listOf("sce_sys/param.json=$param", *files)) {
            val parts = file.substringBefore('=').split('/')
            val folder = parts.dropLast(1).fold(root) { folder, name -> folder.folder(name) as MemoryFolder }
            if (parts.last().isNotEmpty()) folder.put(parts.last(), file.substringAfter('=', "text").toByteArray())
        }
        return root
    }

    private fun read(vararg files: String) = Ps5AppFiles.of(folder(*files), Operation())

    private fun pathsOf(vararg files: String) = read(*files).tree.files.map { it.path }.filter { it != Ps5AppFiles.PARAM }

    @Test
    fun `count and size are those of all files`() {
        val files = read("a.txt=12345", "b/c.txt=678")
        assertEquals(3, files.count)
        assertEquals(8L + param.length, files.size)
        assertEquals("01.002.003", files.readParam().contentVersion)
    }

    @Test
    fun `a folder without param json is no app`() {
        assertEquals("There is no sce_sys/param.json in Other. Choose the folder of an app or game.", errorOf { Ps5AppFiles.of(MemoryFolder("Other"), Operation()) })
    }

    @Test
    fun `backups and generated files stay out`() {
        assertEquals(
            listOf("a.txt", "b/c.txt"),
            pathsOf(
                "a.txt", "b/c.txt", "eboot.bin.bak", "eboot.bin.esbak", "b/lib.prx.BAK", "b/lib.sprx.psbak", "app.gp5", "sce_suppl/x/y.xml", "encrypted/a.pkg_0", "encrypted/deep/b.pkg_1",
                "sce_sys/license.dat", "sce_sys/param.sfo", "sce_sys/about/right.sprx", "sce_sys/deep/about/x.dat", "sce_sys/playgo-chunk.dat",
            ),
        )
        // Only files of a dump can be left out with their folder.
        assertEquals(listOf("encrypted/a.pkg_0", "encrypted/level.dat"), pathsOf("encrypted/a.pkg_0", "encrypted/level.dat"))
        assertEquals(listOf("decrypted/level.dat"), pathsOf("decrypted/level.dat"))
        assertEquals(listOf("data/sce_suppl/a.txt"), pathsOf("data/sce_suppl/a.txt"))
    }

    @Test
    fun `pictures of the console are used when the originals are missing`() {
        assertEquals(
            listOf("sce_sys/icon0.png", "sce_sys/keystone", "sce_sys/pic0.dds"),
            pathsOf("sce_sys/icon0.png", "sce_sys/icon0.dds", "sce_sys/PIC0.DDS", "sce_sys/keystone", "sce_sys/deep/pic1.dds"),
        )
    }

    @Test
    fun `system files are found in all spellings`() {
        val root = MemoryFolder("App")
        (root.folder("SCE_SYS") as MemoryFolder).put("Param.json", param.toByteArray())
        val files = Ps5AppFiles.of(root, Operation())
        assertEquals("UP9000-PPSA00000_00-PROSPERO00000000", files.readParam().contentId)
    }

    @Test
    fun `readable copies only take the place of encrypted programs`() {
        val encrypted = SamplePrograms.make("self:app:encrypted:3000", 1)
        val right = SamplePrograms.make("self:app:right:3000", 2)
        val copy = SamplePrograms.make("elf:app:3000", 3)
        val root = folder("eboot.bin", "Media/Lib.prx", "decrypted/eboot.bin", "decrypted/media/lib.prx", "decrypted/other.prx")
        root.file("eboot.bin").data = right
        root.file("Media/Lib.prx").data = encrypted
        for (path in listOf("eboot.bin", "media/lib.prx", "other.prx")) root.file("decrypted/$path").data = copy
        val files = Ps5AppFiles.of(root, Operation())
        assertEquals(listOf("Media/Lib.prx"), files.replacedPrograms)
        assertEquals(listOf("Media/Lib.prx", "eboot.bin", Ps5AppFiles.PARAM), files.tree.files.map { it.path })
        assertArrayEquals(copy, files.tree.find("media/lib.prx")!!.read())
        assertArrayEquals(right, files.tree.find("eboot.bin")!!.read())
        assertNull(files.findProblem(Operation()))

        root.entries.remove("decrypted")
        assertEquals(
            "Media/Lib.prx: The program is encrypted and cannot start.", Ps5AppFiles.of(root, Operation()).findProblem(Operation()),
        )
    }

    @Test
    fun `names that Windows does not know are refused`() {
        for (name in listOf("a:b.txt", "what?.txt", "a|b", "line\nbreak")) {
            assertEquals("\"$name\" cannot be used as a name in a package.", errorOf { read(name) })
        }
    }

    @Test
    fun `two names that only differ in their case are refused`() {
        val message = errorOf { Ps5PackageBuilder.build(read("data/a.txt", "data/A.txt"), MemoryFolder(), "a.pkg", Ps5PackageOptions(), Operation()) }
        assertEquals("'data/a.txt' and 'data/A.txt' cannot be packed together. Upper and lower case are the same in a package.", message)
    }

    @Test
    fun `reading a large folder can be cancelled`() {
        val operation = Operation().apply { cancel() }
        assertThrows(CancellationException::class.java) { Ps5AppFiles.of(folder("a/b/c.txt"), operation) }
    }
}
