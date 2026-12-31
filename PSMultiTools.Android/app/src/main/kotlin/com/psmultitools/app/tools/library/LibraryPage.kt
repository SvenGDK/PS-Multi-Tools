package com.psmultitools.app.tools.library

import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyRow
import androidx.compose.foundation.lazy.grid.GridCells
import androidx.compose.foundation.lazy.grid.GridItemSpan
import androidx.compose.foundation.lazy.grid.LazyGridScope
import androidx.compose.foundation.lazy.grid.LazyVerticalGrid
import androidx.compose.foundation.lazy.grid.items
import androidx.compose.foundation.lazy.grid.rememberLazyGridState
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.runtime.withFrameNanos
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import com.psmultitools.app.storage.DataFile
import com.psmultitools.app.storage.Documents
import com.psmultitools.app.storage.FileActions
import com.psmultitools.app.theme.*
import com.psmultitools.app.ui.*
import com.psmultitools.app.ui.hasLargeText
import com.psmultitools.core.ConsoleId
import com.psmultitools.core.library.LibraryEntry
import com.psmultitools.core.library.LibraryOrder
import com.psmultitools.core.text.mark
import com.psmultitools.core.text.t

/** Pages from this width on show the details next to the covers. */
private val DetailsWidth = 840.dp
private val SideWidth = 380.dp

@Composable
internal fun LibraryPage(tool: LibraryTool) {
    var showsFolders by remember { mutableStateOf(false) }
    val isWide = LocalPageWidth.current >= DetailsWidth
    val selected = tool.selected
    PageFrame(
        tool.info.name,
        actions = {
            if (tool.folders.isNotEmpty()) {
                IconAction(AppIcons.FolderOpen, t("Folders")) { showsFolders = true }
                LibraryMenu(tool)
            }
        },
    ) {
        if (tool.folders.isEmpty()) {
            ScrollContent {
                EmptyState(AppIcons.LayoutGrid, t("Add a folder with backups"), t("The app finds games, packages and disc images of all consoles in it, also in subfolders.")) {
                    PrimaryButton(t("Add folder"), AppIcons.FolderPlus) { tool.addFolder() }
                }
            }
        } else {
            Row(Modifier.weight(1f)) {
                val hasSide = isWide && selected != null
                CompositionLocalProvider(LocalPageWidth provides LocalPageWidth.current - if (hasSide) SideWidth else 0.dp) { Covers(tool, selected.takeIf { hasSide }, Modifier.weight(1f)) }
                if (hasSide) {
                    Column(Modifier.width(SideWidth).verticalScroll(rememberScrollState()).padding(end = Edge, top = 4.dp)) {
                        AppCard { Details(tool, selected) { tool.select(null) } }
                        BottomSpace()
                    }
                }
            }
        }
    }
    if (selected != null && !isWide) BottomSheet({ tool.select(null) }) { Details(tool, selected) }
    if (showsFolders) BottomSheet({ showsFolders = false }, t("Folders")) { Folders(tool) { showsFolders = false } }
}

@Composable
private fun LibraryMenu(tool: LibraryTool) = IconMenu { close ->
    LibraryOrder.entries.forEach { order -> MenuChoice(t("Sort: {0}", order.label), order == tool.order) { close(); tool.sort(order) } }
    HorizontalDivider(color = palette.line)
    MenuItem(t("Read again"), AppIcons.RefreshCw, !tool.isBusy) { close(); tool.readAgain() }
}

@Composable
private fun Folders(tool: LibraryTool, onClose: () -> Unit) {
    ListCard {
        tool.folders.forEachIndexed { i, folder ->
            if (i > 0) RowDivider()
            ListRow(folder.name, leading = { Icon(AppIcons.Folder, null, Modifier.size(20.dp), palette.fgDim) }, trailing = { IconAction(AppIcons.X, t(mark("button", "Remove {0}"), folder.name), enabled = !tool.isBusy) { tool.removeFolder(folder) } })
        }
    }
    Hint(t("A folder that you remove only leaves this list. The app deletes no files."))
    PrimaryButton(t("Add folder"), AppIcons.FolderPlus, Modifier.fillMaxWidth(), !tool.isBusy) {
        onClose()
        tool.addFolder()
    }
}

