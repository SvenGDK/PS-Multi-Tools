package com.psmultitools.core.captures

import com.psmultitools.core.formats.SfoFile
import com.psmultitools.core.io.DiskFolder
import com.psmultitools.core.io.Operation
import com.psmultitools.core.io.UserException
import com.psmultitools.core.net.ConsoleFtp
import com.psmultitools.core.net.TestFtpServer
import org.junit.After
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertThrows
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import java.io.File
import java.time.LocalDateTime
import java.time.ZoneId
import kotlin.random.Random

class ConsoleCapturesTest {
    @get:Rule
    val temporary = TemporaryFolder()

    private val operation = Operation()
    private val server = TestFtpServer()
    private val ftp = ConsoleFtp.connect(server.address, operation)
    private val hdr = Random(1).nextBytes(90_000)
    private val picture = Random(2).nextBytes(70_000)
    private val video = Random(3).nextBytes(400_000)
    private val root = "/user/av_contents"

    @After
    fun close() {
        ftp.close()
        server.close()
    }

    private fun fill() {
        server.put("$root/photo/NPXS40087/PPSA01234/0ff/20260131_201500_00526534.jxr", hdr)
        server.put("$root/photo/NPXS40087/PPSA01234/0ff/20260201_090000_00526535.jpg", picture)
        server.put("$root/video/NPXS40087/CUSA00002/1a3/20260130_100000_00000007.webm", video)
        server.put("$root/photo/NPXS40087/NPXS40002/000/20251224_180000_00000001.jpg", picture)
        server.put("$root/photo/NPXS40087/PPSA01234/0ff/notes.txt", "no picture")
        server.put("$root/thumbnails/photo/NPXS40087/PPSA01234/0ff/20260131_201500_00526534.jxr.jxr", "small hdr")
        server.put("$root/thumbnails/photo/NPXS40087/PPSA01234/0ff/20260201_090000_00526535.jpg.jpeg", "small jpg")
        server.put("/user/appmeta/PPSA01234/param.json", "{\"titleId\":\"PPSA01234\",\"localizedParameters\":{\"defaultLanguage\":\"en-US\",\"en-US\":{\"titleName\":\"Space: Racer\"}}}")
        server.put("/user/appmeta/CUSA00002/param.sfo", SfoFile().apply { set("TITLE", "Old\nGame") }.toBytes())
    }

    @Test
    fun `lists captures with the newest first`() {
        fill()
        val captures = ConsoleCaptures.list(ftp, operation)
        assertEquals(listOf("20260201_090000_00526535.jpg", "20260131_201500_00526534.jxr", "20260130_100000_00000007.webm", "20251224_180000_00000001.jpg"), captures.map { it.name })
        assertEquals(listOf("PPSA01234", "PPSA01234", "CUSA00002", ""), captures.map { it.titleId })
        assertEquals(listOf(false, true, false, false), captures.map { it.isHdr })
        assertEquals(listOf(false, false, true, false), captures.map { it.isVideo })
        assertEquals(LocalDateTime.of(2026, 1, 31, 20, 15), captures[1].taken)
        assertEquals(hdr.size.toLong(), captures[1].size)
    }

    @Test
    fun `a console without captures has an empty list`() {
        server.folder("/user")
        assertEquals(emptyList<Capture>(), ConsoleCaptures.list(ftp, operation))
    }

    @Test
    fun `reads the names of games`() {
        fill()
        server.put("/user/appmeta/PPSA09999/param.json", "damaged")
        assertEquals(mapOf("PPSA01234" to "Space: Racer", "CUSA00002" to "Old Game"), ConsoleCaptures.names(ftp, listOf("PPSA01234", "CUSA00002", "PPSA09999", "PPSA00000", "", "PPSA01234"), operation))
    }

    @Test
    fun `finds the previews`() {
        fill()
        val (jpg, jxr, webm, menu) = ConsoleCaptures.list(ftp, operation)
        assertEquals("small jpg", ConsoleCaptures.preview(ftp, jpg, operation)!!.decodeToString())
        assertEquals("small hdr", ConsoleCaptures.preview(ftp, jxr, operation)!!.decodeToString())
        assertNull(ConsoleCaptures.preview(ftp, webm, operation))
        // A picture stands in for its missing preview.
        assertArrayEquals(picture, ConsoleCaptures.preview(ftp, menu, operation))
    }

