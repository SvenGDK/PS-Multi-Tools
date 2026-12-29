package com.psmultitools.core.io

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertThrows
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder

class DiskFolderTest {
    @get:Rule
    val temporary = TemporaryFolder()

    private val folder get() = DiskFolder(temporary.root)

    private fun names(): List<String> = temporary.root.list()!!.sorted()

    private fun textOf(name: String): String = temporary.root.resolve(name).readText()

    @Test
    fun `a new file appears when it is complete`() {
        temporary.newFile("a.txt").writeText("old")
        folder.create("a.txt").use { file ->
            file.target.write(0, "new".toByteArray())
            assertEquals("old", textOf("a.txt"))
        }
        assertEquals("old", textOf("a.txt"))
        assertEquals(listOf("a.txt"), names())

        assertEquals(3L, folder.write("a.txt", "new".toByteArray()).size)
        assertEquals("new", textOf("a.txt"))
        assertEquals(listOf("a.txt"), names())
    }

    @Test
    fun `finds free names`() {
        assertEquals("a.tar.gz", folder.uniqueName("a.tar.gz"))
        temporary.newFile("a.tar.gz")
        assertEquals("a.tar (2).gz", folder.uniqueName("a.tar.gz"))
        temporary.newFile("A.TAR (2).GZ")
        assertEquals("a.tar (3).gz", folder.uniqueName("a.tar.gz"))
        temporary.newFolder("Game 1.0")
        assertEquals("Game 1.0 (2)", folder.uniqueName("Game 1.0", isFolder = true))
    }

    @Test
    fun `does not touch the file of another app`() {
        val foreign = temporary.newFile("a.txt").apply { writeText("other app") }
        assertFalse(folder.isLocked("a.txt"))
        assertFalse(folder.isLocked("b.txt"))
        assertTrue(foreign.setReadOnly())
        assertTrue(folder.isLocked("a.txt"))
        assertThrows(UserException::class.java) { folder.create("a.txt") }
        assertThrows(UserException::class.java) { folder.requireUnlocked("a.txt") }
        assertEquals("a (2).txt", folder.uniqueName("a.txt"))
        assertTrue(foreign.setWritable(true))
        assertEquals("other app", foreign.readText())
        assertEquals(listOf("a.txt"), names())
    }

    @Test
    fun `renames without replacing another file`() {
        temporary.newFile("a.txt").writeText("a")
        temporary.newFile("b.txt").writeText("b")
        val file = folder.find("a.txt")!!
        assertThrows(UserException::class.java) { file.rename("b.txt") }
        assertEquals("A.TXT", file.rename("A.TXT").name)
        assertEquals(listOf("A.TXT", "b.txt"), names())
        assertEquals("b", textOf("b.txt"))
    }

    @Test
    fun `follows paths inside of the folder`() {
        val writer = FolderWriter(folder)
        writer.write("sce_sys/about/right.sprx", ByteArray(3))
        writer.write("sce_sys\\param.json", ByteArray(2))
        assertEquals(3L, folder.fileAt("SCE_SYS/about/right.sprx")!!.size)
        assertNull(folder.fileAt("sce_sys/about"))
        assertNull(folder.at("sce_sys/missing/file"))
        assertEquals(listOf("sce_sys", "sce_sys/about", "sce_sys/about/right.sprx", "sce_sys/param.json"), folder.walk().map { it.first }.toList())
        for (path in listOf("../a", "a/../../b", "a\\..\\b", "", "/")) assertThrows(path, UserException::class.java) { writer.create(path) }
        assertEquals(listOf("sce_sys"), names())
    }

    @Test
    fun `makes names that every drive accepts`() {
        assertEquals("a-b_c", FileNames.clean("a:b?c"))
        assertEquals("name", FileNames.clean(" name. . "))
        assertEquals("file", FileNames.clean("..."))
        assertEquals("Game", FileNames.clean("\u2066Ga\u0000me\u2069"))
        assertEquals("é", FileNames.clean("e\u0301"))
        assertEquals("x".repeat(180) + ".pkg", FileNames.clean("x".repeat(300) + ".pkg"))
        assertEquals("x" to ".pkg", FileNames.split("x.pkg"))
        assertEquals(".nomedia" to "", FileNames.split(".nomedia"))
    }
}