// The covers

/** @param open The backup with its details beside the covers. */
@Composable
private fun Covers(tool: LibraryTool, open: LibraryEntry?, modifier: Modifier) {
    val shown = tool.shown
    val isLarge = LocalPageWidth.current >= WidePage
    val grid = rememberLazyGridState()
    LaunchedEffect(open) {
        val index = shown.entries.indexOf(open) + 1
        if (index == 0) return@LaunchedEffect
        // The details take room from the covers, and the open one can move out of sight.
        withFrameNanos { }
        val area = grid.layoutInfo
        val tile = area.visibleItemsInfo.firstOrNull { it.index == index }
        if (tile == null || tile.offset.y < area.viewportStartOffset || tile.offset.y + tile.size.height > area.viewportEndOffset) grid.animateScrollToItem(index, -area.viewportSize.height / 3)
    }
    LazyVerticalGrid(
        GridCells.Adaptive(if (hasLargeText) 150.dp else if (isLarge) 128.dp else 100.dp),
        modifier,
        grid,
        contentPadding = PaddingValues(start = Edge, end = Edge, top = 4.dp),
        verticalArrangement = Arrangement.spacedBy(14.dp),
        horizontalArrangement = Arrangement.spacedBy(Gap),
    ) {
        // One entry for everything above the covers, so the page stays at the top when more of it appears.
        wide("top") { Top(tool) }
        items(shown.entries, { Documents.keyOf(it.entry) }) { entry -> CoverTile(tool, entry, shown.consoles.size > 1 && tool.console == null, entry === open) }
        if (shown.entries.isEmpty() && !tool.isBusy) wide("empty") { Nothing(tool) }
        wide("end") { BottomSpace() }
    }
}

private fun LazyGridScope.wide(key: String, content: @Composable () -> Unit) = item(key, { GridItemSpan(maxLineSpan) }) { content() }

@Composable
private fun Top(tool: LibraryTool) = Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
    val shown = tool.shown
    val hasConsoles = shown.consoles.size > 1
    // With one group there is nothing to choose.
    val hasGroups = shown.filters.size > 2
    val hasSkipped = tool.skipped.isNotEmpty() && !tool.isBusy
    var showsSkipped by remember { mutableStateOf(false) }
    val isWide = shown.total > 0 && LocalPageWidth.current >= WidePage
    if (isWide) {
        // Phones on their side have little height, so the search and the consoles share a row.
        Column(verticalArrangement = Arrangement.spacedBy(2.dp)) {
            Row(horizontalArrangement = Arrangement.spacedBy(12.dp), verticalAlignment = Alignment.CenterVertically) {
                SearchInput(tool.search, tool::find, t("Filter by title or ID"), if (hasConsoles) Modifier.width(280.dp) else Modifier.weight(1f))
                if (hasConsoles) Consoles(tool, Modifier.weight(1f))
            }
            if (hasGroups || hasSkipped) {
                Row(horizontalArrangement = Arrangement.spacedBy(12.dp), verticalAlignment = Alignment.CenterVertically) {
                    if (hasGroups) Groups(tool, Modifier.weight(1f)) else Spacer(Modifier.weight(1f))
                    if (hasSkipped) LinkButton(skippedText(tool), AppIcons.Info) { showsSkipped = true }
                }
            }
        }
    } else if (shown.total > 0) {
        SearchInput(tool.search, tool::find, t("Filter by title or ID"))
        if (hasConsoles || hasGroups) {
            Column(verticalArrangement = Arrangement.spacedBy(2.dp)) {
                if (hasConsoles) Consoles(tool)
                if (hasGroups) Groups(tool)
            }
        }
    }
    tool.job?.takeIf { it.isActive }?.let { ProgressCard(it, tool::cancel) }
    tool.result?.takeIf { it.message.isNotEmpty() }?.let { ResultCard(it) { tool.result = null } }
    if (hasSkipped && !isWide) SkippedRow(tool) { showsSkipped = true }
    if (showsSkipped) SkippedSheet(tool) { showsSkipped = false }
}

