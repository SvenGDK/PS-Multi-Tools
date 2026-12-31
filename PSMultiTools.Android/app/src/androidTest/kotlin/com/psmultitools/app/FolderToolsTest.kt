package com.psmultitools.app

import android.net.Uri
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.ui.test.assertIsDisplayed
import androidx.compose.ui.test.junit4.v2.createComposeRule
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.performTextReplacement
import androidx.compose.ui.unit.dp
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import com.psmultitools.app.settings.LibraryFolder
import com.psmultitools.app.storage.DataFile
import com.psmultitools.app.storage.DataFiles
import com.psmultitools.app.theme.*
import com.psmultitools.app.tools.Tool
import com.psmultitools.app.tools.library.LIBRARY
import com.psmultitools.app.tools.library.LibraryTool
import com.psmultitools.app.ui.LocalPageWidth
import com.psmultitools.core.files.RedumpTitles
import com.psmultitools.core.io.DiskFolder
import com.psmultitools.core.text.Language
import com.psmultitools.core.text.Texts
import kotlinx.coroutines.async
import kotlinx.coroutines.delay
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.withTimeout
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Before
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import java.io.File

/** Pages that read a whole folder: the library and the renaming of backups. */
@RunWith(AndroidJUnit4::class)
class FolderToolsTest {
    @get:Rule
    val rule = createComposeRule()

    private val context = InstrumentationRegistry.getInstrumentation().targetContext
    private val root = File(context.cacheDir, "folder tools test")
    private val settings = AppHost.settings.current
    private val table = RedumpTitles.current

    /** The messages are English, whatever language the device has. */
    @Before
    fun open() {
        Texts.use(Language.English, emptyMap())
        root.mkdirs()
    }

    @After
    fun close() {
        AppHost.settings.update { settings }
        RedumpTitles.current = table
        root.deleteRecursively()
    }

    /** The folder of a PS5 app with its details only. */
    private fun game(name: String): File = File(root, name).also {
        File(it, "$name/sce_sys").mkdirs()
        File(it, "$name/sce_sys/param.json").writeText("""{"titleId":"PPSA01234","contentId":"UP9000-PPSA01234_00-SAMPLE0000000000","localizedParameters":{"defaultLanguage":"en-US","en-US":{"titleName":"$name"}}}""")
    }

    private fun <T : Tool> show(id: String): T {
        @Suppress("UNCHECKED_CAST")
        val tool = AppHost.tools.page(AppHost.tools.find(id)!!) as T
        rule.setContent { AppTheme(ThemeChoice.Midnight) { CompositionLocalProvider(LocalPageWidth provides 400.dp) { tool.Page() } } }
        return tool
    }

    @Test
    fun aFolderWithoutBackupsLeavesTheStartPage() {
        val tool = show<Tool>("files.rename")
        rule.runOnUiThread { tool.open(listOf(DiskFolder(File(root, "empty").apply { mkdirs() }))) }
        rule.waitUntil(20_000) { tool.result != null && !tool.isBusy }
        rule.waitForIdle()
        Thread.sleep(500)
        rule.onNodeWithText("Read the folder").assertIsDisplayed()
        rule.onNodeWithText("New name").assertDoesNotExist()
        assertEquals("No backups or packages were found in this folder.", tool.result?.message)
    }

    @Test
    fun anOwnPatternOffersTheMissingTable() {
        val tool = show<Tool>("files.rename")
        rule.runOnUiThread { tool.open(listOf(DiskFolder(game("Sample")))) }
        rule.waitUntil(20_000) { runCatching { rule.onNodeWithText("New name").assertExists() }.isSuccess }
        RedumpTitles.current = null
        rule.onNodeWithText("Pattern").performTextReplacement("{Redump} {Id}")
        rule.waitUntil(5000) { runCatching { rule.onNodeWithText(DataFile.Redump.fileName).assertExists() }.isSuccess }
        // Another mistake in the pattern has nothing to do with the table.
        rule.onNodeWithText("Pattern").performTextReplacement("{Redump} {Idd}")
        rule.waitUntil(5000) { runCatching { rule.onNodeWithText(DataFile.Redump.fileName).assertDoesNotExist() }.isSuccess }
        rule.onNodeWithText("Pattern").performTextReplacement("{Title} [{Id}]")
    }

    @Test
    fun aMissingFolderDoesNotStopTheOthers() {
        val here = Uri.fromFile(game("Here")).toString()
        AppHost.settings.update { it.copy(libraryFolders = listOf(LibraryFolder("missing:folder", "Missing"), LibraryFolder(here, "Here")), loadsCovers = false) }
        val tool = show<LibraryTool>(LIBRARY)
        rule.runOnUiThread { tool.readAgain() }
        rule.waitUntil(20_000) { !tool.isBusy && tool.shown.entries.isNotEmpty() }
        assertEquals(listOf("Here"), tool.shown.entries.map { it.title })
        assertEquals(listOf("Missing"), tool.skipped.map { it.path })
    }

    @Test
    fun readingWaitsForTheListsOfTitles() = runBlocking {
        val files = DataFiles(DiskFolder(File(root, "lists")), context.assets)
        val waiting = async { files.awaitLoaded() }
        delay(200)
        assertFalse(waiting.isCompleted)
        files.load()
        withTimeout(10_000) { waiting.await() }
    }
}
