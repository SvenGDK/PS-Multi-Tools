package com.psmultitools.app.tools.packages

import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.ExperimentalFoundationApi
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.LazyListScope
import androidx.compose.foundation.lazy.LazyListState
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.PrimaryScrollableTabRow
import androidx.compose.material3.Surface
import androidx.compose.material3.Tab
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.key
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.compositeOver
import androidx.compose.ui.platform.LocalWindowInfo
import androidx.compose.ui.unit.dp
import com.psmultitools.app.theme.*
import com.psmultitools.app.tools.Tool
import com.psmultitools.app.ui.BottomSpace
import com.psmultitools.app.ui.Edge
import com.psmultitools.app.ui.Gap
import com.psmultitools.app.ui.JobPanelEffect
import com.psmultitools.app.ui.KeepPlace
import com.psmultitools.app.ui.LocalPageWidth
import com.psmultitools.app.ui.Text
import com.psmultitools.app.ui.WidePage
import com.psmultitools.app.ui.isLowWindow
import com.psmultitools.app.ui.jobPanel
import com.psmultitools.app.ui.showJobPanel
import com.psmultitools.core.text.Texts

/** Key of the row with the names of the sections. */
internal const val SECTION_TABS = "tabs"

/** "Files (1,234)" for a section with rows. */
internal fun countedName(name: String, count: Int): String = "$name (${Texts.number(count.toLong())})"

/** The names of the sections of a page. The row scrolls to the side when they need more room. */
@Composable
internal fun SectionTabs(names: List<String>, selected: Int, modifier: Modifier = Modifier, onSelect: (Int) -> Unit) =
    Surface(modifier.fillMaxWidth(), MaterialTheme.shapes.medium, palette.bgCard.compositeOver(palette.solid), border = BorderStroke(1.dp, palette.line)) {
        // A new row moves to the selected name. An old one would keep its position when the user turns the device, and the name could be out of sight.
        key(LocalWindowInfo.current.containerSize.width) {
            PrimaryScrollableTabRow(selected, containerColor = Color.Transparent, contentColor = palette.accentText, edgePadding = 4.dp, divider = {}, minTabWidth = 0.dp) {
                names.forEachIndexed { index, name ->
                    Tab(index == selected, { onSelect(index) }, selectedContentColor = palette.accentText, unselectedContentColor = palette.fgDim, text = { Text(name, maxLines = 1) })
                }
            }
        }
    }

/**
 * A page with a head and several sections. The names of the sections stay in sight while the rows of the open one scroll. Tablets and phones that lie on their side show the head beside them.
 * @param section The open section. Another one starts at its first row.
 */
@OptIn(ExperimentalFoundationApi::class)
@Composable
internal fun ColumnScope.SectionPage(tool: Tool, section: Any, tabs: @Composable (Modifier) -> Unit, head: @Composable ColumnScope.() -> Unit, rows: LazyListScope.(LazyListState) -> Unit) {
    val state = rememberLazyListState()
    // The sections use the full width of an upright tablet: a head beside them would leave most of its column empty.
    val isWide = LocalPageWidth.current >= if (isLowWindow()) WidePage else 840.dp
    KeepPlace(tool, state, isWide, SECTION_TABS)
    if (isWide) {
        Row(Modifier.weight(1f).fillMaxWidth()) {
            Column(Modifier.weight(1f).verticalScroll(rememberScrollState()).padding(start = Edge, end = Gap / 2, top = 4.dp), Arrangement.spacedBy(Gap)) {
                head()
                BottomSpace()
            }
            Column(Modifier.weight(1.2f).padding(start = Gap / 2, end = Edge)) {
                tabs(Modifier.padding(top = 4.dp, bottom = Gap))
                LazyColumn(Modifier.weight(1f), state) {
                    jobPanel(tool)
                    rows(state)
                    item { BottomSpace() }
                }
            }
        }
    } else {
        LazyColumn(Modifier.weight(1f).fillMaxWidth(), state, PaddingValues(horizontal = Edge)) {
            item("head") { Column(Modifier.padding(top = 4.dp, bottom = Gap), Arrangement.spacedBy(Gap), content = head) }
            jobPanel(tool)
            stickyHeader(SECTION_TABS) { tabs(Modifier.padding(bottom = Gap)) }
            rows(state)
            item { BottomSpace() }
        }
    }
    val first = if (isWide) 0 else 2
    LaunchedEffect(section) { if (state.firstVisibleItemIndex > first) state.scrollToItem(first) }
    JobPanelEffect(tool) { state.showJobPanel(if (isWide) 0 else 1) }
}
