package com.psmultitools.core.ps5

import com.psmultitools.core.io.DiskFile
import com.psmultitools.core.io.DiskFolder
import com.psmultitools.core.io.Operation
import com.psmultitools.core.io.UserException
import com.psmultitools.core.net.TestAnswer
import com.psmultitools.core.net.TestFtpServer
import com.psmultitools.core.net.TestHttpServer
import com.psmultitools.core.net.TestTcpServer
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertThrows
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import java.io.File
import java.io.IOException

class YouTubeToolboxTest {
    @get:Rule
    val temporary = TemporaryFolder()

    private val log = ArrayList<String>()
    private val operation = Operation { log += it }
    private val files = hashMapOf(
        "itsPLK/ps5-y2jb-autoloader" to ("v1.2" to "autoloader".toByteArray()),
        "Gezine/Y2JB" to ("v3" to TestReleases.zip("readme.txt" to "text", "download0.dat" to "y2jb")),
        "etaHEN/etaHEN" to ("2.5B" to "etahen".toByteArray()),
    )
    private val releases = TestReleases(files)
    private val toolbox by lazy { YouTubeToolbox(PayloadStore(DiskFolder(temporary.newFolder("store")), releases), releases) }

    private fun errorOf(block: () -> Unit): String = assertThrows(UserException::class.java) { block() }.message.orEmpty()

    private fun file(name: String, data: ByteArray) = DiskFile(File(temporary.root, name).also { it.writeBytes(data) })

    @Test
    fun `replaces the data file of the app`() = TestFtpServer().use { server ->
        server.put("/user/appmeta/PPSA01650/icon0.png", "icon").put("/user/download/PPSA01650/download0.dat", "old")
        fun replace(source: YouTubeData, own: DiskFile? = null, id: String = " ppsa01650 ") = toolbox.replaceData(source, own, id, server.address, operation)

        assertEquals("download0.dat was replaced. Start YouTube on the PS5.", replace(YouTubeData.Autoloader))
        assertEquals("autoloader", server.text("/user/download/PPSA01650/download0.dat"))
        assertTrue("/user/download/PPSA01650/download0.dat was replaced." in log)
        replace(YouTubeData.Y2jb).let { assertEquals("y2jb", server.text("/user/download/PPSA01650/download0.dat")) }
        replace(YouTubeData.OwnFile, file("own.dat", ByteArray(300_000) { 7 })).let { assertArrayEquals(ByteArray(300_000) { 7 }, server.data("/user/download/PPSA01650/download0.dat")) }

        assertEquals("Choose a file.", errorOf { replace(YouTubeData.OwnFile).let {} })
        assertEquals("The app PPSA99999 is not installed on the PS5. Check the title ID, or install YouTube first.", errorOf { replace(YouTubeData.Autoloader, id = "PPSA99999").let {} })
        assertTrue(errorOf { replace(YouTubeData.Autoloader, id = "../x").let {} }.isNotEmpty())
        assertEquals(listOf("PPSA01650"), server.paths.filter { it.startsWith("/user/download/") }.map { it.split('/')[3] }.distinct())
        assertEquals("The data file of PPSA01650 on the PS5 at console will be replaced. YouTube must be closed.", toolbox.replaceQuestion("PPSA01650", "console"))

        // The app gets its folder for data only when it has been started once.
        server.put("/user/appmeta/PPSA01651/icon0.png", "icon")
        replace(YouTubeData.Autoloader, id = "PPSA01651").let { assertEquals("autoloader", server.text("/user/download/PPSA01651/download0.dat")) }
    }

    @Test
    fun `saves the update to a drive`() {
        val drive = DiskFolder(temporary.newFolder("drive"))
        assertNull(toolbox.saveQuestion(drive))
        val (message, file) = toolbox.saveUpdate(drive, operation)
        assertEquals("y2jb_update.zip v1.2 was saved.", message)
        assertEquals("y2jb_update.zip", file.name)
        assertEquals("autoloader", File(temporary.root, "drive/y2jb_update.zip").readText())
        assertEquals("${file.location} already exists.", toolbox.saveQuestion(drive))
        files.remove("itsPLK/ps5-y2jb-autoloader").let { assertTrue(it != null) }
        assertEquals("The project has no y2jb_update.zip at the moment.", errorOf { toolbox.saveUpdate(drive, operation).let {} })
        releases.problem = IOException("no internet")
        assertThrows(IOException::class.java) { toolbox.saveUpdate(drive, operation) }
    }

    @Test
    fun `lets the console install the app`() {
        var answer = "SUCCESS: started"
        TestHttpServer { TestAnswer(200, answer) }.use { console ->
            val address = YouTubeToolbox.packageAddress("", "http://server:8080/")
            assertEquals("http://server:8080/ps5/hb/UP4381-PPSA01650_00-YOUTUBESIEA00000.pkg", address)
            assertEquals("The PS5 is installing YouTube. The download list of the console shows the progress.", toolbox.reinstall(address, " 127.0.0.1 ", operation, console.port))
            val request = console.requests.last { it.method == "POST" }
            assertEquals("/upload", request.path)
            assertTrue(request.text, "name=\"url\"" in request.text && address in request.text)
            answer = "ERROR: no space"
            assertTrue(errorOf { toolbox.reinstall(address, "127.0.0.1", operation, console.port).let {} }.isNotEmpty())
        }
        assertEquals("https://a/b.pkg", YouTubeToolbox.packageAddress(" https://a/b.pkg ", "http://server"))
        for (server in listOf(null, "")) assertEquals("Enter the address of the YouTube package.", errorOf { YouTubeToolbox.packageAddress(" ", server).let {} })
        assertEquals("Enter an address that starts with http:// or https://.", errorOf { YouTubeToolbox.packageAddress("ftp://a/b.pkg", null).let {} })
        assertEquals("The PS5 at console will download and install the YouTube package.", toolbox.reinstallQuestion("console"))
        assertTrue(YouTubeToolbox.packageHelp("") != YouTubeToolbox.packageHelp("http://server"))
    }

    @Test
    fun `sends payloads to the loader`() = TestTcpServer.receiver().use { server ->
        assertEquals("etaHEN-x.bin was sent to port ${server.port}.", toolbox.sendEtaHen("127.0.0.1", server.port, operation))
        assertEquals("own.elf was sent to port ${server.port}.", toolbox.send(file("own.elf", "own".toByteArray()), "127.0.0.1", server.port, operation))
        assertEquals(listOf("etahen", "own"), server.awaitReceived(2).map { it.toString(Charsets.UTF_8) })
        for (task in YouTubeTask.entries) assertTrue(task.label.isNotEmpty() && task.help.isNotEmpty() && task.button.isNotEmpty() && task.jobName.isNotEmpty())
        for (data in YouTubeData.entries) assertTrue(data.label.isNotEmpty())
        assertTrue(YouTubeToolbox.loaderNote.isNotEmpty() && YouTubeToolbox.updateNote.isNotEmpty())
    }
}