@Composable
private fun Nothing(tool: LibraryTool) {
    if (tool.shown.total > 0) EmptyState(AppIcons.ListFilter, t("Nothing matches the filter."), "") { SecondaryButton(t("Show all")) { tool.find(""); tool.show(null) } }
    else EmptyState(AppIcons.FolderSearch, t("The app found no backups and no packages."), t("Choose another folder or copy backups into this one."))
}

@Composable
private fun Consoles(tool: LibraryTool, modifier: Modifier = Modifier) = LazyRow(modifier, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
    item { Chip(t("All consoles"), tool.console == null) { tool.show(null) } }
    items(tool.shown.consoles, { it.first }) { (console, count) -> Chip("${console.label} ($count)", tool.console == console) { tool.show(console) } }
}

@Composable
private fun Groups(tool: LibraryTool, modifier: Modifier = Modifier) = LazyRow(modifier, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
    items(tool.shown.filters, { it.name }) { Chip("${it.label} (${it.count})", tool.filter == it.name) { tool.choose(it.name) } }
}

private fun skippedText(tool: LibraryTool) = tool.skipped.size.let { t(it, "{0} item was skipped", "{0} items were skipped", it) }

@Composable
private fun SkippedRow(tool: LibraryTool, onClick: () -> Unit) =
    Row(Modifier.fillMaxWidth().clip(MaterialTheme.shapes.medium).background(palette.bgControl).clickable(onClick = onClick).heightIn(min = 48.dp).padding(horizontal = 14.dp, vertical = 8.dp), Arrangement.spacedBy(12.dp), Alignment.CenterVertically) {
        Icon(AppIcons.Info, null, Modifier.size(20.dp), palette.fgDim)
        Text(skippedText(tool), Modifier.weight(1f), style = MaterialTheme.typography.bodyMedium, color = palette.fgDim)
        Icon(AppIcons.ChevronRight, null, Modifier.size(18.dp), palette.fgMuted)
    }

@Composable
private fun SkippedSheet(tool: LibraryTool, onClose: () -> Unit) = BottomSheet(onClose, t("Skipped items")) {
    Hint(t("These files look like backups but could not be read."))
    tool.skipped.forEach { item ->
        Column {
            Text(item.path, style = MaterialTheme.typography.bodyMedium, color = palette.fg)
            Hint(item.reason)
        }
    }
}

@Composable
private fun CoverTile(tool: LibraryTool, entry: LibraryEntry, showsConsole: Boolean, isOpen: Boolean) {
    Column(Modifier.clip(MaterialTheme.shapes.medium).semantics { if (isOpen) selected = true }.clickable { tool.select(entry) }, Arrangement.spacedBy(2.dp)) {
        Box {
            Cover(tool, entry, Modifier.fillMaxWidth().aspectRatio(1f).then(if (isOpen) Modifier.border(2.dp, palette.accent, MaterialTheme.shapes.medium) else Modifier))
            if (showsConsole) Text(entry.console.label, Modifier.padding(6.dp).clip(MaterialTheme.shapes.extraSmall).background(palette.bgPopup).padding(horizontal = 6.dp, vertical = 1.dp), style = MaterialTheme.typography.labelSmall, color = palette.fgDim)
            if (entry.note != null) Icon(AppIcons.TriangleExclamationPoint, null, Modifier.align(Alignment.TopEnd).padding(6.dp).clip(MaterialTheme.shapes.extraSmall).background(palette.bgPopup).padding(3.dp).size(14.dp), palette.warn)
        }
        // The round corners of the tile must not cut the letters.
        Text(entry.title, Modifier.padding(start = 2.dp, end = 2.dp, top = 4.dp), style = MaterialTheme.typography.bodyMedium, color = palette.fg, maxLines = 2, overflow = TextOverflow.Ellipsis)
        Hint(entry.subtitle, Modifier.padding(start = 2.dp, end = 2.dp, bottom = 4.dp), maxLines = 2)
    }
}

