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
import androidx.test.platform.app.InstrumentationRegistry
import com.psmultitools.app.jobs.JobKind
import com.psmultitools.app.jobs.JobState
import com.psmultitools.app.jobs.ToolResult
import com.psmultitools.app.net.HomeNetwork
import com.psmultitools.app.theme.*
import com.psmultitools.app.tools.Tool
import com.psmultitools.app.tools.ToolGroup
import com.psmultitools.app.tools.ToolInfo
import com.psmultitools.app.tools.allTools
import com.psmultitools.app.ui.LocalPageWidth
import com.psmultitools.app.ui.PrimaryButton
import com.psmultitools.app.ui.TextInput
import com.psmultitools.app.ui.ToolPage
import com.psmultitools.core.ConsoleId
import com.psmultitools.core.net.Connections
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertSame
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import java.net.InetAddress
import java.net.Socket
import java.util.concurrent.CountDownLatch

/** The page of a tool while a job starts and ends, and while the user unfolds the device. */
@RunWith(AndroidJUnit4::class)
class ToolPageTest {
    @get:Rule
    val rule = createComposeRule()

    private class Sample(info: ToolInfo) : Tool(info) {
        val end = CountDownLatch(1)
        var text by mutableStateOf("Written text")
        var kind = JobKind.Work

        @Composable
        override fun Page() = ToolPage(this) {
            // A box like this has a composition of its own, which changes the field at another moment than the page.
            BoxWithConstraints { TextInput(text, { text = it }, "Name", enabled = !isBusy, lines = if (maxWidth < 200.dp) 2 else 1) }
            PrimaryButton("Start", AppIcons.Wrench, enabled = !isBusy) {
                launch {
                    perform("Job", kind) {
                        end.await()
                        ToolResult("Finished")
                    }
                }
            }
        }
    }

    private val tool = ToolInfo("test", "Sample", "A page with a field.", { AppIcons.Wrench }, ToolGroup.entries.first(), emptyList(), create = ::Sample).let { it.create(it) as Sample }
    private var width by mutableStateOf<Dp>(400.dp)

    private fun show(width: Dp, tool: Tool = this.tool) {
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
    fun aShortJobDoesNotMoveThePage() {
        show(900.dp)
        val before = field.getBoundsInRoot()
        tool.kind = JobKind.Short
        rule.onNodeWithText("Start").performClick()
        rule.waitForIdle()
        val during = field.getBoundsInRoot()
        // Most of these jobs end before the page shows them. A slow device can be too late to see that.
        if (!tool.job!!.isShown) assertEquals(before, during)
        rule.waitUntil(5000) { tool.job!!.isShown }
        rule.onNodeWithText("Job").assertIsDisplayed()
        tool.end.countDown()
        rule.waitUntil(5000) { !tool.isBusy }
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

    /** Leaving the page ends the check of the ports. The user can be back before its last connection has given up, for example after turning the device. */
    @Test
    fun aCheckOfThePortsStartsAgainForAUserWhoIsBackEarly() {
        val instrumentation = InstrumentationRegistry.getInstrumentation()
        HomeNetwork.permission?.let { instrumentation.uiAutomation.grantRuntimePermission(instrumentation.targetContext.packageName, it) }
        val settings = AppHost.settings.current
        val network = Connections.binder!!
        // The connections of the first check wait as long as the test wants.
        var end = CountDownLatch(1)
        Connections.binder = object : Connections.Binder by network {
            override fun bind(socket: Socket, address: InetAddress) = end.await()
        }
        try {
            val ports = rule.runOnUiThread {
                AppHost.settings.setConsole(ConsoleId.PS5, settings.console(ConsoleId.PS5).copy(host = "127.0.0.1"))
                allTools().first { it.id == "ps5.ports" }.let { it.create(it) }
            }
            show(400.dp, ports)
            rule.runOnUiThread { ports.onShown() }
            rule.waitUntil(5000) { ports.isBusy }
            val first = ports.job!!
            rule.runOnUiThread {
                ports.onHidden()
                ports.onShown()
            }
            assertSame(first, ports.job)
            end.countDown()
            rule.waitUntil(10_000) { ports.job !== first && !ports.isBusy }
            rule.waitForIdle()
            assertEquals(JobState.Cancelled, first.state)
            assertEquals(JobState.Done, ports.job!!.state)
            rule.onNodeWithText(ports.result!!.message).assertExists()

            // Nobody waits for a check after leaving the page for good.
            end = CountDownLatch(1)
            rule.runOnUiThread { ports.onShown() }
            rule.waitUntil(5000) { ports.isBusy }
            val last = ports.job!!
            rule.runOnUiThread { ports.onHidden() }
            end.countDown()
            rule.waitUntil(10_000) { !ports.isBusy }
            rule.waitForIdle()
            assertSame(last, ports.job)
            assertEquals(JobState.Cancelled, last.state)
            assertNull(ports.result)
        } finally {
            end.countDown()
            Connections.binder = network
            AppHost.settings.update { settings }
        }
    }
}
