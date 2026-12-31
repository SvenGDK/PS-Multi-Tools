package com.psmultitools.app

import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import com.psmultitools.app.net.HomeNetwork
import com.psmultitools.app.shell.DialogRequest
import com.psmultitools.app.tools.allTools
import com.psmultitools.app.tools.connection.FtpTool
import com.psmultitools.core.ConsoleId
import com.psmultitools.core.net.FtpEntry
import com.psmultitools.core.net.TestFtpServer
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.runBlocking
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Test
import org.junit.runner.RunWith

/** The FTP browser with a small server on this device. */
@RunWith(AndroidJUnit4::class)
class FtpToolTest {
    private val instrumentation = InstrumentationRegistry.getInstrumentation()
    private val server = TestFtpServer()
    private val before = AppHost.settings.current
    private val tool = onMain { allTools().first { it.id == "ftp.browser" }.let { it.create(it) as FtpTool } }

    /** Like a tap of the user. Errors come back to the test and do not end the app. */
    private fun <T> onMain(block: () -> T): T {
        var result: Result<T>? = null
        instrumentation.runOnMainSync { result = runCatching(block) }
        return result!!.getOrThrow()
    }

    private fun waitFor(what: String, condition: () -> Boolean) = assertTrue(what, within(10_000, condition))

    private fun within(milliseconds: Long, condition: () -> Boolean): Boolean {
        val end = System.nanoTime() + milliseconds * 1_000_000
        while (!condition()) {
            if (System.nanoTime() > end) return false
            Thread.sleep(20)
        }
        return true
    }

    @Before
    fun prepare() {
        HomeNetwork.permission?.let { instrumentation.uiAutomation.grantRuntimePermission(instrumentation.targetContext.packageName, it) }
        server.put("/data/a.txt", "a")
        onMain {
            val address = server.address
            AppHost.settings.setConsole(ConsoleId.PS5, before.console(ConsoleId.PS5).copy(host = address.host, ftpPort = address.port, user = address.user, password = address.password))
            AppHost.settings.setValue("ftp.folder.PS5", "/data")
            tool.console.choose(ConsoleId.PS5)
        }
    }

    @After
    fun finish() {
        onMain {
            tool.disconnect()
            AppHost.dialogs.current?.close(null)
            AppHost.settings.update { before }
        }
        server.close()
    }

    private fun connect() {
        onMain { tool.connect() }
        waitFor("The folder does not open") { !tool.isReading && tool.folder.path == "/data" }
        assertNull(tool.problem?.text)
    }

    private fun entry(name: String): FtpEntry = tool.folder.shown.first { it.name == name }

    private fun prompt(): DialogRequest.Prompt {
        waitFor("No question") { AppHost.dialogs.current is DialogRequest.Prompt }
        return AppHost.dialogs.current as DialogRequest.Prompt
    }

    private fun answer(prompt: DialogRequest.Prompt, text: String) {
        assertNull(prompt.check(text))
        onMain { prompt.close(text) }
        waitFor("The question stays") { AppHost.dialogs.current == null }
        // A renamed file would be on its way now.
        Thread.sleep(200)
        waitFor("The console does not answer") { !tool.isReading }
        assertNull(tool.problem?.text)
    }

    @Test
    fun aNewListKeepsThePermissionsInTheDetails() {
        connect()
        onMain { tool.tap(entry("a.txt")) }
        // The page does this for the details that it shows.
        runBlocking(Dispatchers.Main) { tool.loadRights(tool.details!!) }
        assertEquals(644, tool.details?.mode)
        server.node("/data/a.txt")!!.mode = 600
        var known: Int? = null
        server.onCommand = { if (it == "LIST") known = tool.details?.mode }
        onMain { tool.refresh() }
        // Until the console has answered, the old ones are on the page.
        waitFor("The permissions are gone or old") { !tool.isReading && tool.details?.mode == 600 }
        assertEquals(644, known)
        assertEquals("root", tool.details?.owner)
    }

    @Test
    fun aCancelAtTheLastMomentClosesTheConnection() {
        onMain {
            tool.connect()
            // The main thread is busy, so the page hears of the last answer only after the user has tapped "Cancel".
            assertTrue(within(10_000) { server.commands.count { it == "MLSD" } == 2 })
            Thread.sleep(500)
            tool.stopReading()
        }
        waitFor("The connection stays open") { !tool.isReading && server.openConnections == 0 }
        assertNull(tool.session)
        connect()
        assertNotNull(tool.session)
        assertEquals(1, server.openConnections)
    }

    @Test
    fun aNameWithoutAChangeStays() {
        server.put("/data/ b ", "b")
        connect()
        onMain { tool.rename(entry(" b ")) }
        val first = prompt()
        assertEquals(" b ", first.value)
        answer(first, " b ")
        onMain { tool.rename(entry("a.txt")) }
        // Keyboards add a space after a word.
        answer(prompt(), "a.txt ")
        assertTrue(server.commands.none { it.startsWith("RNFR") })
        onMain { tool.rename(entry(" b ")) }
        answer(prompt(), "b ")
        assertEquals(listOf("/data", "/data/a.txt", "/data/b"), server.paths)
    }
}
