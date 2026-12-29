package com.psmultitools.app.pages

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.MaterialTheme
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.unit.dp
import com.psmultitools.app.AppHost
import com.psmultitools.app.shell.Page
import com.psmultitools.app.theme.*
import com.psmultitools.app.tools.ConsoleInfo
import com.psmultitools.app.ui.AppCard
import com.psmultitools.app.ui.BottomSpace
import com.psmultitools.app.ui.CardRow
import com.psmultitools.app.ui.ConsoleImage
import com.psmultitools.app.ui.Edge
import com.psmultitools.app.ui.Heading
import com.psmultitools.app.ui.Hint
import com.psmultitools.app.ui.LocalPageWidth
import com.psmultitools.app.ui.PageFrame
import com.psmultitools.core.ConsoleId
import com.psmultitools.core.text.t

/** One console: its address, tools, downloads and guides. */
@Composable
fun ConsolePage(id: ConsoleId) {
    val console = ConsoleInfo.of(id)
    // The card above the tools opens the library with the games of this console.
    val tools = AppHost.tools.of(id).filter { it.id != "library" }
    PageFrame(console.name) {
        val columns = if (LocalPageWidth.current >= 560.dp) 2 else 1
        LazyColumn(Modifier.weight(1f), contentPadding = PaddingValues(horizontal = Edge), verticalArrangement = Arrangement.spacedBy(10.dp)) {
            item { ConsoleHeader(console) }
            if (id in ConsoleInfo.connected) item { AppCard { ConsoleAddressFields(id) } }
            item { MoreCard(id) }
            toolGroups(tools, columns)
            item { BottomSpace() }
        }
    }
}

@Composable
private fun ConsoleHeader(console: ConsoleInfo) {
    Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(16.dp)) {
        Box(Modifier.size(104.dp, 80.dp).clip(MaterialTheme.shapes.large).background(palette.plateBrush), Alignment.Center) { ConsoleImage(console, Modifier.fillMaxWidth().padding(horizontal = 10.dp).height(58.dp)) }
        Column(Modifier.weight(1f), Arrangement.spacedBy(3.dp)) {
            Heading(console.fullName)
            Hint(console.description)
        }
    }
}

/** Ways to the downloads and guides of the console. */
@Composable
private fun MoreCard(id: ConsoleId) {
    val downloads = AppHost.catalog.of(id).size
    val guides = AppHost.guides.of(id, AppHost.downloadServer).size
    AppCard(padding = PaddingValues(0.dp), spacing = 0.dp) {
        CardRow(t("Library"), t("Games, packages and disc images on this device"), AppIcons.LayoutGrid) { AppHost.openLibrary(id) }
        if (downloads > 0) {
            HorizontalDivider(color = palette.line)
            CardRow(t("Downloads"), t(downloads, "{0} download", "{0} downloads", downloads), AppIcons.Download) {
                DownloadsState.show(id)
                AppHost.navigator.open(Page.Downloads)
            }
        }
        if (guides > 0) {
            HorizontalDivider(color = palette.line)
            CardRow(t("Guides"), t("Exploit pages, host addresses and DNS values"), AppIcons.BookOpen) { AppHost.navigator.open(Page.Guides(id)) }
        }
    }
}
