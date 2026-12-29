package com.psmultitools.core.library

import com.psmultitools.core.ConsoleId
import com.psmultitools.core.Expected
import com.psmultitools.core.at
import com.psmultitools.core.files.value
import com.psmultitools.core.io.DiskFile
import com.psmultitools.core.io.DiskFolder
import com.psmultitools.core.io.HttpStatusException
import com.psmultitools.core.io.Operation
import com.psmultitools.core.io.PendingFile
import com.psmultitools.core.io.StorageFolder
import com.psmultitools.core.io.UserException
import com.psmultitools.core.items
import org.junit.After
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertSame
import org.junit.Assert.assertThrows
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import java.io.File
import java.io.IOException
import java.util.Base64
import java.util.concurrent.CancellationException
import java.util.concurrent.ConcurrentLinkedQueue
import java.util.concurrent.Executors
import java.util.concurrent.Future
import java.util.concurrent.TimeUnit

/** Covers and game data from the internet. The answers of the servers come from the tests. */
class CoversTest {
    @get:Rule
    val temporary = TemporaryFolder()

    private val png = Base64.getDecoder().decode("iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==")
    private val day = 24L * 60 * 60 * 1000
    private val asked = ConcurrentLinkedQueue<String>()

    /** A bit later than the real time, so files of the test are never from the future. */
    private var time = System.currentTimeMillis() + 60_000
    private lateinit var folder: File

    @Before
    fun prepare() {
        folder = temporary.newFolder("app")
    }

    @After
    fun forget() = SampleLibrary.forgetTitles()

    /** Answers with the texts of the map, null for all other addresses. */
    private fun answers(vararg answers: Pair<String, ByteArray?>): (String, Operation?) -> ByteArray? = { url, _ ->
        asked += url
        answers.toMap()[url]
    }

    private fun takeAsked(): List<String> = asked.toList().also { asked.clear() }

    private fun cache(read: (String, Operation?) -> ByteArray?) = CoverCache(DiskFolder(folder), { time }, read)

    @Test
    fun `keeps pictures and asks for missing ones again after two weeks`() {
        val a = "https://example.invalid/a.jpg"
        val b = "https://example.invalid/b.jpg"
        val covers = cache(answers(b to png))
        assertArrayEquals(png, covers.find(listOf(a, b)))
        assertEquals(listOf(a, b), takeAsked())
        assertArrayEquals(png, covers.find(listOf(a, b)))
        assertNull(covers.find(listOf(a)))
        // A new object reads the same folder, like the app after its next start.
        assertArrayEquals(png, cache(answers()).find(listOf(a, b)))
        assertNull(cache(answers()).find(emptyList()))
        assertEquals(emptyList<String>(), takeAsked())
        time += 15 * day
        assertArrayEquals(png, cache(answers(a to png)).find(listOf(a, b)))
        assertEquals(listOf(a), takeAsked())
        assertEquals(2, folder.list()!!.size)
    }

    @Test
    fun `asks again when the connection failed`() {
        val url = "https://example.invalid/a.jpg"
        for (error in listOf(IOException("lost"), HttpStatusException(500), UserException("no address"))) {
            assertNull(cache { address, _ -> asked += address; throw error }.find(listOf(url)))
        }
        assertEquals(3, takeAsked().size)
        assertEquals(0, folder.list()!!.size)
        // The system can delete the files of the cache at any time.
        val covers = cache(answers(url to png))
        assertArrayEquals(png, covers.find(listOf(url)))
        assertTrue(folder.listFiles()!!.single().delete())
        assertArrayEquals(png, covers.find(listOf(url)))
        assertEquals(2, takeAsked().size)
    }

    @Test
    fun `shows what it has loaded when nothing can be saved`() {
        val full = object : StorageFolder by DiskFolder(folder) {
            override fun create(name: String): PendingFile = throw UserException("The storage is full.")
        }
        val url = "https://example.invalid/a.jpg"
        assertArrayEquals(png, CoverCache(full, { time }, answers(url to png)).find(listOf(url)))
        val page = "<table id=table4><tr><td>Official Title</td><td>A Game</td></tr></table>".toByteArray()
        val center = PsxDataCenter(full, { time }, answers("https://psxdatacenter.com/games/U/A/SLUS-00594.html" to page))
        assertEquals("A Game", center.find(ConsoleId.PS1, "SLUS-00594", "A Game")?.title)
        assertEquals(0, folder.list()!!.size)
    }

    @Test
    fun `loads a picture once for many entries`() {
        val threads = Executors.newFixedThreadPool(12)
        try {
            val covers = cache { url, _ -> asked += url; Thread.sleep(20); png }
            val results: List<Future<ByteArray?>> = List(60) { i -> threads.submit<ByteArray?> { covers.find(listOf("https://example.invalid/${i % 10}.jpg")) } }
            for (result in results) assertArrayEquals(png, result.get(20, TimeUnit.SECONDS))
        } finally {
            threads.shutdownNow()
        }
        assertEquals(10, takeAsked().size)
    }

