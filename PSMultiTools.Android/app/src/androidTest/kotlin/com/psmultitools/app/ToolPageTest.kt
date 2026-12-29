package com.psmultitools.app

import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.ui.test.assertIsDisplayed
import androidx.compose.ui.test.assertIsEnabled
import androidx.compose.ui.test.assertIsNotEnabled
import androidx.compose.ui.test.getBoundsInRoot
import androidx.compose.ui.test.junit4.v2.createComposeRule
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.performClick
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.test.ext.junit.runners.AndroidJUnit4
import com.psmultitools.app.jobs.JobKind
import com.psmultitools.app.jobs.ToolResult
import com.psmultitools.app.theme.*
import com.psmultitools.app.tools.Tool
import com.psmultitools.app.tools.ToolGroup
import com.psmultitools.app.tools.ToolInfo
import com.psmultitools.app.ui.LocalPageWidth
import com.psmultitools.app.ui.PrimaryButton
import com.psmultitools.app.ui.TextInput
import com.psmultitools.app.ui.ToolPage
import org.junit.After
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import java.util.concurrent.CountDownLatch

/** The page of a tool while a job starts and ends, and while the user unfolds the device. */
@RunWith(AndroidJUnit4::class)
class ToolPageTest {
    @get:Rule
    val rule = createComposeRule()

    private class Sample(info: ToolInfo) : Tool(info) {
        val end = CountDownLatch(1)
        var text by mutableStateOf("Written text")

        @Composable
        override fun Page() = ToolPage(this) {
            // A box like this has a composition of its own, which changes the field at another moment than the page.
            BoxWithConstraints { TextInput(text, { text = it }, "Name", enabled = !isBusy, lines = if (maxWidth < 200.dp) 2 else 1) }
            PrimaryButton("Start", AppIcons.Wrench, enabled = !isBusy) {
                launch {
                    perform("Job", JobKind.Work) {
                        end.await()
                        ToolResult("Finished")
                    }
                }
            }
        }
    }

    private val tool = ToolInfo("test", "Sample", "A page with a field.", { AppIcons.Wrench }, ToolGroup.entries.first(), emptyList(), create = ::Sample).let { it.create(it) as Sample }
    private var width by mutableStateOf<Dp>(400.dp)

    private fun show(width: Dp) {
        this.width = width
        rule.setContent { AppTheme(ThemeChoice.Midnight) { CompositionLocalProvider(LocalPageWidth provides this.width) { tool.Page() } } }
    }

    private val field get() = rule.onNodeWithText(tool.text)

    @After
    fun finish() = tool.end.countDown()

    @Test
    fun aJobAddsTheSecondColumn() {
        show(900.dp)
        rule.onNodeWithText("Start").performClick()
        rule.onNodeWithText("Job").assertIsDisplayed()
        field.assertIsNotEnabled()
        assertTrue(rule.onNodeWithText("Job").getBoundsInRoot().left > field.getBoundsInRoot().right)
        tool.end.countDown()
        rule.waitUntil(5000) { !tool.isBusy }
        rule.onNodeWithText("Finished").assertIsDisplayed()
        field.assertIsEnabled()
    }

    @Test
    fun aJobGoesOnWhenThePageGetsWider() {
        show(400.dp)
        rule.onNodeWithText("Start").performClick()
        assertTrue(rule.onNodeWithText("Job").getBoundsInRoot().top > field.getBoundsInRoot().bottom)
        width = 900.dp
        rule.waitForIdle()
        assertTrue(rule.onNodeWithText("Job").getBoundsInRoot().left > field.getBoundsInRoot().right)
        width = 400.dp
        tool.end.countDown()
        rule.waitUntil(5000) { !tool.isBusy }
        field.assertIsEnabled()
        assertTrue(rule.onNodeWithText("Finished").getBoundsInRoot().top > field.getBoundsInRoot().bottom)
    }
}
