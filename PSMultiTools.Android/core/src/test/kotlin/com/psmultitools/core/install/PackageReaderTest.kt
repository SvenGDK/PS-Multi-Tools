package com.psmultitools.core.install

import com.psmultitools.core.io.Operation
import com.psmultitools.core.io.StorageFile
import com.psmultitools.core.io.UserException
import com.psmultitools.core.io.readAll
import com.psmultitools.core.net.TestAnswer
import com.psmultitools.core.net.TestHttpServer
import com.psmultitools.core.packages.MemoryFile
import com.psmultitools.core.packages.SplitSamples
import com.psmultitools.core.packages.TestData
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertThrows
import org.junit.Assert.assertTrue
import org.junit.Test

class PackageReaderTest {
    private val operation = Operation()
    private val ps4 = TestData.read("ps4.pkg")

    private fun file(name: String, data: ByteArray): StorageFile = MemoryFile(name, data)

    private fun read(vararg files: StorageFile) = PackageReader.fromFiles(files.toList(), operation)

    private fun server(hasRanges: Boolean = true) = TestHttpServer { request ->
        when {
            request.path != "/files/My%20Game.pkg" -> TestAnswer(404, "")
            hasRanges -> TestHttpServer.file(request, ps4)
            else -> TestAnswer(200, ps4, "application/octet-stream")
        }
    }

    @Test
    fun `reads what a console needs to know`() {
        val item = read(file("Sample.pkg", ps4)).packages.single()
        assertEquals("Sample Game \u2122 2", item.title)
        assertEquals("Sample.pkg", item.fileName)
        assertEquals(ps4.size.toLong(), item.size)
        assertEquals("EP0001-CUSA12345_00-SAMPLEGAME000001", item.contentId)
        assertEquals("GD", item.contentType)
        assertEquals("Game, Version 01.03", item.kindText)
        assertFalse(item.isForPs5)
        assertNull(item.address)
        assertNotNull(item.icon)
        assertTrue(read(file("Sample5.pkg", TestData.read("ps5.pkg"))).packages.single().isForPs5)
    }

    @Test
    fun `joins the parts of a split package`() {
        val ps5 = SplitSamples.packages().filterKeys { it.startsWith("x") }
        val ends = listOf(0, 3 shl 20, 5 shl 20, ps4.size)
        val old = ends.zipWithNext().withIndex().associate { (i, part) -> "Game_$i.pkg" to ps4.copyOfRange(part.first, part.second) }
        val found = read(*(ps5 + old).map { (name, data) -> file(name, data) }.reversed().toTypedArray())
        assertEquals(emptyList<String>(), found.problems)
        assertEquals(setOf("x.pkg", "Game.pkg"), found.packages.mapTo(HashSet()) { it.fileName })
        for ((name, expected) in listOf("x.pkg" to ps5.values.reduce { all, part -> all + part }, "Game.pkg" to ps4)) {
            val item = found.packages.single { it.fileName == name }
            assertEquals(expected.size.toLong(), item.size)
            assertArrayEquals(expected, item.open!!().use { it.readAll() })
        }
    }

    @Test
    fun `joins a package with two files`() {
        val data = TestData.read("ps5.pkg").copyOf(0xF0000)
        val found = read(file("Tube_sc.pkg", data.copyOfRange(0xD0000, data.size)), file("Tube.pkg", data.copyOf(0xD0000)))
        assertEquals(emptyList<String>(), found.problems)
        val item = found.packages.single()
        assertEquals("Tube.pkg" to data.size.toLong(), item.fileName to item.size)
        assertArrayEquals(data, item.open!!().use { it.readAll() })
    }

    @Test
    fun `asks for the other parts`() {
        val part = SplitSamples.packages().getValue("x_1.pkg")
        val found = read(file("x_1.pkg", part), file("Sample.pkg", ps4))
        assertEquals(listOf("Sample.pkg"), found.packages.map { it.fileName })
        assertEquals(listOf("x_1.pkg is one part of a split package. Add all of its parts at once."), found.problems)
    }

    @Test
    fun `names files that cannot be sent`() {
        val found = read(file("notes.pkg", "This is no package.".toByteArray()), file("Short.pkg", ps4.copyOf(ps4.size - (1 shl 20))))
        assertTrue(found.packages.isEmpty())
        assertEquals(2, found.problems.size)
        assertEquals("Short.pkg is incomplete: 1.00 MB is missing at the end. Download it again, or merge its parts first.", found.problems[1])
    }

    @Test
    fun `reads a package on a web server`() {
        server().use { web ->
            val address = "http://127.0.0.1:${web.port}/files/My%20Game.pkg"
            val direct = PackageReader.fromAddress(address, isRelayed = false, operation)
            assertEquals("Sample Game \u2122 2", direct.title)
            assertEquals(address, direct.address)
            assertNull(direct.open)
            assertEquals(ps4.size.toLong(), direct.size)
            val relayed = PackageReader.fromAddress(address, isRelayed = true, operation)
            assertNull(relayed.address)
            assertArrayEquals(ps4, relayed.open!!().use { it.readAll() })
        }
    }

    @Test
    fun `a server without ranges only tells name and size`() {
        server(hasRanges = false).use { web ->
            val item = PackageReader.fromAddress("http://127.0.0.1:${web.port}/files/My%20Game.pkg", isRelayed = false, operation)
            assertEquals("My Game", item.title)
            assertEquals(ps4.size.toLong(), item.size)
            assertNull(item.icon)
        }
    }

    @Test
    fun `an address without a file is an error`() {
        server().use { web ->
            assertEquals("The file is no longer available on the server.", assertThrows(UserException::class.java) { PackageReader.fromAddress("http://127.0.0.1:${web.port}/other.pkg", isRelayed = false, operation) }.message)
        }
        val unknown = PackageReader.unknown("http://ps4.example/a/Game%201.pkg?key=1")
        assertEquals("Game 1.pkg", unknown.title)
        assertEquals("http://ps4.example/a/Game%201.pkg?key=1", unknown.address)
        assertEquals("ps4.example", PackageReader.unknown("http://ps4.example/").title)
    }
}
