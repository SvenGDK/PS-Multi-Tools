package com.psmultitools.app.pages

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.text.selection.SelectionContainer
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.runtime.Composable
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.unit.dp
import com.psmultitools.app.AppHost
import com.psmultitools.app.storage.FileActions
import com.psmultitools.app.theme.*
import com.psmultitools.app.tools.ConsoleInfo
import com.psmultitools.app.ui.AppCard
import com.psmultitools.app.ui.CodeText
import com.psmultitools.app.ui.CopyAction
import com.psmultitools.app.ui.EmptyState
import com.psmultitools.app.ui.GroupTitle
import com.psmultitools.app.ui.LocalPageWidth
import com.psmultitools.app.ui.PageFrame
import com.psmultitools.app.ui.ScrollContent
import com.psmultitools.app.ui.Text
import com.psmultitools.app.ui.TileRow
import com.psmultitools.app.ui.WidePage
import com.psmultitools.core.ConsoleId
import com.psmultitools.core.downloads.GuideItem
import com.psmultitools.core.text.Texts
import com.psmultitools.core.text.t

/** Exploit pages, host addresses and DNS values of a console. */
@Composable
fun GuidesPage(id: ConsoleId) {
    val guides = AppHost.guides
    val server = AppHost.downloadServer
    val sections = remember(id, guides, server) { guides.of(id, server) }
    PageFrame(Texts.titled(t("Guides"), ConsoleInfo.of(id).name)) {
        if (sections.isEmpty()) {
            EmptyState(AppIcons.BookOpen, t("Nothing found."), "")
            return@PageFrame
        }
        ScrollContent {
            sections.forEach { (name, items) ->
                GroupTitle(name)
                val columns = if (LocalPageWidth.current >= WidePage) 2 else 1
                items.chunked(columns).forEach { row -> TileRow(row, columns) { item, modifier -> GuideCard(item, modifier) } }
            }
        }
    }
}

@Composable
private fun GuideCard(item: GuideItem, modifier: Modifier) = AppCard(modifier, onClick = item.url?.let { url -> { FileActions.browse(url) } }) {
    Row(horizontalArrangement = Arrangement.spacedBy(12.dp), verticalAlignment = Alignment.CenterVertically) {
        Column(Modifier.weight(1f), Arrangement.spacedBy(4.dp)) {
            Text(item.title, style = MaterialTheme.typography.titleMedium, color = palette.fg)
            if (item.text.isNotEmpty()) Text(item.text, style = MaterialTheme.typography.bodyMedium, color = palette.fgDim)
            item.value?.let { value -> SelectionContainer { CodeText(value, palette.fg) } }
        }
        item.value?.let { value -> CopyAction { value } }
        if (item.url != null) Icon(AppIcons.ExternalLink, t("Open page"), Modifier.size(18.dp), palette.fgMuted)
    }
}
