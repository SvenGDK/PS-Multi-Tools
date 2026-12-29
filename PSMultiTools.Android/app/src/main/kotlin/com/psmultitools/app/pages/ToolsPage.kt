package com.psmultitools.app.pages

import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.LazyListScope
import androidx.compose.foundation.rememberScrollState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.unit.dp
import com.psmultitools.app.AppHost
import com.psmultitools.app.shell.Page
import com.psmultitools.app.theme.*
import com.psmultitools.app.tools.ConsoleInfo
import com.psmultitools.app.tools.ToolGroup
import com.psmultitools.app.tools.ToolInfo
import com.psmultitools.app.ui.BottomSpace
import com.psmultitools.app.ui.Chip
import com.psmultitools.app.ui.Edge
import com.psmultitools.app.ui.GroupTitle
import com.psmultitools.app.ui.IconAction
import com.psmultitools.app.ui.LocalPageWidth
import com.psmultitools.app.ui.PageFrame
import com.psmultitools.app.ui.ToolTile
import com.psmultitools.app.ui.tileRows
import com.psmultitools.core.ConsoleId
import com.psmultitools.core.text.t

/** All tools by group, with a filter for one console. */
@Composable
fun ToolsPage() {
    var console by rememberSaveable { mutableStateOf<ConsoleId?>(null) }
    PageFrame(t("Tools"), hasBack = false, actions = { IconAction(AppIcons.Search, t("Search")) { AppHost.navigator.open(Page.Search) } }) {
        ConsoleFilter(console) { console = it }
        val shown = AppHost.tools.all.filter { console == null || console in it.consoles }
        val columns = if (LocalPageWidth.current >= 560.dp) 2 else 1
        LazyColumn(Modifier.weight(1f), contentPadding = PaddingValues(horizontal = Edge), verticalArrangement = Arrangement.spacedBy(10.dp)) {
            toolGroups(shown, columns)
            item { BottomSpace() }
        }
    }
}

/** Tools below the titles of their groups. */
fun LazyListScope.toolGroups(tools: List<ToolInfo>, columns: Int) {
    ToolGroup.entries.forEach { group ->
        val list = tools.filter { it.group == group }
        if (list.isEmpty()) return@forEach
        item(group.name) { GroupTitle(group.label) }
        tileRows(list, columns, { it.id }) { tool, modifier -> ToolTile(tool, modifier) { AppHost.openTool(tool.id) } }
    }
}

/** A line of buttons that shows only the entries of one console. */
@Composable
fun ConsoleFilter(selected: ConsoleId?, consoles: List<ConsoleInfo> = ConsoleInfo.all, hasAll: Boolean = true, onSelect: (ConsoleId?) -> Unit) {
    Row(Modifier.fillMaxWidth().horizontalScroll(rememberScrollState()).padding(horizontal = Edge), Arrangement.spacedBy(8.dp)) {
        if (hasAll) Chip(t("All"), selected == null) { onSelect(null) }
        consoles.forEach { Chip(it.name, selected == it.id) { onSelect(it.id) } }
    }
}