/** The cover on a plate, or the first letters of the title. */
@Composable
private fun Cover(tool: LibraryTool, entry: LibraryEntry, modifier: Modifier) {
    val cover = tool.covers.coverOf(entry)
    Box(modifier.clip(MaterialTheme.shapes.medium).background(palette.plateBrush), Alignment.Center) {
        if (cover != null) Image(cover, null, Modifier.fillMaxSize(), contentScale = ContentScale.Fit)
        else Text(entry.initials, style = MaterialTheme.typography.headlineSmall, color = palette.fgMuted)
    }
}

// One backup

@Composable
private fun ColumnScope.Details(tool: LibraryTool, entry: LibraryEntry, onClose: (() -> Unit)? = null) {
    Row(horizontalArrangement = Arrangement.spacedBy(14.dp)) {
        Cover(tool, entry, Modifier.size(96.dp))
        Column(Modifier.weight(1f), Arrangement.spacedBy(3.dp)) {
            Text(entry.title, style = MaterialTheme.typography.titleLarge, color = palette.fg)
            Hint("${entry.console.label}  ${entry.subtitle}")
        }
        if (onClose != null) IconAction(AppIcons.X, t("Close"), onClick = onClose)
    }
    entry.note?.let { Notice(it, AppIcons.TriangleExclamationPoint, palette.warn, palette.warnSoft) }
    val isClassic = entry.console == ConsoleId.PS1 || entry.console == ConsoleId.PS2
    // An emulator gets access to this file only, so a game has to consist of one file.
    val game = entry.files.singleOrNull()?.takeIf { isClassic || entry.console == ConsoleId.PSP }
    val rows = buildList<@Composable () -> Unit> {
        tool.toolsFor(entry).forEach { info -> add { CardRow(info.name, "", info.icon()) { tool.open(info, entry) } } }
        if (game != null) add { CardRow(t("Open with"), t("Another app on this device, for example an emulator."), AppIcons.Play, trailing = AppIcons.ExternalLink) { FileActions.openWith(game) } }
        if (isClassic && entry.id.isEmpty()) add { CardRow(t("Search the whole file for the ID"), "", AppIcons.Search, trailing = null) { tool.searchId(entry) } }
        if (isClassic && entry.id.isNotEmpty()) add { CardRow(t("Show game on psxdatacenter.com"), "", AppIcons.Globe, trailing = AppIcons.ExternalLink) { tool.showWebPage(entry) } }
    }
    if (rows.isNotEmpty()) {
        ListCard {
            rows.forEachIndexed { i, row ->
                if (i > 0) RowDivider()
                row()
            }
        }
    }
    DetailList(entry.details())
    if (isClassic && entry.isNamedByFile && entry.data == null) DataFileRow(if (entry.console == ConsoleId.PS1) DataFile.Ps1Titles else DataFile.Ps2Titles)
    EntryButtons(entry)
}

@Composable
private fun EntryButtons(entry: LibraryEntry) = Row(horizontalArrangement = Arrangement.spacedBy(4.dp)) {
    IconAction(AppIcons.FolderOpen, t("Open folder")) { FileActions.showFolder(entry.entry) }
    if (entry.files.isNotEmpty()) IconAction(AppIcons.Share2, t(mark("button", "Share"))) { FileActions.share(entry.files) }
    if (entry.id.isNotEmpty()) IconAction(AppIcons.Copy, t("Copy ID")) { FileActions.copy(entry.id) }
}
