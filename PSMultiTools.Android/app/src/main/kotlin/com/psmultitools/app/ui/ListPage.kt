package com.psmultitools.app.ui

import androidx.compose.foundation.gestures.animateScrollBy
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.RowScope
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.LazyListScope
import androidx.compose.foundation.lazy.LazyListState
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.SideEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.runtime.withFrameNanos
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalFocusManager
import androidx.compose.ui.unit.dp
import com.psmultitools.app.jobs.JobKind
import com.psmultitools.app.tools.Tool

/**
 * The page of a tool with a list that can have very many rows. Wide screens show it beside the cards, narrow ones below them.
 * @param list The rows, null while there are none.
 * @param bar A bar at the bottom of the page.
 */
@Composable
fun ListPage(
    tool: Tool,
    list: (LazyListScope.(LazyListState) -> Unit)?,
    actions: @Composable RowScope.() -> Unit = {},
    bar: @Composable () -> Unit = {},
    content: @Composable ColumnScope.() -> Unit,
) = PageFrame(tool.info.name, actions = actions) {
    val state = rememberLazyListState()
    val isWide = LocalPageWidth.current >= WidePage && (list != null || tool.hasPanel)
    KeepPlace(tool, state, isWide)
    if (isWide) {
        Row(Modifier.weight(1f).fillMaxWidth()) {
            Column(Modifier.weight(1f).verticalScroll(rememberScrollState()).padding(start = Edge, end = Gap / 2, top = 4.dp), Arrangement.spacedBy(Gap)) {
                Hint(tool.info.summary)
                content()
                BottomSpace()
            }
            LazyColumn(Modifier.weight(1f), state, PaddingValues(start = Gap / 2, end = Edge, top = 4.dp)) {
                jobPanel(tool)
                list?.invoke(this, state)
                item { BottomSpace() }
            }
        }
    } else {
        LazyColumn(Modifier.weight(1f).widthIn(max = 720.dp).fillMaxWidth().align(Alignment.CenterHorizontally), state, PaddingValues(horizontal = Edge, vertical = 4.dp)) {
            item("cards") {
                Column(Modifier.padding(bottom = Gap), Arrangement.spacedBy(Gap)) {
                    Hint(tool.info.summary)
                    content()
                }
            }
            jobPanel(tool)
            list?.invoke(this, state)
            item { BottomSpace() }
        }
        val hasList = list != null
        var hadList by remember { mutableStateOf(hasList) }
        LaunchedEffect(hasList) {
            if (hasList && !hadList) state.animateScrollToItem(2)
            hadList = hasList
        }
        JobPanelEffect(tool) { state.showJobPanel(1) }
    }
    bar()
}

private const val PANEL = "panel"

/** Progress, result and log of a tool as a part of a list. The page also needs [JobPanelEffect]. */
fun LazyListScope.jobPanel(tool: Tool) {
    item(PANEL) { if (tool.hasPanel) Column(Modifier.fillMaxWidth().padding(bottom = Gap), Arrangement.spacedBy(Gap)) { JobCards(tool) } }
}

/** Calls [show] when a longer job starts and when a result appears, but not when the user comes back to a page that has them already. */
@Composable
fun JobPanelEffect(tool: Tool, show: suspend () -> Unit) {
    val current = tool.job?.takeIf { it.kind != JobKind.Short } to tool.result
    var seen by remember { mutableStateOf(current) }
    val focus = LocalFocusManager.current
    LaunchedEffect(current) {
        if (seen == current) return@LaunchedEffect
        // The keyboard would cover the progress.
        if (seen.first != current.first && tool.isBusy) focus.clearFocus()
        seen = current
        // The panel gets its size in the next frames.
        repeat(2) { withFrameNanos { } }
        if (tool.hasPanel) show()
    }
}

/**
 * Moves the panel into view when it is below or above the visible part of the list.
 * @param index Its place in the list.
 */
suspend fun LazyListState.showJobPanel(index: Int) {
    if (layoutInfo.visibleItemsInfo.none { it.key == PANEL }) scrollToItem(index, -layoutInfo.viewportSize.height / 2)
    val panel = layoutInfo.visibleItemsInfo.firstOrNull { it.key == PANEL } ?: return
    val hidden = panel.offset + panel.size - layoutInfo.viewportEndOffset + layoutInfo.viewportSize.height / 16
    if (panel.offset < 0) animateScrollToItem(index) else if (hidden > 0) animateScrollBy(minOf(hidden, panel.offset).toFloat())
}

/**
 * Finds a good place in a list when the user turns or folds the device. On narrow screens the list begins with the cards of the page, on wide ones with the panel.
 * The list finds all later rows by their keys.
 * @param header Key of a row that stays at the upper end. It does not count as a place.
 */
@Composable
fun KeepPlace(tool: Tool, state: LazyListState, isWide: Boolean, header: Any? = null) {
    var wasWide by remember { mutableStateOf(isWide) }
    SideEffect {
        if (wasWide == isWide) return@SideEffect
        wasWide = isWide
        val first = state.layoutInfo.visibleItemsInfo.firstOrNull()?.key
        if (state.firstVisibleItemIndex == 0 || (header != null && first == header)) state.requestScrollToItem(if (!isWide && tool.hasPanel) 1 else 0)
    }
}