    @Test
    fun `stops waiting for a picture`() {
        val operation = Operation()
        val covers = cache { _, job -> operation.cancel(); job!!.throwIfCancelled(); png }
        assertThrows(CancellationException::class.java) { covers.find(listOf("https://example.invalid/a.jpg"), operation) }
        val failing = cache { _, _ -> throw IOException("The connection was closed.") }
        assertThrows(CancellationException::class.java) { failing.find(listOf("https://example.invalid/a.jpg"), operation) }
        assertEquals(0, folder.list()!!.size)
    }

    @Test
    fun `finds the icon address of a PS5 title once`() {
        val page = """<meta name="twitter:image" content="https://example.invalid/icon0.png">"""
        val covers = Ps5Covers { url, _ -> asked += url; if (url.endsWith("PPSA01234")) page else if (url.endsWith("PPSA00001")) throw IOException("lost") else null }
        repeat(3) { assertEquals("https://example.invalid/icon0.png", covers.find("PPSA01234")) }
        repeat(2) { assertNull(covers.find("PPSA09999")) }
        repeat(2) { assertNull(covers.find("PPSA00001")) }
        for (other in listOf("", "CUSA01234", "PPSA1", "PPSA01234/../x", "ppsa01234")) assertNull(covers.find(other))
        assertEquals(listOf("PPSA01234", "PPSA09999", "PPSA00001", "PPSA00001").map { "https://prosperopatches.com/$it" }, takeAsked())
    }

    @Test
    fun `chooses between the icon in the backup and the internet`() {
        val library = SampleLibrary(temporary.newFolder("backups"))
        val scan = library.scan(ConsoleId.entries.toSet()).found
        for (path in listOf("Vita/app/sce_sys/icon0.png", "PS4/complete/sce_sys/icon0.png")) File(library.root, path).writeBytes(png)
        val online = png + byteArrayOf(1)
        var isAllowed = true
        val ps5 = Ps5Covers { _, _ -> """<meta property="og:image" content="https://example.invalid/icon0.png">""" }
        fun covers(vararg pictures: Pair<String, ByteArray?>) = LibraryCovers(LibraryScanner(), cache(answers(*pictures)), ps5) { isAllowed }

        val vita = scan.getValue("Vita/app")
        // The picture from the internet is larger than the one of a PS Vita game.
        assertArrayEquals(online, covers(vita.covers.single() to online).find(vita))
        assertArrayEquals(png, cache(answers()).let { LibraryCovers(LibraryScanner(), CoverCache(DiskFolder(temporary.newFolder()), { time }, answers())) { true } }.find(vita))
        isAllowed = false
        assertArrayEquals(png, covers().find(vita))
        val disc = scan.getValue("PS1/disc image.iso")
        assertNull(covers().find(disc))
        isAllowed = true
        takeAsked()
        assertArrayEquals(png, covers(disc.covers.last() to png).find(disc))
        assertEquals(disc.covers, takeAsked())
        assertArrayEquals(png, covers().find(scan.getValue("PS4/complete")))
        assertEquals(emptyList<String>(), takeAsked())
        // A folder without icon, and an icon that is no picture.
        for (path in listOf("PS5/home", "PS5/PPSA01235-app0")) assertEquals(if (path == "PS5/home") null else "png", covers("https://example.invalid/icon0.png" to png).find(scan.getValue(path))?.let { "png" })
        // The package has a texture, which becomes a PNG picture.
        val converted = covers().find(scan.getValue("PS5/ps5.pkg"))
        assertArrayEquals(png.copyOf(8), converted?.copyOf(8))
        // Some servers send a page instead of an error.
        val other = scan.getValue("PS1/no files [SLES-01234].bin")
        assertNull(covers(other.covers[0] to "<html>".toByteArray()).find(other))
        assertTrue(File(library.root, "PS4/complete").deleteRecursively())
        assertNull(covers().find(scan.getValue("PS4/complete")))
    }

    private val page = Expected.read("library/texts.json").at("pages").items[0].value("html").toByteArray()
    private val list = """<tr><td><a href="games/P/M/SLES-01234.html">INFO</a></td><td>SLES-01234 SLES-11234</td></tr>""".toByteArray()
    private val listUrl = "https://psxdatacenter.com/plist.html"
    private val pageUrl = "https://psxdatacenter.com/games/P/M/SLES-01234.html"

    private fun center(read: (String, Operation?) -> ByteArray?) = PsxDataCenter(DiskFolder(folder), { time }, read)

