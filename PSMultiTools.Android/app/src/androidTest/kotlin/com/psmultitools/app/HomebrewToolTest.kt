package com.psmultitools.app

import android.graphics.Bitmap
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import com.psmultitools.app.jobs.ResultState
import com.psmultitools.app.net.HomeNetwork
import com.psmultitools.app.shell.DialogRequest
import com.psmultitools.app.tools.allTools
import com.psmultitools.app.tools.consoles.HomebrewTool
import com.psmultitools.core.ConsoleId
import com.psmultitools.core.io.DiskFile
import com.psmultitools.core.io.readAll
import com.psmultitools.core.net.TestFtpServer
import com.psmultitools.core.ps5.HomebrewEntry
import com.psmultitools.core.ps5.ScriptField
import org.junit.After
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Test
import org.junit.runner.RunWith
import java.io.File
import java.util.concurrent.CopyOnWriteArraySet

/** The homebrew manager with a small server on this device. */
@RunWith(AndroidJUnit4::class)
class HomebrewToolTest {
    private val instrumentation = InstrumentationRegistry.getInstrumentation()
    private val server = TestFtpServer()
    private val before = AppHost.settings.current
    private val tool = onMain { allTools().first { it.id == "ps5.websrv" }.let { it.create(it) as HomebrewTool } }
    private val picture = File(instrumentation.targetContext.cacheDir, "homebrew tool test.png")

    /** Like a tap of the user. Errors come back to the test and do not end the app. */
    private fun <T> onMain(block: () -> T): T {
        var result: Result<T>? = null
        instrumentation.runOnMainSync { result = runCatching(block) }
        return result!!.getOrThrow()
    }

    private fun waitFor(what: String, condition: () -> Boolean) {
        val end = System.nanoTime() + 10_000_000_000
        while (!condition()) {
            assertTrue(what, System.nanoTime() < end)
            Thread.sleep(20)
        }
    }

    @Before
    fun prepare() {
        HomeNetwork.permission?.let { instrumentation.uiAutomation.grantRuntimePermission(instrumentation.targetContext.packageName, it) }
        server.put(SCRIPT_PATH, SCRIPT).put(ICON_PATH, "icon").put("/data/homebrew/Program/eboot.elf", "elf")
        picture.outputStream().use { Bitmap.createBitmap(64, 64, Bitmap.Config.ARGB_8888).compress(Bitmap.CompressFormat.PNG, 100, it) }
        onMain {
            val address = server.address
            AppHost.settings.setConsole(ConsoleId.PS5, before.console(ConsoleId.PS5).copy(host = address.host, ftpPort = address.port, user = address.user, password = address.password))
        }
        run { tool.connect() }
        onMain { tool.open(entry()) }
    }

    @After
    fun finish() {
        server.close()
        onMain {
            AppHost.dialogs.current?.close(null)
            AppHost.settings.update { before }
        }
        AppHost.backups.list("ps5.websrv").filter { it.host == "127.0.0.1" }.forEach { it.folder.delete() }
        picture.delete()
    }

    private fun entry(): HomebrewEntry = tool.state.entries!!.first { it.item.folderName == "Emulator" }

    /** Starts a job, answers its question and waits for its end. */
    private fun run(isAsked: Boolean = false, start: () -> Unit) {
        val last = tool.job
        onMain(start)
        if (isAsked) {
            waitFor("No question") { AppHost.dialogs.current is DialogRequest.Confirm }
            onMain { AppHost.dialogs.current!!.close(true) }
        }
        waitFor("The job does not end") { tool.job !== last && !tool.isBusy }
        // The rest runs on the main thread after the job.
        Thread.sleep(300)
        instrumentation.waitForIdleSync()
    }

    /** The app saves the original before the upload. The user has to find it, also when the upload fails. */
    @Test
    fun aFailedSaveShowsItsBackup() {
        onMain { tool.edit(entry(), ScriptField.Name, "New") }
        server.onCommand = { if (it.startsWith("STOR")) server.refused += SCRIPT_PATH }
        run(isAsked = true) { tool.save(entry()) }
        assertEquals(ResultState.Bad, tool.result?.state)
        assertEquals(SCRIPT, server.text(SCRIPT_PATH))
        assertEquals(mapOf(ScriptField.Name to "New"), tool.drafts[entry().item.path])
        assertEquals(SCRIPT, tool.backups.items.single().find("homebrew.js")!!.open().use { it.readAll() }.decodeToString())
    }

    /** The icon can be another one since the app has read the list. */
    @Test
    fun theBackupHasTheIconOfTheConsole() {
        server.put(ICON_PATH, "newer icon")
        run(isAsked = true) { tool.replaceIcon(entry(), DiskFile(picture)) }
        assertArrayEquals(picture.readBytes(), server.data(ICON_PATH))
        assertEquals("newer icon", tool.backups.items.single().find("icon0.png")!!.open().use { it.readAll() }.decodeToString())
        val names = namesDuring { run(isAsked = true) { tool.restore() } }
        assertEquals("newer icon", server.text(ICON_PATH))
        assertEquals("newer icon", entry().icon!!.decodeToString())
        assertEquals(setOf("Emulator"), names)
    }

    /** The open homebrew does not close and open again while the app reads the list once more. */
    @Test
    fun theOldListStaysUntilTheNewOneIsThere() {
        server.put(SCRIPT_PATH, SCRIPT.replace("Emulator", "Renamed"))
        assertEquals(setOf("Emulator", "Renamed"), namesDuring { run { tool.connect() } })
        assertEquals("Renamed", entry().name)
    }

    /** The names that the page shows for the open homebrew while the console works, null for none. */
    private fun namesDuring(work: () -> Unit): Set<String?> {
        val names = CopyOnWriteArraySet<String?>()
        server.onCommand = { names += tool.state.entries?.firstOrNull { it.item.path == tool.opened }?.name }
        work()
        server.onCommand = {}
        return names
    }

    private companion object {
        const val SCRIPT_PATH = "/data/homebrew/Emulator/homebrew.js"
        const val ICON_PATH = "/data/homebrew/Emulator/sce_sys/icon0.png"
        const val SCRIPT = "const PAYLOAD = window.workingDir + '/emulator.elf';\nfunction main() { return { mainText: 'Emulator', onclick: () => ({ path: PAYLOAD }) }; }\n"
    }
}