    @Test
    fun `copies into one folder for each game and only once`() {
        fill()
        val captures = ConsoleCaptures.list(ftp, operation)
        val target = DiskFolder(temporary.root)
        fun copy() = ConsoleCaptures.copy(ftp, captures, target, operation, { it.titleId.ifEmpty { "Menu" } }) { "jpg of ${it.size}".toByteArray() }
        val first = copy()
        assertEquals(4, first.copied)
        assertEquals(0, first.existing)
        assertTrue(first.failures.isEmpty())
        assertEquals("jpg of ${hdr.size}", File(temporary.root, "PPSA01234/20260131_201500_00526534.jpg").readText())
        assertArrayEquals(video, File(temporary.root, "CUSA00002/20260130_100000_00000007.webm").readBytes())
        assertArrayEquals(picture, File(temporary.root, "Menu/20251224_180000_00000001.jpg").readBytes())
        assertEquals(LocalDateTime.of(2026, 1, 30, 10, 0).atZone(ZoneId.systemDefault()).toInstant().toEpochMilli(), File(temporary.root, "CUSA00002/20260130_100000_00000007.webm").lastModified())
        server.commands.clear()
        val second = copy()
        assertEquals(0, second.copied)
        assertEquals(4, second.existing)
        assertEquals(4, second.files.size)
        assertFalse(server.commands.any { it.startsWith("RETR") })
    }

    @Test
    fun `replaces an incomplete copy but no picture that the user has changed`() {
        server.put("$root/video/NPXS40087/CUSA00002/1a3/20260130_100000_00000007.mp4", video.copyOf(1000))
        server.put("$root/photo/NPXS40087/CUSA00002/0ff/20260130_110000_00000008.jpg", picture)
        val target = DiskFolder(temporary.root)
        fun copy() = ConsoleCaptures.copy(ftp, ConsoleCaptures.list(ftp, operation), target, operation, { it.titleId }, null)
        assertEquals(2, copy().copied)
        // The console has finished the video in the meantime.
        server.put("$root/video/NPXS40087/CUSA00002/1a3/20260130_100000_00000007.mp4", video)
        val changed = File(temporary.root, "CUSA00002/20260130_110000_00000008.jpg").apply { writeText("smaller") }
        val second = copy()
        assertEquals(1, second.copied)
        assertEquals(1, second.existing)
        assertArrayEquals(video, File(temporary.root, "CUSA00002/20260130_100000_00000007.mp4").readBytes())
        assertEquals("smaller", changed.readText())
    }

    @Test
    fun `keeps the files of the console when it should`() {
        fill()
        val captures = ConsoleCaptures.list(ftp, operation).filter { it.isHdr }
        ConsoleCaptures.copy(ftp, captures, DiskFolder(temporary.root), operation, { "All" }, toJpg = null)
        assertArrayEquals(hdr, File(temporary.root, "All/20260131_201500_00526534.jxr").readBytes())
    }

    @Test
    fun `goes on after a file that cannot be copied`() {
        fill()
        val captures = ConsoleCaptures.list(ftp, operation)
        server.refused += captures[0].path
        val result = ConsoleCaptures.copy(ftp, captures, DiskFolder(temporary.root), operation, { "All" }) { if (it.size == hdr.size) throw UserException("The picture is damaged.") else it }
        assertEquals(2, result.copied)
        assertEquals(listOf(captures[0].path, captures[1].path), result.failures.map { it.path })
        assertEquals("The picture is damaged.", result.failures[1].reason)
        assertEquals(setOf("20260130_100000_00000007.webm", "20251224_180000_00000001.jpg"), File(temporary.root, "All").list()!!.toSet())
    }

    @Test
    fun `a lost console ends the copy`() {
        fill()
        val captures = ConsoleCaptures.list(ftp, operation)
        server.close()
        ftp.close()
        assertThrows(UserException::class.java) { ConsoleCaptures.copy(ftp, captures, DiskFolder(temporary.root), operation, { "All" }, toJpg = null) }
    }
}
