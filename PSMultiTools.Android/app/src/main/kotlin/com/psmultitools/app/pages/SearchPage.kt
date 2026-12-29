package com.psmultitools.app.pages

import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.material3.HorizontalDivider
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.unit.dp
import com.psmultitools.app.AppHost
import com.psmultitools.app.shell.Page
import com.psmultitools.app.theme.*
import com.psmultitools.app.tools.ConsoleInfo
import com.psmultitools.app.tools.ToolInfo
import com.psmultitools.app.ui.BottomSpace
import com.psmultitools.app.ui.ConsolePlate
import com.psmultitools.app.ui.Edge
import com.psmultitools.app.ui.EmptyState
import com.psmultitools.app.ui.Hint
import com.psmultitools.app.ui.IconPlate
import com.psmultitools.app.ui.ListRow
import com.psmultitools.app.ui.PageFrame
import com.psmultitools.app.ui.SearchInput
import com.psmultitools.core.text.SearchWords
import com.psmultitools.core.text.Texts
import com.psmultitools.core.text.mark
import com.psmultitools.core.text.t

/** One result of the search. */
private class Hit(val title: String, val text: String, val kind: String, val picture: @Composable () -> Unit, val open: () -> Unit)

/** Finds tools, downloads and consoles while the user types. */
@Composable
fun SearchPage() {
    var text by rememberSaveable { mutableStateOf("") }
    val hits = remember(text, AppHost.catalog) { if (text.isBlank()) suggestions() else SearchWords.find(text, ::find).take(60) }
    PageFrame(t("Search")) {
        SearchInput(text, { text = it }, t("Search tools, downloads and consoles"), Modifier.padding(horizontal = Edge), takesFocus = text.isEmpty())
        if (hits.isEmpty()) {
            EmptyState(AppIcons.Search, t("Nothing found."), "")
            return@PageFrame
        }
        LazyColumn(Modifier.weight(1f), contentPadding = PaddingValues(vertical = 8.dp)) {
            items(hits) { hit ->
                ListRow(hit.title, text = hit.text, leading = hit.picture, trailing = { Hint(hit.kind) }) { hit.open() }
                HorizontalDivider(Modifier.padding(start = 74.dp), color = palette.line)
            }
            item { BottomSpace() }
        }
    }
}

private fun suggestions(): List<Hit> = AppHost.settings.current.recentTools.mapNotNull(AppHost.tools::find).map(::toHit) + ConsoleInfo.all.map(::toHit)

private fun find(words: SearchWords): List<Hit> {
    val consoles = ConsoleInfo.all.filter { words.fitIn("${it.name} ${it.fullName}") }.map(::toHit)
    // Tools with the words in their name come before the ones that only mention them.
    val tools = AppHost.tools.all.filter { words.fitIn(textOf(it)) }.sortedByDescending { words.hitsIn(it.name) }.map(::toHit)
    val downloads = AppHost.catalog.search(words).map { entry ->
        Hit(t(entry.title), Texts.listOf(listOf(ConsoleInfo.of(entry.console).name, t(entry.category))), t(mark("a file that can be downloaded", "Download")), { IconPlate(AppIcons.Download, palette.accentText, palette.accentSoft, 44.dp) }) {
            DownloadsState.show(entry)
            AppHost.navigator.open(Page.Downloads)
        }
    }
    return consoles + tools + downloads
}

private fun textOf(tool: ToolInfo): String = "${tool.name} ${tool.summary} ${tool.keywords} ${tool.consoles.joinToString(" ") { ConsoleInfo.of(it).name }}"

private fun toHit(tool: ToolInfo) = Hit(tool.name, tool.consolesText, t("Tool"), { IconPlate(tool.icon(), palette.tint(tool.group), palette.tintSoft(tool.group), 44.dp) }) { AppHost.openTool(tool.id) }

private fun toHit(console: ConsoleInfo) = Hit(console.fullName, console.description, t("Console"), { ConsolePlate(console, 44.dp) }) { AppHost.navigator.open(Page.Console(console.id)) }
