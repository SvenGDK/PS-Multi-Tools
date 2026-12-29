package com.psmultitools.app.ui

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.RowScope
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.WindowInsetsSides
import androidx.compose.foundation.layout.asPaddingValues
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.imePadding
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.only
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.safeDrawing
import androidx.compose.foundation.layout.statusBars
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.layout.windowInsetsPadding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.MaterialTheme
import androidx.compose.runtime.Composable
import androidx.compose.runtime.staticCompositionLocalOf
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalWindowInfo
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import com.psmultitools.app.AppHost
import com.psmultitools.app.theme.*
import com.psmultitools.app.tools.Tool
import com.psmultitools.core.text.t

/** Width of the page without the side bar. */
val LocalPageWidth = staticCompositionLocalOf { 360.dp }

/** Pages have two columns from this width on. */
val WidePage: Dp = 640.dp

@Composable
fun windowHeight(): Dp = with(LocalDensity.current) { LocalWindowInfo.current.containerSize.height.toDp() }

/** True for a phone that lies on its side. */
@Composable
fun isLowWindow(): Boolean = windowHeight() < 480.dp

/** Title bar with the way back, and the content of a page below. */
@Composable
fun PageFrame(title: String, hasBack: Boolean = true, actions: @Composable RowScope.() -> Unit = {}, content: @Composable ColumnScope.() -> Unit) {
    Column(Modifier.fillMaxSize().windowInsetsPadding(WindowInsets.safeDrawing.only(WindowInsetsSides.Top)).imePadding()) {
        Row(Modifier.fillMaxWidth().heightIn(min = 56.dp).padding(start = if (hasBack) 4.dp else Edge, end = 4.dp), Arrangement.spacedBy(4.dp), Alignment.CenterVertically) {
            if (hasBack) IconAction(AppIcons.ArrowLeft, t("Back"), tint = palette.fg) { AppHost.navigator.back() }
            Text(title, Modifier.weight(1f).semantics { heading() }, style = MaterialTheme.typography.titleLarge.atMost(24.dp), color = palette.fg, maxLines = 2, overflow = TextOverflow.Ellipsis)
            actions()
        }
        content()
    }
}

/** Most width of the content of a page with one column. Longer lines are hard to read. */
private val ColumnWidth: Dp = 720.dp

/** Content that scrolls as one piece, with the usual margins. */
@Composable
fun ScrollContent(modifier: Modifier = Modifier, maxWidth: Dp = ColumnWidth, start: Dp = Edge, end: Dp = Edge, content: @Composable ColumnScope.() -> Unit) {
    Box(modifier.fillMaxSize().verticalScroll(rememberScrollState()), Alignment.TopCenter) {
        Column(Modifier.widthIn(max = maxWidth).fillMaxWidth().padding(start, 4.dp, end, 4.dp), Arrangement.spacedBy(Gap)) {
            content()
            BottomSpace()
        }
    }
}

/** Room for the gesture bar at the end of a page. */
@Composable
fun BottomSpace() = Spacer(Modifier.navigationBarsPadding().padding(bottom = 12.dp))

/**
 * The page of a tool. On wide screens the inputs stand on the left and the progress and result on the right, on narrow ones below each other.
 * @param hasPanel False when the page shows progress, result and log itself.
 * @param side More content for the right column, for example a preview or a list.
 */
@Composable
fun ToolPage(tool: Tool, actions: @Composable RowScope.() -> Unit = {}, hasPanel: Boolean = true, side: (@Composable ColumnScope.() -> Unit)? = null, content: @Composable ColumnScope.() -> Unit) {
    val isWide = LocalPageWidth.current >= WidePage && ((hasPanel && tool.hasPanel) || side != null)
    val output: @Composable ColumnScope.() -> Unit = {
        if (hasPanel) JobPanel(tool)
        side?.invoke(this)
    }
    PageFrame(tool.info.name, actions = actions) {
        Row(Modifier.fillMaxSize()) {
            // The inputs have the same place in both forms of the page. An open card stays open and the page does not jump when a job adds the second column or
            // when the user unfolds the device. Do not use movableContentOf for this: in Compose 1.13 a text field in a BoxWithConstraints crashes when it gets
            // another color while it moves.
            ScrollContent(Modifier.weight(1f), if (isWide) Dp.Unspecified else ColumnWidth, end = if (isWide) Gap / 2 else Edge) {
                Hint(tool.info.summary)
                content()
                if (!isWide) output()
            }
            if (isWide) ScrollContent(Modifier.weight(1f), Dp.Unspecified, start = Gap / 2, content = output)
        }
    }
}

/** Height of the system bar at the top. */
@Composable
fun topInset(): Dp = WindowInsets.statusBars.asPaddingValues().calculateTopPadding()
