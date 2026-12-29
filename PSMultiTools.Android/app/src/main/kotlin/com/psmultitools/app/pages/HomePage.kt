package com.psmultitools.app.pages

import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Surface
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.dp
import com.psmultitools.app.AppHost
import com.psmultitools.app.R
import com.psmultitools.app.shell.FileOpener
import com.psmultitools.app.shell.Page
import com.psmultitools.app.shell.quickActions
import com.psmultitools.app.theme.*
import com.psmultitools.app.tools.ConsoleInfo
import com.psmultitools.app.tools.library.LIBRARY
import com.psmultitools.app.ui.ActionTile
import com.psmultitools.app.ui.AppCard
import com.psmultitools.app.ui.BottomSpace
import com.psmultitools.app.ui.CardRow
import com.psmultitools.app.ui.ChooseFiles
import com.psmultitools.app.ui.ChooseFolder
import com.psmultitools.app.ui.ConsoleTile
import com.psmultitools.app.ui.Edge
import com.psmultitools.app.ui.Gap
import com.psmultitools.app.ui.GroupTitle
import com.psmultitools.app.ui.Heading
import com.psmultitools.app.ui.Hint
import com.psmultitools.app.ui.IconAction
import com.psmultitools.app.ui.IconPlate
import com.psmultitools.app.ui.LinkButton
import com.psmultitools.app.ui.LocalPageWidth
import com.psmultitools.app.ui.PrimaryButton
import com.psmultitools.app.ui.SecondaryButton
import com.psmultitools.app.ui.Text
import com.psmultitools.app.ui.ToolTile
import com.psmultitools.app.ui.hasLargeText
import com.psmultitools.app.ui.open
import com.psmultitools.app.ui.tileRows
import com.psmultitools.app.ui.topInset
import com.psmultitools.core.text.Texts
import com.psmultitools.core.text.t

/** Start page: the most common actions, the consoles and the tools used last. */
@Composable
fun HomePage() {
    val isWide = LocalPageWidth.current >= 560.dp
    val recent = AppHost.settings.current.recentTools.mapNotNull(AppHost.tools::find).take(6)
    val columns = if (isWide) 4 else 2
    val actionColumns = if (hasLargeText) columns / 2 else columns
    LazyColumn(contentPadding = PaddingValues(start = Edge, end = Edge, top = topInset() + 8.dp), verticalArrangement = Arrangement.spacedBy(Gap)) {
        item { Header(isWide) }
        tileRows(quickActions(), actionColumns) { action, modifier ->
            ActionTile(action.title, action.text, action.tool.icon(), palette.tint(action.tool.group), palette.tintSoft(action.tool.group), modifier) { AppHost.openTool(action.tool.id) }
        }
        item { OpenCard() }
        item { LibraryCard() }
        item { GroupTitle(t("Consoles")) { LinkButton(t("Find consoles"), AppIcons.SatelliteDish) { AppHost.openTool(FIND_CONSOLES) } } }
        tileRows(ConsoleInfo.all, columns) { console, modifier -> ConsoleTile(console, summaryOf(console), modifier) { AppHost.navigator.open(Page.Console(console.id)) } }
        if (recent.isNotEmpty()) {
            item { GroupTitle(t("Recently used")) }
            tileRows(recent, columns / 2) { tool, modifier -> ToolTile(tool, modifier, tool.consolesText) { AppHost.openTool(tool.id) } }
        }
        item { BottomSpace() }
    }
}

const val FIND_CONSOLES = "net.find-consoles"

private fun summaryOf(console: ConsoleInfo): String {
    val tools = AppHost.tools.of(console.id).size
    val downloads = AppHost.catalog.of(console.id).size
    return Texts.listOf(listOf(t(tools, "{0} tool", "{0} tools", tools), t(downloads, "{0} download", "{0} downloads", downloads)))
}

@Composable
private fun Header(isWide: Boolean) {
    Column(Modifier.padding(bottom = 4.dp), Arrangement.spacedBy(14.dp)) {
        if (!isWide) {
            Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                Icon(painterResource(R.drawable.logo), null, Modifier.width(38.dp), Color.Unspecified)
                Text(stringResource(R.string.app_name), Modifier.weight(1f), style = MaterialTheme.typography.titleMedium, color = palette.fg)
                IconAction(AppIcons.Settings, t("Settings")) { AppHost.navigator.open(Page.Settings) }
            }
        }
        Text(t("What do you want to do?"), Modifier.semantics { heading() }, style = MaterialTheme.typography.headlineMedium, color = palette.fg)
        Surface({ AppHost.navigator.open(Page.Search) }, Modifier.fillMaxWidth(), shape = MaterialTheme.shapes.medium, color = palette.bgSunken, border = BorderStroke(1.dp, palette.line)) {
            Row(Modifier.heightIn(min = 50.dp).padding(horizontal = 14.dp), Arrangement.spacedBy(12.dp), Alignment.CenterVertically) {
                Icon(AppIcons.Search, null, Modifier.size(20.dp), palette.fgMuted)
                Text(t("Search tools, downloads and consoles"), style = MaterialTheme.typography.bodyMedium, color = palette.fgMuted)
            }
        }
    }
}

@Composable
private fun LibraryCard() {
    val library = AppHost.tools.find(LIBRARY) ?: return
    AppCard(padding = PaddingValues(0.dp)) { CardRow(library.name, t("Games, packages and disc images on this device"), library.icon()) { AppHost.openTool(LIBRARY) } }
}

/** Opens files with the matching tool. */
@OptIn(ExperimentalLayoutApi::class)
@Composable
private fun OpenCard() {
    val files = rememberLauncherForActivityResult(ChooseFiles) { if (it.isNotEmpty()) FileOpener.openUris(it) }
    val folder = rememberLauncherForActivityResult(ChooseFolder) { if (it != null) FileOpener.openFolder(it) }
    AppCard {
        Row(horizontalArrangement = Arrangement.spacedBy(14.dp)) {
            IconPlate(AppIcons.FileInput, palette.accentText, palette.accentSoft, 42.dp)
            Column(Modifier.weight(1f), Arrangement.spacedBy(2.dp)) {
                Heading(t("Open a file or folder"))
                Hint(t("PKG, ISO, BIN/CUE, CSO, PBP, PARAM.SFO, param.json, RCO, PUP, ELF and BPS are recognized."))
            }
        }
        FlowRow(horizontalArrangement = Arrangement.spacedBy(10.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
            PrimaryButton(t("Open file"), AppIcons.File) { files.open(arrayOf("*/*")) }
            SecondaryButton(t("Open folder"), AppIcons.FolderOpen) { folder.open(null) }
        }
    }
}
