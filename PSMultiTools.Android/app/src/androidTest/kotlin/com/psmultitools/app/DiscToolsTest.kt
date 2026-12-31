package com.psmultitools.app

import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.ui.semantics.SemanticsActions
import androidx.compose.ui.semantics.SemanticsNode
import androidx.compose.ui.test.hasSetTextAction
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.junit4.v2.createComposeRule
import androidx.compose.ui.test.onAllNodesWithText
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performScrollTo
import androidx.compose.ui.test.performTextReplacement
import androidx.compose.ui.text.AnnotatedString
import androidx.compose.ui.unit.dp
import androidx.test.ext.junit.runners.AndroidJUnit4
import com.psmultitools.app.shell.DialogRequest
import com.psmultitools.app.theme.AppTheme
import com.psmultitools.app.theme.ThemeChoice
import com.psmultitools.app.tools.discs.DiscTool
import com.psmultitools.app.tools.editors.Draft
import com.psmultitools.app.tools.editors.DraftStore
import com.psmultitools.app.ui.LocalPageWidth
import com.psmultitools.core.io.DiskFile
import com.psmultitools.core.io.DiskFolder
import com.psmultitools.core.text.Language
import com.psmultitools.core.text.Texts
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assume.assumeFalse
import org.junit.Before
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import java.io.File

/** The cheat converter while the user types on, and what the tools for discs leave in the folder for results. */
@RunWith(AndroidJUnit4::class)
class DiscToolsTest {
    @get:Rule
    val rule = createComposeRule()

    private val work = File(AppHost.context.cacheDir, "disc tools test")
    private val draft = File(AppHost.context.filesDir, "drafts/ps2.pnach.json")
    private val results = (AppHost.output.open() as DiskFolder).file
    private val saved = File(results, "Cheats/disc tools test.cht")

    private val pnach = "patch=1,EE,2012ABCD,extended,00000001"
    private val raw = "2012ABCD 00000001"

    /** The texts are English, whatever language the device has. */
    @Before
    fun prepare() {
        Texts.use(Language.English, emptyMap())
        draft.delete()
        work.mkdirs()
    }

    @After
    fun remove() {
        work.deleteRecursively()
        draft.delete()
        saved.delete()
        // Only an empty folder goes this way.
        saved.parentFile!!.delete()
    }

    private fun show(id: String): DiscTool {
        val info = AppHost.tools.find(id)!!
        val tool = info.create(info) as DiscTool
        rule.setContent { AppTheme(ThemeChoice.Midnight) { CompositionLocalProvider(LocalPageWidth provides 400.dp) { tool.Page() } } }
        return tool
    }

    private val source: SemanticsNode get() = rule.onAllNodes(hasSetTextAction())[0].fetchSemanticsNode()

    /** Changes the text like the keyboard, without a pause in which the app could finish its work. */
    private fun SemanticsNode.type(text: String) = check(config[SemanticsActions.SetText].action!!(AnnotatedString(text)))

    private fun waitForText(text: String) = rule.waitUntil("The page shows $text", 10_000) { rule.onAllNodesWithText(text, substring = true).fetchSemanticsNodes().isNotEmpty() }

    @Test
    fun pastedCodesKnowTheirDirection() {
        show("ps2.pnach")
        source.let { rule.runOnUiThread { it.type("$pnach\n$pnach\n") } }
        waitForText(raw)
        // A shorter text takes the place of a longer one.
        source.let { rule.runOnUiThread { it.type(raw) } }
        waitForText(pnach)
    }

    @Test
    fun theDirectionStaysKnownWhenTheUserTypesOn() {
        show("ps2.pnach")
        source.let { field ->
            rule.runOnUiThread {
                field.type(raw)
                field.type("$raw\n")
            }
        }
        waitForText(pnach)
    }

    @Test
    fun textThatIsTypedWhileTheAppSavesIsNotLost() {
        saved.parentFile!!.mkdirs()
        saved.writeText("older file")
        val tool = show("ps2.pnach")
        source.let { rule.runOnUiThread { it.type(pnach) } }
        waitForText(raw)
        rule.onNode(hasSetTextAction() and hasText("File name")).performScrollTo().performTextReplacement(saved.name)
        val field = source
        rule.onNodeWithText("Save").performScrollTo().performClick()
        rule.waitUntil("The question is open", 10_000) { AppHost.dialogs.current is DialogRequest.Choose }
        rule.runOnUiThread {
            field.type("$pnach\n// and more")
            (AppHost.dialogs.current as DialogRequest.Choose).run { close(choices.first { it.title == "Replace" }) }
        }
        rule.waitUntil("The file is saved", 10_000) { tool.result != null && !tool.isLocked }
        assertEquals("$raw\n", saved.readText())
        rule.runOnUiThread { tool.onHidden() }
        rule.waitUntil("The app keeps the text", 10_000) { DraftStore("ps2.pnach").read()?.let { Draft.decode(it.content)!!.decodeToString() } == "$pnach\n// and more" }
    }

    @Test
    fun aJobWithoutFilesLeavesNoFolder() {
        val folder = File(results, "Disc images")
        assumeFalse(folder.exists())
        val data = File(work, "Game.bin").apply { writeBytes(ByteArray(2352 * 200)) }
        val sheet = File(work, "Game.cue").apply { writeText("FILE \"Game.bin\" BINARY\n  TRACK 01 MODE2/2352\n    INDEX 01 00:00:00\n") }
        val tool = show("disc.convert")
        rule.runOnUiThread { tool.open(listOf(DiskFile(sheet), DiskFile(data))) }
        waitForText("1 track")
        rule.onNodeWithText("Options").performScrollTo().performClick()
        rule.onNodeWithText("Data tracks").performScrollTo().performClick()
        rule.onNodeWithText("Leave out").performClick()
        rule.onNodeWithText("Convert").performScrollTo().performClick()
        rule.waitUntil("The job has ended", 10_000) { tool.result != null && !tool.isLocked }
        assertFalse(tool.result!!.message, folder.exists())
    }
}