    @Test
    fun `keeps the data of a game`() {
        val data = center(answers(listUrl to list, pageUrl to page)).find(ConsoleId.PS1, "sles_112.34", "Other")!!
        assertEquals("Metal & Example: The\u2122 Game" to pageUrl, data.title to data.page)
        assertEquals(listOf(listUrl, pageUrl), takeAsked())
        assertEquals(data, center(answers()).find(ConsoleId.PS1, "SLES-11234", "Other"))
        assertEquals(emptyList<String>(), takeAsked())
        // The other disc of the game needs the list, which is kept for 60 days.
        assertEquals(data, center(answers(pageUrl to page)).find(ConsoleId.PS1, "SLES-01234", ""))
        assertEquals(listOf(pageUrl), takeAsked())
        time += 61 * day
        assertEquals(pageUrl, center(answers(listUrl to list)).findPage(ConsoleId.PS1, "SLES-01234", ""))
        assertEquals(listOf(listUrl), takeAsked())
        assertNull(center(answers()).find(ConsoleId.PS1, "no ID", ""))
        assertNull(center(answers()).findPage(ConsoleId.PS2, "", ""))
    }

    @Test
    fun `remembers games that the site does not know`() {
        assertNull(center(answers(listUrl to list)).find(ConsoleId.PS1, "SLES-09999", ""))
        assertEquals(listOf(listUrl), takeAsked())
        assertNull(center(answers()).find(ConsoleId.PS1, "SLES-09999", ""))
        assertEquals(emptyList<String>(), takeAsked())
        time += 15 * day
        assertNull(center(answers()).find(ConsoleId.PS1, "SLES-09999", ""))
        // The page that the list names does not exist.
        assertNull(center(answers()).find(ConsoleId.PS1, "SLES-01234", ""))
        assertEquals(listOf(pageUrl), takeAsked())
        // A damaged file is loaded again.
        File(folder, "SLES-01234.json").writeText("{ damaged")
        assertNotNull(center(answers(pageUrl to page)).find(ConsoleId.PS1, "SLES-01234", ""))
        assertEquals(listOf(pageUrl), takeAsked())
    }

    @Test
    fun `guesses the page when there is no list`() {
        for (answer in listOf(null, "<html>new form</html>".toByteArray())) {
            assertEquals(pageUrl, center(answers(listUrl to answer)).findPage(ConsoleId.PS1, "SLES-01234", "metal"))
        }
        assertEquals("https://psxdatacenter.com/psx2/games2/SLUS-20062.html", center { _, _ -> throw HttpStatusException(503) }.findPage(ConsoleId.PS2, "SLUS-20062", ""))
        assertNull(center(answers()).findPage(ConsoleId.PS1, "SLES-01234", "!!"))
        // Without a connection nothing is remembered.
        assertThrows(IOException::class.java) { center { _, _ -> throw IOException("lost") }.find(ConsoleId.PS1, "SLES-01234", "metal") }
        assertEquals(0, folder.list()!!.size)
        val cancelled = Operation().apply { cancel() }
        assertThrows(CancellationException::class.java) { center { _, _ -> throw IOException("closed") }.findPage(ConsoleId.PS1, "SLES-01234", "metal", cancelled) }
    }

    @Test
    fun `adds the data to the entry of a game`() {
        val library = SampleLibrary(temporary.newFolder("backups"))
        val scan = library.scan(setOf(ConsoleId.PS1, ConsoleId.PSP)).found
        val center = center(answers(listUrl to list, pageUrl to page))
        val named = scan.getValue("PS1/no files [SLES-01234].bin")
        val described = center.describe(named)
        assertEquals("no files" to "Metal & Example: The\u2122 Game", named.title to described.title)
        assertEquals(named.key, described.key)
        assertEquals("https://psxdatacenter.com/images/covers/P/M/SLES-01234.jpg", described.covers.last())
        assertEquals(listOf("Genre", "Developer", "Publisher", "Release date"), described.details().map { it.label } - named.details().map { it.label }.toSet())
        // A title of the list is better than the one of the site.
        val listed = LibraryEntry(named.candidate, named.kind, named.info, "Listed", named.note)
        assertEquals("Listed", center.describe(listed).title)
        val psp = scan.getValue("PSP/umd.iso")
        assertSame(psp, center.describe(psp))
        val unknown = scan.getValue("PS1/no files at all.img")
        assertSame(unknown, center.describe(unknown))
    }

    @Test
    fun `remembers IDs of files`() {
        val a = DiskFile(File(folder, "a.bin").apply { writeText("a") })
        val b = DiskFile(File(folder, "b.bin").apply { writeText("b") })
        val ids = FoundIds(DiskFolder(folder))
        assertNull(ids.find(a))
        ids.add(a, "SLES-01234")
        ids.add(b, "SLES-01235")
        ids.add(a, "SLES-01236")
        for (known in listOf(ids, FoundIds(DiskFolder(folder)))) assertEquals(listOf("SLES-01236", "SLES-01235"), listOf(a, b).map(known::find))
        assertEquals(2, File(folder, "found-ids.txt").readLines().size)
        a.file.writeText("longer")
        assertNull(ids.find(a))
        File(folder, "found-ids.txt").writeBytes(byteArrayOf(1, 2, 3))
        assertNull(FoundIds(DiskFolder(folder)).find(b))
    }
}
